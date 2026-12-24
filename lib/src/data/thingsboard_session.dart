import 'dart:convert';

import 'package:thingsboard_device_monitor/src/data/device_credentials.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/credential_store.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/monitoring_session.dart';
import 'package:thingsboard_device_monitor/src/domain/models/device_identity.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_settings.dart';
import 'package:thingsboard_device_monitor/src/infra/network/thingsboard_network_client.dart';

final class ThingsBoardSession implements MonitoringSession {
  ThingsBoardSession({
    required this.config,
    required final CredentialStore credentialStore,
    required this._networkClient,
  }) : _credentials = DeviceCredentials(config: config, store: credentialStore);

  @override
  final MonitorConfig config;
  final DeviceCredentials _credentials;
  final ThingsBoardNetworkClient _networkClient;
  String? _token;

  Uri _endpoint(final String token, final String action) =>
      config.server.replace(pathSegments: ['api', 'v1', token, action]);

  Future<String> _request(
    final Uri url,
    final MonitorOperation operation, {
    final List<int>? body,
  }) async {
    final NetworkResponse response;
    try {
      response = await _networkClient.request(url, body: body);
    } on Object {
      throw MonitorException(
        operation: operation,
        event: operation == MonitorOperation.settings
            ? MonitorEvent.settingsUnavailable
            : MonitorEvent.unavailable,
      );
    }
    final status = response.statusCode;
    if (status ~/ 100 == 2) {
      return response.body;
    }
    throw MonitorException(
      operation: operation,
      statusCode: status,
      retryAfter: response.retryAfter,
      event: switch (status) {
        429 => MonitorEvent.rateLimited,
        413 => MonitorEvent.payloadTooLarge,
        401 || 403 => MonitorEvent.rejected,
        _ when operation == MonitorOperation.settings =>
          MonitorEvent.settingsUnavailable,
        _ => MonitorEvent.unavailable,
      },
    );
  }

  @override
  Future<bool> connect(final Fields attributes) async {
    if (_token != null) {
      return false;
    }
    final (:identity, :created) = await _credentials.loadOrCreate();
    if (!created) {
      try {
        await _uploadAttributes(identity.token, attributes);
        if (!identity.ready) {
          await _credentials.save(identity.confirm());
        }
        _token = identity.token;
        return false;
      } on MonitorException catch (error) {
        if (identity.ready || error.event != MonitorEvent.rejected) {
          rethrow;
        }
      }
    }
    await _provision(identity);
    await _credentials.save(identity.confirm());
    await _uploadAttributes(identity.token, attributes);
    _token = identity.token;
    return true;
  }

  Future<void> _provision(final DeviceIdentity identity) async {
    final body = await _request(
      config.server.resolve('/api/v1/provision'),
      MonitorOperation.provisioning,
      body: _encode({
        'deviceName': identity.name,
        'provisionDeviceKey': config.provisionKey,
        'provisionDeviceSecret': config.provisionSecret,
        'credentialsType': 'ACCESS_TOKEN',
        'token': identity.token,
      }),
    );
    final Object? payload = jsonDecode(body);
    if (payload is! Map<String, dynamic> ||
        payload['status'] != 'SUCCESS' ||
        payload['credentialsType'] != 'ACCESS_TOKEN' ||
        payload['credentialsValue'] != identity.token) {
      throw const MonitorException(
        operation: MonitorOperation.provisioning,
        event: MonitorEvent.rejected,
      );
    }
  }

  @override
  Future<Map<String, dynamic>> readShared() async {
    final url = _endpoint(_token!, 'attributes').replace(
      queryParameters: {'sharedKeys': MonitorSettings.keys.join(',')},
    );
    final body = await _request(url, MonitorOperation.settings);
    final Object? data = jsonDecode(body);
    if (data is Map<String, dynamic>) {
      if (!data.containsKey('shared')) {
        return {};
      }
      final Object? shared = data['shared'];
      if (shared is Map<String, dynamic>) {
        return shared;
      }
    }
    throw const MonitorException(
      operation: MonitorOperation.settings,
      event: MonitorEvent.settingsUnavailable,
    );
  }

  @override
  Future<void> sendAttributes(final Fields fields) =>
      _uploadAttributes(_token!, fields);

  Future<void> _uploadAttributes(
    final String token,
    final Fields fields,
  ) async {
    await _request(
      _endpoint(token, 'attributes'),
      MonitorOperation.attributes,
      body: _encode(fields),
    );
  }

  List<int> _encode(final Fields fields) => utf8.encode(jsonEncode(fields));

  @override
  Future<TelemetryResult> send(
    final Fields fields, {
    final Fields extra = const {},
  }) async {
    final url = _endpoint(_token!, 'telemetry');
    Future<void> upload(final List<int> bytes) async {
      if (bytes.length > config.maxTelemetryBytes) {
        throw const MonitorException(
          event: MonitorEvent.payloadTooLarge,
          operation: MonitorOperation.telemetry,
        );
      }
      await _request(url, MonitorOperation.telemetry, body: bytes);
    }

    if (extra.isNotEmpty) {
      final List<int> encoded;
      try {
        encoded = _encode({...extra, ...fields});
      } on Object {
        // A project serializer may throw. No network request was made yet.
        await upload(_encode(fields));
        return TelemetryResult.invalidExtras;
      }
      try {
        await upload(encoded);
        return TelemetryResult.sent;
      } on MonitorException catch (error) {
        // Only a definitive size rejection is safe to retry immediately.
        if (error.event != MonitorEvent.payloadTooLarge) {
          rethrow;
        }
      }
    }
    await upload(_encode(fields));
    return extra.isEmpty
        ? TelemetryResult.sent
        : TelemetryResult.sentWithoutExtras;
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/src/data/thingsboard_session.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/connectivity_probe.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/credential_store.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/device_info_provider.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';
import 'package:thingsboard_device_monitor/src/domain/monitoring_scheduler.dart';
import 'package:thingsboard_device_monitor/src/infra/network/thingsboard_network_client.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

class MemoryStore implements CredentialStore {
  final values = <String, String>{};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }
}

MonitorConfig config([String url = 'https://tb.example']) => MonitorConfig(
  server: Uri.parse(url),
  prefix: 'test',
  provisionKey: 'key',
  provisionSecret: 'secret',
);
const ok = (status: 200, body: '');
({int status, String body}) provisioned(Fields f) => (
  status: 200,
  body: jsonEncode({
    'status': 'SUCCESS',
    'credentialsType': 'ACCESS_TOKEN',
    'credentialsValue': f['token'],
  }),
);

typedef Post = Future<({int status, String body})> Function(Uri, Fields);
typedef ReadShared = Future<Map<String, dynamic>> Function();
typedef Probe = Future<ProbeResult> Function(Uri, ProbeTarget);

Matcher isFailure(final MonitorEvent event) => isA<MonitorException>().having(
  (final error) => error.event,
  'event',
  event,
);

ThingsBoardSession testSession(
  final MonitorConfig config,
  final CredentialStore store, {
  required final Post post,
  final ReadShared? readShared,
  final Duration? retryAfter,
}) => ThingsBoardSession(
  config: config,
  credentialStore: store,
  networkClient: _Network(post, readShared, retryAfter),
);

final class _Network implements ThingsBoardNetworkClient {
  _Network(this._post, this._read, this._retryAfter);

  final Post _post;
  final ReadShared? _read;
  final Duration? _retryAfter;

  @override
  Future<NetworkResponse> request(
    final Uri url, {
    final List<int>? body,
  }) async {
    if (body == null) {
      final result = await _read?.call() ?? <String, dynamic>{};
      return NetworkResponse(
        statusCode: 200,
        body: jsonEncode({'shared': result}),
      );
    }
    final values = jsonDecode(utf8.decode(body)) as Map<String, dynamic>;
    final data = await _post(url, values.cast<String, Object>());
    return NetworkResponse(
      statusCode: data.status,
      body: data.body,
      retryAfter: _retryAfter,
    );
  }
}

final class _Device implements DeviceInfoProvider {
  _Device(this._attributes, this._sample);

  final Future<Fields> Function() _attributes;
  final Future<Fields> Function() _sample;

  @override
  Future<Fields> attributes(final void Function(MonitorEvent) notify) =>
      _attributes();

  @override
  Future<Fields> sample() => _sample();
}

final class _Probe implements ConnectivityProbe {
  _Probe(this._run);

  final Probe _run;

  @override
  Future<ProbeResult> check(final Uri uri, final ProbeTarget target) =>
      _run(uri, target);
}

DeviceMonitor testMonitor(
  final ThingsBoardSession session,
  final Future<Fields> Function() attributes,
  final Future<Fields> Function(MonitorConfig) sample, {
  final Probe? runProbe,
  final FutureOr<Fields> Function()? metrics,
  final void Function(MonitorEvent)? onEvent,
  final void Function(MonitorException)? onFailure,
}) => DeviceMonitor.test(
  MonitoringScheduler(
    session: session,
    device: _Device(attributes, () => sample(session.config)),
    probe: _Probe(
      runProbe ?? (_, _) => throw StateError('Unexpected probe in test'),
    ),
    metrics: metrics,
    onEvent: onEvent,
    onFailure: onFailure,
  ),
);

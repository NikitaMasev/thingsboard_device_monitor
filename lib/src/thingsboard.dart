import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

typedef Fields = Map<String, Object>;

/// Plain HTTP requires an explicit opt-in for a local lab.
class MonitorConfig {
  MonitorConfig({
    required this.server,
    required this.provisionKey,
    required this.provisionSecret,
    required this.prefix,
    this.apiProbe,
    this.internetProbe,
    this.interval = const Duration(seconds: 30),
    this.apiCheckInterval = const Duration(minutes: 2),
    this.internetCheckInterval = const Duration(seconds: 30),
    bool allowLocalHttp = false,
  }) {
    final ip = InternetAddress.tryParse(server.host);
    final local =
        server.host == 'localhost' ||
        ip?.isLoopback == true ||
        (ip?.type == InternetAddressType.IPv4 &&
            (ip!.rawAddress[0] == 10 ||
                ip.rawAddress[0] == 192 && ip.rawAddress[1] == 168 ||
                ip.rawAddress[0] == 172 &&
                    ip.rawAddress[1] >= 16 &&
                    ip.rawAddress[1] <= 31));
    if (server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment ||
        (server.path.isNotEmpty && server.path != '/') ||
        !(server.scheme == 'https' ||
            (server.scheme == 'http' && allowLocalHttp && local)) ||
        provisionKey.isEmpty ||
        provisionSecret.isEmpty ||
        !RegExp(r'^[A-Za-z0-9_-]{1,32}$').hasMatch(prefix) ||
        [interval, apiCheckInterval, internetCheckInterval].any(
          (v) => v < const Duration(seconds: 5) || v > const Duration(days: 1),
        )) {
      throw const FormatException('Invalid monitor configuration');
    }
    for (final uri in [apiProbe, internetProbe].whereType<Uri>()) {
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment) {
        throw const FormatException('Expected HTTPS probe without credentials');
      }
    }
  }

  final Uri server;
  final String provisionKey;
  final String provisionSecret;
  final String prefix;
  final Duration interval;
  final Duration apiCheckInterval;
  final Duration internetCheckInterval;
  final Uri? apiProbe;
  final Uri? internetProbe;
}

abstract interface class CredentialStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class AndroidStore implements CredentialStore {
  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'device_monitor_v1',
      resetOnError: false,
    ),
  );

  @override
  Future<String?> read(String key) => _store.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _store.write(key: key, value: value);
}

typedef Post =
    Future<({int status, String body})> Function(Uri url, Fields body);

/// Never forward the provisioning secret or the device token through a redirect.
Future<({int status, String body})> postJson(Uri url, Fields body) =>
    _request(url, body);
Future<({int status, String body})> _request(Uri url, [Fields? body]) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  Future<({int status, String body})> send() async {
    final request = await client.openUrl(body == null ? 'GET' : 'POST', url);
    request.followRedirects = false;
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final bytes = <int>[];
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 16384) throw const FormatException();
      bytes.addAll(chunk);
    }
    return (status: response.statusCode, body: utf8.decode(bytes));
  }

  try {
    return await send().timeout(const Duration(seconds: 8));
  } finally {
    client.close(force: true);
  }
}

enum MonitorEvent {
  registered,
  sent,
  rejected,
  unavailable,
  metricsUnavailable,
  deviceInfoTimeout,
  deviceInfoUnavailable,
  packageInfoUnavailable,
  attributesUpdated,
  settingsUnavailable,
  invalidSettings,
}

class ThingsBoardSession {
  ThingsBoardSession(this.config, this.store, {this.post = postJson});

  final MonitorConfig config;
  final CredentialStore store;
  final Post post;
  String? _token;

  String _random(int length) {
    final rng = Random.secure();
    return List.generate(
      length,
      (_) => rng.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Uri _endpoint(String token, String action) =>
      config.server.replace(pathSegments: ['api', 'v1', token, action]);

  Future<void> _upload(String token, String action, Fields fields) async {
    final response = await post(_endpoint(token, action), fields);
    if (response.status == 401 || response.status == 403) {
      throw MonitorEvent.rejected;
    }
    if (response.status ~/ 100 != 2) throw MonitorEvent.unavailable;
  }

  /// Persist the requested access token *before* one-shot provisioning.
  /// If the response is lost, the next attempt first tries this same token.
  Future<bool> connect(Fields attributes) async {
    if (_token != null) return false;
    final key =
        'tb.v1.${base64Url.encode(utf8.encode([config.server.origin, config.prefix, config.provisionKey].join('|')))}';
    final saved = await store.read(key);
    final identity = saved == null
        ? <String, dynamic>{
            'name': '${config.prefix}-${_random(10)}',
            'token': _random(24),
            'ready': false,
          }
        : jsonDecode(saved) as Map<String, dynamic>;
    final token = identity['token'] as String;
    if (saved == null) {
      await store.write(key, jsonEncode(identity));
    } else {
      try {
        await _upload(token, 'attributes', attributes);
        if (identity['ready'] != true) {
          identity['ready'] = true;
          await store.write(key, jsonEncode(identity));
        }
        _token = token;
        return false;
      } on MonitorEvent catch (error) {
        if (identity['ready'] == true || error != MonitorEvent.rejected) {
          rethrow;
        }
      }
    }

    final response = await post(config.server.resolve('/api/v1/provision'), {
      'deviceName': identity['name'] as String,
      'provisionDeviceKey': config.provisionKey,
      'provisionDeviceSecret': config.provisionSecret,
      'credentialsType': 'ACCESS_TOKEN',
      'token': token,
    });
    if (response.status >= 500) throw MonitorEvent.unavailable;
    if (response.status != 200) throw MonitorEvent.rejected;
    final payload = jsonDecode(response.body) as Map<String, dynamic>;
    if (payload['status'] != 'SUCCESS' ||
        payload['credentialsType'] != 'ACCESS_TOKEN' ||
        payload['credentialsValue'] != token) {
      throw MonitorEvent.rejected;
    }
    identity['ready'] = true;
    await store.write(key, jsonEncode(identity));
    await _upload(token, 'attributes', attributes);
    _token = token;
    return true;
  }

  Future<Map<String, dynamic>> readShared() async {
    final url = _endpoint(_token!, 'attributes').replace(
      queryParameters: {
        'sharedKeys':
            'heartbeatIntervalSec,apiCheckIntervalSec,internetCheckIntervalSec,internetUrls',
      },
    );
    final response = await _request(url);
    if (response.status != 200) throw MonitorEvent.settingsUnavailable;
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (!data.containsKey('shared')) return {};
    return data['shared'] as Map<String, dynamic>;
  }

  Future<void> sendAttributes(Fields attributes) =>
      _upload(_token!, 'attributes', attributes);

  Future<void> send(Fields telemetry) =>
      _upload(_token!, 'telemetry', telemetry);
}

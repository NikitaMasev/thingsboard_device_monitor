import 'dart:convert';

import 'package:thingsboard_device_monitor/src/thingsboard.dart';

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

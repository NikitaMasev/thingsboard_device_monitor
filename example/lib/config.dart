// Build-time inputs for this demo only.
// ignore_for_file: do_not_use_environment

import 'package:flutter/foundation.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

MonitorConfig? exampleConfig() {
  const origin = String.fromEnvironment('TB_SERVER');
  const key = String.fromEnvironment('TB_PROVISION_KEY');
  const secret = String.fromEnvironment('TB_PROVISION_SECRET');
  const api = String.fromEnvironment('API_PROBE');
  const external = String.fromEnvironment('INTERNET_PROBE');
  if (origin.isEmpty ||
      key.isEmpty ||
      secret.isEmpty ||
      key == 'YOUR_PROFILE_KEY' ||
      secret == 'YOUR_PROFILE_SECRET') {
    return null;
  }
  try {
    final server = Uri.parse(origin);
    return MonitorConfig(
      server: server,
      prefix: 'APP',
      provisionKey: key,
      provisionSecret: secret,
      apiProbe: api.isEmpty ? null : Uri.parse(api),
      internetProbe: external.isEmpty ? null : Uri.parse(external),
      allowLocalHttp: kDebugMode && server.host == '127.0.0.1',
    );
  } on FormatException {
    return null;
  }
}

import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';

enum TelemetryResult { sent, sentWithoutExtras, invalidExtras }

abstract interface class MonitoringSession {
  MonitorConfig get config;
  Future<bool> connect(Fields attributes);
  Future<Map<String, dynamic>> readShared();
  Future<void> sendAttributes(Fields fields);
  Future<TelemetryResult> send(Fields fields, {Fields extra = const {}});
}

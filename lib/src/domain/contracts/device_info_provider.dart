import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';

abstract interface class DeviceInfoProvider {
  Future<Fields> attributes(void Function(MonitorEvent) notify);
  Future<Fields> sample();
}

const androidAttributeKeys = {
  'model',
  'androidVersion',
  'androidSdk',
  'appVersion',
  'appBuild',
};

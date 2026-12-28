/// Installations, foreground telemetry and HTTPS probes for ThingsBoard.
///
/// Initialize Flutter bindings before starting a `DeviceMonitor`.
/// Keep one monitor in the application scope and dispose it with its owner.
library;

export 'package:thingsboard_device_monitor/src/device_monitor.dart'
    show DeviceMonitor;
export 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart'
    show Fields, MonitorConfig;
export 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart'
    show MonitorEvent, MonitorException, MonitorOperation;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:thingsboard_device_monitor/src/data/thingsboard_session.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';
import 'package:thingsboard_device_monitor/src/domain/monitoring_scheduler.dart';
import 'package:thingsboard_device_monitor/src/infra/network/https_connectivity_probe.dart';
import 'package:thingsboard_device_monitor/src/infra/network/thingsboard_network_client.dart';
import 'package:thingsboard_device_monitor/src/infra/persistent/secure_credential_store.dart';
import 'package:thingsboard_device_monitor/src/infra/services/android_device_info_provider.dart';

/// One foreground monitor per application scope. Pair [start] with [dispose].
class DeviceMonitor with WidgetsBindingObserver {
  DeviceMonitor(
    final MonitorConfig config, {
    this.metrics,
    this.onEvent,
    this.onFailure,
  }) : _scheduler = MonitoringScheduler(
         session: ThingsBoardSession(
           config: config,
           credentialStore: SecureCredentialStore(),
           networkClient: const HttpThingsBoardClient(),
         ),
         device: AndroidDeviceInfoProvider(),
         probe: const HttpsConnectivityProbe(),
         metrics: metrics,
         onEvent: onEvent,
         onFailure: onFailure,
       );

  @visibleForTesting
  DeviceMonitor.test(this._scheduler)
    : metrics = _scheduler.metrics,
      onEvent = _scheduler.onEvent,
      onFailure = _scheduler.onFailure;

  final MonitoringScheduler _scheduler;
  final FutureOr<Fields> Function()? metrics;
  final void Function(MonitorEvent)? onEvent;
  final void Function(MonitorException)? onFailure;
  bool _started = false;

  void start() {
    if (_started) {
      return;
    }
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _scheduler.resume();
    }
  }

  @override
  void didChangeAppLifecycleState(final AppLifecycleState state) {
    if (!_started) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _scheduler.resume();
    } else {
      _scheduler.pause();
    }
  }

  void dispose() {
    if (!_started) {
      return;
    }
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _scheduler.dispose();
  }
}

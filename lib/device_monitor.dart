import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';

import 'src/diagnostics.dart';
import 'src/thingsboard.dart';

export 'src/thingsboard.dart' show Fields, MonitorConfig, MonitorEvent;

/// Foreground-only monitor. Create one per app scope and dispose it with the scope.
class DeviceMonitor with WidgetsBindingObserver {
  DeviceMonitor(MonitorConfig config, {this.metrics, this.onEvent})
    : _session = ThingsBoardSession(config, AndroidStore()),
      _sample = androidSample {
    // The plugin caches late results, including those arriving after a timeout.
    final device = DeviceInfoPlugin();
    _attributes = () => androidAttributes(device, _notify);
  }

  @visibleForTesting
  DeviceMonitor.test(
    this._session,
    this._attributes,
    this._sample, {
    this.metrics,
    this.onEvent,
  });

  final ThingsBoardSession _session;
  late final Future<Fields> Function() _attributes;
  final Future<Fields> Function(MonitorConfig) _sample;
  final FutureOr<Fields> Function()? metrics;
  final void Function(MonitorEvent)? onEvent;
  Timer? _timer;
  bool _started = false;
  bool _busy = false;
  bool _connected = false;
  final _missingAttributes = {...androidAttributeKeys};
  int _sequence = 0;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _resume();
    }
  }

  void _resume() {
    if (_timer != null || !_started) return;
    _timer = Timer.periodic(
      _session.config.interval,
      (_) => unawaited(_tick()),
    );
    unawaited(_tick());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  void _notify(MonitorEvent event) {
    if (!_started) return;
    try {
      onEvent?.call(event);
    } on Object {
      // Host logging must never break telemetry or the app.
    }
  }

  Future<Fields> _custom() async {
    final collect = metrics;
    if (collect == null) return {};
    try {
      final extra = await Future<Fields>.sync(
        collect,
      ).timeout(const Duration(seconds: 2));
      jsonEncode(extra);
      return extra;
    } on Object {
      _notify(MonitorEvent.metricsUnavailable);
      return {};
    }
  }

  // A slow platform channel must not leave the device partially described for
  // the rest of the session. Retry after telemetry, using the existing token.
  Future<void> _retryAttributes() async {
    final attributes = await _attributes();
    if (_timer == null) return;
    final patch = {
      for (final entry in attributes.entries)
        if (_missingAttributes.contains(entry.key)) entry.key: entry.value,
    };
    if (patch.isEmpty) return;
    await _session.sendAttributes(patch);
    _missingAttributes.removeAll(patch.keys);
    _notify(MonitorEvent.attributesUpdated);
  }

  Future<void> _tick() async {
    if (_busy || _timer == null) return;
    _busy = true;
    try {
      if (!_connected) {
        final attributes = await _attributes();
        if (_timer == null) return;
        final registered = await _session.connect(attributes);
        _connected = true;
        _missingAttributes.removeAll(attributes.keys);
        if (registered) _notify(MonitorEvent.registered);
      }
      if (_timer == null) return;
      final (sample, custom) = await (_sample(_session.config), _custom()).wait;
      if (_timer == null) return;
      await _session.send({...custom, ...sample, 'heartbeat': ++_sequence});
      _notify(MonitorEvent.sent);
      if (_timer != null && _missingAttributes.isNotEmpty) {
        await _retryAttributes();
      }
    } on MonitorEvent catch (event) {
      _notify(event);
    } on Object {
      // Raw exceptions can contain a device token in the URL.
      _notify(MonitorEvent.unavailable);
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _timer = null;
  }
}

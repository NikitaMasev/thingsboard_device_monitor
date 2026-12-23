import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/widgets.dart';

import 'src/diagnostics.dart';
import 'src/thingsboard.dart';
import 'src/monitor_settings.dart';
import 'package:flutter/foundation.dart' show listEquals;

export 'src/thingsboard.dart' show Fields, MonitorConfig, MonitorEvent;

/// Foreground-only monitor. Create one per app scope and dispose it with the scope.
class DeviceMonitor with WidgetsBindingObserver {
  DeviceMonitor(MonitorConfig config, {this.metrics, this.onEvent})
    : _session = ThingsBoardSession(config, AndroidStore()),
      _sample = androidSample {
    // The plugin caches late results, including those arriving after a timeout.
    _readShared = _session.readShared;
    _probe = probe;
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
    Future<Map<String, dynamic>> Function()? readShared,
    Probe? runProbe,
  }) {
    _readShared = readShared;
    _probe = runProbe;
  }

  final ThingsBoardSession _session;
  late final Future<Fields> Function() _attributes;
  final Future<Fields> Function(MonitorConfig) _sample;
  final FutureOr<Fields> Function()? metrics;
  final void Function(MonitorEvent)? onEvent;
  late final Future<Map<String, dynamic>> Function()? _readShared;
  late final Probe? _probe;
  late final MonitorSettings _defaults = MonitorSettings.defaults(
    _session.config,
  );
  late MonitorSettings _settings = _defaults;
  final _api = _Check();
  final _internet = _Check();
  Timer? _timer;
  Timer? _refresh;
  Timer? _retry;
  Future<void>? _connecting;
  bool _started = false;
  bool _visible = false;
  bool _busy = false;
  int _epoch = 0;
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

  bool _current(int epoch) => _visible && _started && epoch == _epoch;

  void _resume() {
    if (_visible || !_started) return;
    _visible = true;
    unawaited(_open(++_epoch));
  }

  Future<void> _connect() async {
    final attributes = await _attributes();
    if (!_visible) return;
    final registered = await _session.connect(attributes);
    _connected = true;
    _missingAttributes.removeAll(attributes.keys);
    if (registered) _notify(MonitorEvent.registered);
  }

  Future<void> _open(int epoch) async {
    try {
      if (!_connected) {
        await (_connecting ??= _connect().whenComplete(() {
          _connecting = null;
        }));
      }
      if (!_current(epoch)) return;
      await _reload(epoch, initial: true);
    } on Object catch (e) {
      if (!_current(epoch)) return;
      _notify(e is MonitorEvent ? e : MonitorEvent.unavailable);
      _retry = Timer(_settings.heartbeat, () => unawaited(_open(epoch)));
    }
  }

  Future<void> _reload(int epoch, {bool initial = false}) async {
    final read = _readShared;
    var plan = _settings;
    if (read != null) {
      try {
        final data = await read();
        if (!_current(epoch)) return;
        plan = _settings.merge(
          data,
          _defaults,
          () => _notify(MonitorEvent.invalidSettings),
        );
      } on Object {
        if (!_current(epoch)) return;
        _notify(MonitorEvent.settingsUnavailable);
      }
    }
    if (!_current(epoch)) return;
    if (read != null) {
      _refresh = Timer(
        const Duration(minutes: 1),
        () => unawaited(_reload(epoch)),
      );
    }
    final run = _probe;
    if (run != null) {
      if (initial || plan.api != _settings.api) {
        _api.schedule(
          plan.api,
          () => measureApi(_session.config.apiProbe, run),
          immediate: initial,
          enabled: _session.config.apiProbe != null,
        );
      }
      final changed = !listEquals(plan.urls, _settings.urls);
      if (initial || changed || plan.internet != _settings.internet) {
        _internet.schedule(
          plan.internet,
          () => measureInternet(plan.urls, run),
          immediate: initial || changed,
          enabled: plan.urls.isNotEmpty,
        );
      }
    }
    if (initial || plan.heartbeat != _settings.heartbeat) {
      _timer?.cancel();
      _timer = Timer.periodic(plan.heartbeat, (_) => unawaited(_tick(epoch)));
    }
    _settings = plan;
    if (initial) unawaited(_tick(epoch));
  }

  void _pause() {
    _visible = false;
    _epoch++;
    _timer?.cancel();
    _refresh?.cancel();
    _retry?.cancel();
    _timer = null;
    _api.stop();
    _internet.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resume();
    } else {
      _pause();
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
  Future<void> _retryAttributes(int epoch) async {
    final attributes = await _attributes();
    if (!_current(epoch)) return;
    final patch = {
      for (final entry in attributes.entries)
        if (_missingAttributes.contains(entry.key)) entry.key: entry.value,
    };
    if (patch.isEmpty) return;
    await _session.sendAttributes(patch);
    _missingAttributes.removeAll(patch.keys);
    _notify(MonitorEvent.attributesUpdated);
  }

  Future<void> _tick(int epoch) async {
    if (_busy || !_current(epoch)) return;
    _busy = true;
    try {
      final (sample, custom) = await (_sample(_session.config), _custom()).wait;
      if (!_current(epoch)) return;
      final (api, internet) = await (_api.result, _internet.result).wait;
      if (!_current(epoch)) return;
      await _session.send({
        ...custom,
        ...sample,
        ...api,
        ...internet,
        'heartbeat': ++_sequence,
      });
      if (!_current(epoch)) return;
      _notify(MonitorEvent.sent);
      if (_missingAttributes.isNotEmpty) await _retryAttributes(epoch);
    } on MonitorEvent catch (event) {
      _notify(event);
    } on Object {
      _notify(MonitorEvent.unavailable);
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    if (!_started) return;
    _started = false;
    WidgetsBinding.instance.removeObserver(this);
    _pause();
  }
}

/// One independent schedule per check. Pings carry the latest observation,
/// including its original timestamp, even if a check runs less often.
class _Check {
  Timer? _timer;
  Future<Fields> result = Future.value({});
  bool _busy = false;
  int _generation = 0;
  void schedule(
    Duration period,
    Future<Fields> Function() task, {
    required bool immediate,
    required bool enabled,
  }) {
    _timer?.cancel();
    if (immediate) stop();
    final generation = _generation;
    void run() {
      if (_busy) return;
      _busy = true;
      result = Future.sync(task)
          .catchError((Object error) => <String, Object>{})
          .whenComplete(() {
            if (_generation == generation) _busy = false;
          });
    }

    if (immediate) run();
    if (enabled) _timer = Timer.periodic(period, (_) => run());
  }

  void stop() {
    _timer?.cancel();
    _generation++;
    _busy = false;
    result = Future.value({});
  }
}

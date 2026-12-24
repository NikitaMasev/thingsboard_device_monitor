import 'dart:async';

import 'package:thingsboard_device_monitor/src/domain/contracts/connectivity_probe.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/device_info_provider.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/monitoring_session.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_settings.dart';
import 'package:thingsboard_device_monitor/src/domain/probe_measurements.dart';
import 'package:thingsboard_device_monitor/src/domain/retry_policy.dart';

final class MonitoringScheduler {
  MonitoringScheduler({
    required this._session,
    required this._device,
    required final ConnectivityProbe probe,
    this.metrics,
    this.onEvent,
    this.onFailure,
  }) : _checks = ProbeMeasurements(probe);

  static const _refreshPeriod = Duration(minutes: 1);

  final MonitoringSession _session;
  final DeviceInfoProvider _device;
  final ProbeMeasurements _checks;
  final FutureOr<Fields> Function()? metrics;
  final void Function(MonitorEvent)? onEvent;
  final void Function(MonitorException)? onFailure;

  late final _defaults = MonitorSettings.defaults(_session.config);
  late MonitorSettings _settings = _defaults;
  final _api = _Check();
  final _internet = _Check();
  final _missingAttributes = {...androidAttributeKeys};
  final _registrationRetry = RetryPolicy();
  final _settingsRetry = RetryPolicy();
  final _uploadRetry = RetryPolicy();

  Timer? _timer;
  Timer? _refresh;
  Timer? _retry;
  Future<void>? _connecting;
  bool _connected = false;
  bool _visible = false;
  bool _busy = false;
  int? _queuedResume;
  int _epoch = 0;
  int _sequence = 0;

  bool _current(final int epoch) => _visible && _epoch == epoch;

  void resume() {
    if (_visible) {
      return;
    }
    _visible = true;
    _epoch++;
    if (!(_retry?.isActive ?? false)) {
      unawaited(_open(_epoch));
    }
  }

  void pause() {
    _visible = false;
    _epoch++;
    _queuedResume = null;
    _timer?.cancel();
    _refresh?.cancel();
    _api.stop();
    _internet.stop();
  }

  void dispose() {
    pause();
    _retry?.cancel();
    _registrationRetry.reset();
    _settingsRetry.reset();
    _uploadRetry.reset();
  }

  Future<void> _connect() async {
    final attributes = await _device.attributes(_notify);
    if (!_visible) {
      return;
    }
    final registered = await _session.connect(attributes);
    _connected = true;
    _missingAttributes.removeAll(attributes.keys);
    if (registered) {
      _notify(MonitorEvent.registered);
    }
  }

  Future<void> _open(final int epoch) async {
    try {
      if (!_connected) {
        await (_connecting ??= _connect().whenComplete(() {
          _connecting = null;
        }));
      }
      if (!_current(epoch)) {
        return;
      }
      _registrationRetry.reset();
      await _reload(epoch, initial: true);
    } on Object catch (error) {
      if (!_current(epoch)) {
        return;
      }
      final failure = _failure(error, MonitorOperation.provisioning);
      final delay = _registrationRetry.delay(failure, _settings.heartbeat);
      // A quick background/foreground transition must not bypass Retry-After.
      _retry = Timer(delay, () {
        if (_visible) {
          unawaited(_open(_epoch));
        }
      });
      _report(failure);
    }
  }

  Future<void> _reload(final int epoch, {final bool initial = false}) async {
    var plan = _settings;
    if (!_settingsRetry.blocked) {
      try {
        final data = await _session.readShared();
        if (!_current(epoch)) {
          return;
        }
        plan = _settings.merge(
          data,
          _defaults,
          () => _notify(MonitorEvent.invalidSettings),
        );
        _settingsRetry.reset();
      } on Object catch (error) {
        if (!_current(epoch)) {
          return;
        }
        final failure = _failure(error, MonitorOperation.settings);
        _settingsRetry.throttle(failure, _refreshPeriod);
        _report(failure);
      }
    }
    if (!_current(epoch)) {
      return;
    }
    _refresh = Timer(_refreshPeriod, () => unawaited(_reload(epoch)));
    _scheduleChecks(plan, initial: initial);
    if (initial || plan.heartbeat != _settings.heartbeat) {
      _timer?.cancel();
      _timer = Timer.periodic(plan.heartbeat, (_) => unawaited(_tick(epoch)));
    }
    _settings = plan;
    if (initial) {
      unawaited(_tick(epoch, afterResume: true));
    }
  }

  void _scheduleChecks(
    final MonitorSettings plan, {
    required final bool initial,
  }) {
    if (initial || plan.api != _settings.api) {
      final target = _session.config.apiProbe;
      _api.schedule(
        plan.api,
        () => _checks.api(target),
        immediate: initial,
        enabled: target != null,
      );
    }
    final changed = !_settings.hasSameTargets(plan);
    if (initial || changed || plan.internet != _settings.internet) {
      _internet.schedule(
        plan.internet,
        () => _checks.internet(plan.urls),
        immediate: initial || changed,
        enabled: plan.urls.isNotEmpty,
      );
    }
  }

  Future<Fields> _custom() async {
    final collect = metrics;
    if (collect == null) {
      return {};
    }
    try {
      return await Future<Fields>.sync(collect).timeout(
        const Duration(seconds: 2),
      );
    } on Object {
      _notify(MonitorEvent.metricsUnavailable);
      return {};
    }
  }

  Future<void> _retryAttributes(final int epoch) async {
    final attributes = await _device.attributes(_notify);
    if (!_current(epoch)) {
      return;
    }
    final patch = {
      for (final entry in attributes.entries)
        if (_missingAttributes.contains(entry.key)) entry.key: entry.value,
    };
    if (patch.isEmpty) {
      return;
    }
    await _session.sendAttributes(patch);
    _missingAttributes.removeAll(patch.keys);
    if (_current(epoch)) {
      _notify(MonitorEvent.attributesUpdated);
    }
  }

  Future<void> _tick(final int epoch, {final bool afterResume = false}) async {
    if (!_current(epoch) || _uploadRetry.blocked) {
      return;
    }
    if (_busy) {
      // Only a new foreground generation needs a catch-up ping.
      if (afterResume) {
        _queuedResume = epoch;
      }
      return;
    }
    _busy = true;
    try {
      final (sample, custom) = await (_device.sample(), _custom()).wait;
      if (!_current(epoch)) {
        return;
      }
      final (api, internet) = await (_api.result, _internet.result).wait;
      if (!_current(epoch)) {
        return;
      }
      final result = await _session.send({
        ...sample,
        ...api,
        ...internet,
        'heartbeat': ++_sequence,
      }, extra: custom);
      if (!_current(epoch)) {
        return;
      }
      _uploadRetry.reset();
      if (result == TelemetryResult.sentWithoutExtras) {
        _notify(MonitorEvent.metricsTooLarge);
      } else if (result == TelemetryResult.invalidExtras) {
        _notify(MonitorEvent.metricsUnavailable);
      }
      _notify(MonitorEvent.sent);
      if (_current(epoch) && _missingAttributes.isNotEmpty) {
        await _retryAttributes(epoch);
      }
    } on Object catch (error) {
      if (_current(epoch)) {
        final failure = _failure(error, MonitorOperation.telemetry);
        if (failure.operation != MonitorOperation.attributes) {
          _uploadRetry.throttle(failure, _settings.heartbeat);
        }
        _report(failure);
      }
    } finally {
      _busy = false;
      final queued = _queuedResume;
      _queuedResume = null;
      if (queued != null && _current(queued)) {
        unawaited(_tick(queued));
      }
    }
  }

  MonitorException _failure(final Object error, final MonitorOperation stage) =>
      error is MonitorException
      ? error
      : MonitorException(
          event: stage == MonitorOperation.settings
              ? MonitorEvent.settingsUnavailable
              : MonitorEvent.unavailable,
          operation: stage,
        );

  void _report(final MonitorException failure) {
    _notify(failure.event);
    if (_visible) {
      try {
        onFailure?.call(failure);
      } on Object {
        // Observers belong to the host app.
      }
    }
  }

  void _notify(final MonitorEvent event) {
    if (!_visible) {
      return;
    }
    try {
      onEvent?.call(event);
    } on Object {
      // A broken logging callback must never interrupt monitoring.
    }
  }
}

/// One independent schedule per check. Pings carry the latest observation,
/// including its original timestamp, even if a check runs less often.
final class _Check {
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
    if (immediate) {
      stop();
    }
    final generation = _generation;
    void run() {
      if (_busy) {
        return;
      }
      _busy = true;
      result = Future.sync(task)
          .catchError((_) => <String, Object>{})
          .whenComplete(() {
            if (_generation == generation) {
              _busy = false;
            }
          });
    }

    if (immediate) {
      run();
    }
    if (enabled) {
      _timer = Timer.periodic(period, (_) => run());
    }
  }

  void stop() {
    _timer?.cancel();
    _generation++;
    _busy = false;
    result = Future.value({});
  }
}

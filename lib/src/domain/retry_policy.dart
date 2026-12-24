import 'dart:async';
import 'dart:math';

import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';

/// A single transient failure keeps the normal interval. Repeated failures
/// back off independently for settings and telemetry.
final class RetryPolicy {
  int _failures = 0;
  Timer? _cooldown;

  bool get blocked => _cooldown?.isActive ?? false;

  Duration delay(final MonitorException error, final Duration interval) {
    _failures++;
    final base =
        error.event == MonitorEvent.rejected ||
            error.event == MonitorEvent.invalidIdentity
        ? max(interval.inSeconds, 300)
        : interval.inSeconds;
    final seconds = min(max(900, base), base * (1 << min(_failures - 1, 8)));
    final jitter = _failures == 1 ? 0 : Random().nextInt(seconds ~/ 5 + 1);
    final delay = Duration(seconds: seconds + jitter);
    final retryAfter = error.retryAfter;
    return retryAfter != null && retryAfter > delay ? retryAfter : delay;
  }

  void throttle(final MonitorException error, final Duration interval) {
    final wait = delay(error, interval);
    if (wait > interval || error.event == MonitorEvent.rateLimited) {
      _cooldown?.cancel();
      _cooldown = Timer(wait, () => _cooldown = null);
    }
  }

  void reset() {
    _cooldown?.cancel();
    _cooldown = null;
    _failures = 0;
  }
}

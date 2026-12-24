import 'dart:convert';

import 'package:thingsboard_device_monitor/src/domain/contracts/connectivity_probe.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';

final class ProbeMeasurements {
  const ProbeMeasurements(this._probe);

  final ConnectivityProbe _probe;

  Future<Fields> api(final Uri? target) async {
    final result = target == null
        ? const ProbeResult(ProbeStatus.disabled)
        : await _probe.check(target, ProbeTarget.api);
    return result.toFields('api');
  }

  Future<Fields> internet(final List<Uri> urls) async {
    final results = await Future.wait(
      urls.map((final url) => _probe.check(url, ProbeTarget.internet)),
    );
    final summary = results.isEmpty
        ? const ProbeResult(ProbeStatus.disabled)
        : results.firstWhere(
            (final result) => result.status != ProbeStatus.ok,
            orElse: () => results.first,
          );
    return {
      ...summary.toFields('internet'),
      'internetResults': jsonEncode([
        for (final (index, result) in results.indexed)
          result.forTarget(urls[index]),
      ]),
    };
  }
}

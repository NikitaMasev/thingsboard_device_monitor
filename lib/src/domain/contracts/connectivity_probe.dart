import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';

abstract interface class ConnectivityProbe {
  Future<ProbeResult> check(Uri uri, ProbeTarget target);
}

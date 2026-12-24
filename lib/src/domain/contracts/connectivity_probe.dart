import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';

enum ProbeTarget { api, internet }

abstract interface class ConnectivityProbe {
  Future<ProbeResult> check(Uri uri, ProbeTarget target);
}

import 'dart:async';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'thingsboard.dart';

Future<T?> _optional<T>(
  Future<T> Function() task, {
  void Function(Object)? onFailure,
}) async {
  try {
    return await task().timeout(const Duration(seconds: 3));
  } on Object catch (error) {
    onFailure?.call(error);
    return null;
  }
}

const androidAttributeKeys = {
  'model',
  'androidVersion',
  'androidSdk',
  'appVersion',
  'appBuild',
};

Future<Fields> androidAttributes(
  DeviceInfoPlugin device,
  void Function(MonitorEvent) notify,
) async {
  final (info, package) = await (
    _optional(
      () => device.androidInfo,
      onFailure: (error) => notify(
        error is TimeoutException
            ? MonitorEvent.deviceInfoTimeout
            : MonitorEvent.deviceInfoUnavailable,
      ),
    ),
    _optional(
      PackageInfo.fromPlatform,
      onFailure: (_) => notify(MonitorEvent.packageInfoUnavailable),
    ),
  ).wait;
  return {
    'simulated': false,
    if (info != null) ...{
      'model': info.model,
      'androidVersion': info.version.release,
      'androidSdk': info.version.sdkInt,
    },
    if (package != null) ...{
      'appVersion': package.version,
      'appBuild': package.buildNumber,
    },
  };
}

String networkName(List<ConnectivityResult>? transports) {
  if (transports == null) return 'Unknown';
  if (transports.contains(ConnectivityResult.wifi)) return 'Wi-Fi';
  if (transports.contains(ConnectivityResult.mobile)) return 'Mobile';
  if (transports.contains(ConnectivityResult.ethernet)) return 'Ethernet';
  if (transports.contains(ConnectivityResult.vpn)) return 'VPN';
  if (transports.contains(ConnectivityResult.none)) return 'Offline';
  return 'Other';
}

/// A response, including 401/404/405, confirms transport reachability.
/// The HTTP code is reported separately from the DNS/TCP/TLS result.
Future<Fields> probe(Uri? uri, String prefix) async {
  final key = '${prefix}Status';
  if (uri == null) return {key: 'DISABLED'};
  final watch = Stopwatch()..start();
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  Future<int> head() async {
    final request = await client.headUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    return response.statusCode;
  }

  try {
    final status = await head().timeout(const Duration(seconds: 6));
    return {
      key: 'OK',
      '${prefix}HttpStatus': status,
      '${prefix}LatencyMs': watch.elapsedMilliseconds,
    };
  } on TimeoutException {
    return {key: 'TIMEOUT'};
  } on TlsException {
    return {key: 'TLS_ERROR'};
  } on SocketException catch (error) {
    final message = error.message.toLowerCase();
    return {
      key: message.contains('host lookup')
          ? 'DNS_ERROR'
          : message.contains('timed out')
          ? 'TIMEOUT'
          : 'NETWORK_ERROR',
    };
  } on IOException {
    return {key: 'NETWORK_ERROR'};
  } finally {
    client.close(force: true);
  }
}

Future<Fields> androidSample(MonitorConfig config) async {
  final (network, battery, api, internet) = await (
    _optional(() => Connectivity().checkConnectivity()),
    _optional(() => Battery().batteryLevel),
    probe(config.apiProbe, 'api'),
    probe(config.internetProbe, 'internet'),
  ).wait;
  return {
    'networkType': networkName(network),
    if (network != null) 'vpn': network.contains(ConnectivityResult.vpn),
    if (battery != null && battery >= 0) 'batteryPercent': battery,
    ...api,
    ...internet,
    if (!api.containsKey('apiLatencyMs')) 'apiLatencyMs': -1,
    if (!api.containsKey('apiHttpStatus')) 'apiHttpStatus': -1,
    if (!internet.containsKey('internetHttpStatus')) 'internetHttpStatus': -1,
    if (!internet.containsKey('internetLatencyMs')) 'internetLatencyMs': -1,
  };
}

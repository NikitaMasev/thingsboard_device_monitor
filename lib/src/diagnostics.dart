import 'dart:async';
import 'dart:io';
import 'dart:convert';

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
  if (prefix == 'internet') {
    // Shared targets must never send a probe into a tablet's private network.
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (url, proxyHost, proxyPort) async {
      final addresses = await InternetAddress.lookup(
        url.host,
      ).timeout(const Duration(seconds: 4));
      final targets = addresses.where(publicAddress).toList();
      if (targets.isEmpty) throw const SocketException('No public host');
      // Keep the hostname returned by lookup for TLS and connect to this exact IP.
      final address = targets.firstWhere(
        (a) => a.type == InternetAddressType.IPv4,
        orElse: () => targets.first,
      );
      return SecureSocket.startConnect(address, url.port);
    };
  }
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

bool publicAddress(InternetAddress address) {
  final b = address.rawAddress;
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return false;
  }
  if (b.length == 16) {
    return (b[0] & 0xe0) == 0x20 &&
        !(b[0] == 0x20 && b[1] == 1 && b[2] == 13 && b[3] == 184);
  }
  return !(b[0] == 0 ||
      b[0] == 10 ||
      b[0] == 127 ||
      b[0] >= 224 ||
      b[0] == 100 && b[1] >= 64 && b[1] <= 127 ||
      b[0] == 169 && b[1] == 254 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
      b[0] == 192 && (b[1] == 168 || b[1] == 0) ||
      b[0] == 198 && (b[1] == 18 || b[1] == 19));
}

Future<Fields> androidSample(MonitorConfig config) async {
  final (network, battery) = await (
    _optional(() => Connectivity().checkConnectivity()),
    _optional(() => Battery().batteryLevel),
  ).wait;
  return {
    'networkType': networkName(network),
    if (network != null) 'vpn': network.contains(ConnectivityResult.vpn),
    'batteryPercent': ?battery,
  };
}

typedef Probe = Future<Fields> Function(Uri? uri, String prefix);

Future<Fields> measureApi(Uri? target, Probe run) async {
  final result = await run(target, 'api');
  return {
    'apiHttpStatus': -1,
    'apiLatencyMs': -1,
    ...result,
    'apiCheckedAt': DateTime.now().millisecondsSinceEpoch,
  };
}

Future<Fields> measureInternet(List<Uri> urls, Probe run) async {
  final results = await Future.wait(
    urls.map((url) async {
      final r = await run(url, 'internet');
      return <String, Object>{
        'url': url.toString(),
        'status': r['internetStatus']!,
        'httpStatus': r['internetHttpStatus'] ?? -1,
        'latencyMs': r['internetLatencyMs'] ?? -1,
      };
    }),
  );
  final summary = results.isEmpty
      ? null
      : results.firstWhere(
          (r) => r['status'] != 'OK',
          orElse: () => results.first,
        );
  return {
    'internetStatus': summary?['status'] ?? 'DISABLED',
    'internetHttpStatus': summary?['httpStatus'] ?? -1,
    'internetLatencyMs': summary?['latencyMs'] ?? -1,
    'internetCheckedAt': DateTime.now().millisecondsSinceEpoch,
    'internetResults': jsonEncode(results),
  };
}

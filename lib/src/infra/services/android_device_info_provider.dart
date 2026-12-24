import 'dart:async';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:thingsboard_device_monitor/src/domain/contracts/device_info_provider.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';

final class AndroidDeviceInfoProvider implements DeviceInfoProvider {
  final DeviceInfoPlugin _device = DeviceInfoPlugin();

  @override
  Future<Fields> attributes(
    final void Function(MonitorEvent) notify,
  ) async {
    final (info, package) = await (
      _optional(
        () => _device.androidInfo,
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

  @override
  Future<Fields> sample() async {
    final (network, battery) = await (
      _optional(() => Connectivity().checkConnectivity()),
      _optional(() => Battery().batteryLevel),
    ).wait;
    return {
      'networkType': _networkName(network),
      if (network != null) 'vpn': network.contains(ConnectivityResult.vpn),
      'batteryPercent': ?battery,
    };
  }

  String _networkName(List<ConnectivityResult>? transports) {
    if (transports == null) {
      return 'Unknown';
    }
    if (transports.contains(ConnectivityResult.wifi)) {
      return 'Wi-Fi';
    }
    if (transports.contains(ConnectivityResult.mobile)) {
      return 'Mobile';
    }
    if (transports.contains(ConnectivityResult.ethernet)) {
      return 'Ethernet';
    }
    if (transports.contains(ConnectivityResult.vpn)) {
      return 'VPN';
    }
    if (transports.contains(ConnectivityResult.none)) {
      return 'Offline';
    }
    return 'Other';
  }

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
}

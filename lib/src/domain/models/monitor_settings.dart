import 'dart:convert';
import 'dart:io';

import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';

/// Missing fields reset to defaults. Invalid fields keep their last value.
final class MonitorSettings {
  MonitorSettings({
    required this.heartbeat,
    required this.api,
    required this.internet,
    required final Iterable<Uri> urls,
  }) : urls = List.unmodifiable(urls);

  factory MonitorSettings.defaults(final MonitorConfig config) =>
      MonitorSettings(
        heartbeat: config.interval,
        api: config.apiCheckInterval,
        internet: config.internetCheckInterval,
        urls: [?config.internetProbe],
      );

  static const _heartbeatKey = 'heartbeatIntervalSec';
  static const _apiKey = 'apiCheckIntervalSec';
  static const _internetKey = 'internetCheckIntervalSec';
  static const _targetsKey = 'internetUrls';
  static const keys = [_heartbeatKey, _apiKey, _internetKey, _targetsKey];

  final Duration heartbeat;
  final Duration api;
  final Duration internet;
  final List<Uri> urls;

  bool hasSameTargets(final MonitorSettings other) =>
      urls.length == other.urls.length &&
      urls.indexed.every((final item) => item.$2 == other.urls[item.$1]);

  MonitorSettings merge(
    final Map<String, dynamic> attrs,
    final MonitorSettings defaults,
    final void Function() invalid,
  ) {
    Duration seconds(String key, Duration fallback, Duration previous) {
      if (!attrs.containsKey(key)) {
        return fallback;
      }
      final value = attrs[key];
      if (value is int &&
          value >= 0 &&
          value <= MonitorConfig.maxInterval.inSeconds &&
          MonitorConfig.validInterval(Duration(seconds: value))) {
        return Duration(seconds: value);
      }
      invalid();
      return previous;
    }

    List<Uri> targets() {
      if (!attrs.containsKey(_targetsKey)) {
        return defaults.urls;
      }
      try {
        final Object? raw = attrs[_targetsKey];
        final Object? values = raw is String ? jsonDecode(raw) : raw;
        if (values is! List<dynamic> || values.length > 8) {
          throw const FormatException();
        }
        final result = <Uri>{};
        for (final value in values) {
          if (value is! String ||
              value.length > 512 ||
              RegExp(r'\s').hasMatch(value)) {
            throw const FormatException();
          }
          final uri = Uri.parse(value);
          if (uri.scheme != 'https' ||
              !uri.host.contains('.') ||
              uri.port != 443 ||
              uri.userInfo.isNotEmpty ||
              uri.hasQuery ||
              uri.hasFragment ||
              InternetAddress.tryParse(uri.host) != null ||
              uri.host.endsWith('.local') ||
              uri.host.endsWith('.localhost')) {
            throw const FormatException();
          }
          result.add(uri);
        }
        return result.toList(growable: false);
      } on FormatException {
        invalid();
        return urls;
      }
    }

    return MonitorSettings(
      heartbeat: seconds(_heartbeatKey, defaults.heartbeat, heartbeat),
      api: seconds(_apiKey, defaults.api, api),
      internet: seconds(_internetKey, defaults.internet, internet),
      urls: targets(),
    );
  }
}

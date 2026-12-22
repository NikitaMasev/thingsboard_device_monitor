import 'dart:convert';
import 'dart:io';
import 'thingsboard.dart';

/// Missing attributes reset to local defaults. Reject invalid fields independently.
class MonitorSettings {
  MonitorSettings(this.heartbeat, this.api, this.internet, this.urls);

  factory MonitorSettings.defaults(MonitorConfig config) => MonitorSettings(
    config.interval,
    config.apiCheckInterval,
    config.internetCheckInterval,
    [?config.internetProbe],
  );

  final Duration heartbeat;
  final Duration api;
  final Duration internet;
  final List<Uri> urls;

  MonitorSettings merge(
    Map<String, dynamic> attrs,
    MonitorSettings defaults,
    void Function() invalid,
  ) {
    Duration seconds(String key, Duration fallback, Duration previous) {
      if (!attrs.containsKey(key)) return fallback;
      final value = attrs[key];
      if (value is int && value >= 5 && value <= 86400) {
        return Duration(seconds: value);
      }
      invalid();
      return previous;
    }

    List<Uri> targets() {
      if (!attrs.containsKey('internetUrls')) return defaults.urls;
      try {
        final raw = attrs['internetUrls'];
        final values = raw is String ? jsonDecode(raw) : raw;
        if (values is! List<dynamic> || values.length > 8) {
          throw const FormatException();
        }
        final result = <Uri>{};
        for (final v in values) {
          if (v is! String || v.length > 512 || RegExp(r'\s').hasMatch(v)) {
            throw const FormatException();
          }
          final uri = Uri.parse(v);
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
      seconds('heartbeatIntervalSec', defaults.heartbeat, heartbeat),
      seconds('apiCheckIntervalSec', defaults.api, api),
      seconds('internetCheckIntervalSec', defaults.internet, internet),
      targets(),
    );
  }
}

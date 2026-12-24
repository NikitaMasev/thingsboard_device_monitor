import 'dart:io';

typedef Fields = Map<String, Object>;

/// Plain HTTP requires an explicit opt-in for a local lab.
class MonitorConfig {
  MonitorConfig({
    required this.server,
    required this.provisionKey,
    required this.provisionSecret,
    required this.prefix,
    this.apiProbe,
    this.internetProbe,
    this.interval = const Duration(minutes: 1),
    this.apiCheckInterval = const Duration(minutes: 1),
    this.internetCheckInterval = const Duration(minutes: 1),
    this.maxTelemetryBytes = 64 * 1024,
    final bool allowLocalHttp = false,
  }) {
    final ip = InternetAddress.tryParse(server.host);
    final local =
        server.host == 'localhost' ||
        ip?.isLoopback == true ||
        (ip?.type == InternetAddressType.IPv4 &&
            (ip!.rawAddress[0] == 10 ||
                ip.rawAddress[0] == 192 && ip.rawAddress[1] == 168 ||
                ip.rawAddress[0] == 172 &&
                    ip.rawAddress[1] >= 16 &&
                    ip.rawAddress[1] <= 31));
    if (server.host.isEmpty ||
        server.userInfo.isNotEmpty ||
        server.hasQuery ||
        server.hasFragment ||
        (server.path.isNotEmpty && server.path != '/') ||
        !(server.scheme == 'https' ||
            (server.scheme == 'http' && allowLocalHttp && local)) ||
        provisionKey.isEmpty ||
        provisionSecret.isEmpty ||
        maxTelemetryBytes <= 0 ||
        !RegExp(r'^[A-Za-z0-9_-]{1,32}$').hasMatch(prefix) ||
        [interval, apiCheckInterval, internetCheckInterval].any(
          (final value) => !validInterval(value),
        )) {
      throw const FormatException('Invalid monitor configuration');
    }
    for (final uri in [apiProbe, internetProbe].whereType<Uri>()) {
      if (uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment) {
        throw const FormatException('Expected HTTPS probe without credentials');
      }
    }
  }

  static const maxInterval = Duration(days: 1);
  static bool validInterval(final Duration value) =>
      value >= const Duration(seconds: 5) && value <= maxInterval;

  /// Maximum UTF-8 bytes per telemetry request, including project fields.
  final int maxTelemetryBytes;
  final Uri server;
  final String provisionKey;
  final String provisionSecret;
  final String prefix;
  final Duration interval;
  final Duration apiCheckInterval;
  final Duration internetCheckInterval;

  /// An unauthenticated HEAD checks reachability. Every HTTP response counts.
  final Uri? apiProbe;

  /// A public HTTPS endpoint. Expect 2xx, or exactly 204 for /generate_204.
  final Uri? internetProbe;
}

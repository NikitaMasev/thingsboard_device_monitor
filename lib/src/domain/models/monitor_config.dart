import 'dart:io';

/// JSON-compatible device attributes or flat time-series values.
typedef Fields = Map<String, Object>;

/// Local defaults and provisioning credentials for one installation.
///
/// Remote shared attributes override intervals and external targets.
class MonitorConfig {
  /// Validates the server origin, credentials, prefix, probes and intervals.
  ///
  /// Throws [FormatException] for invalid input. Use HTTPS in production.
  /// Set [allowLocalHttp] only in a lab with localhost or private IPv4.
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

  /// Longest accepted heartbeat or check interval.
  static const maxInterval = Duration(days: 1);

  /// Whether [value] is between five seconds and one day, inclusive.
  static bool validInterval(final Duration value) =>
      value >= const Duration(seconds: 5) && value <= maxInterval;

  /// Maximum UTF-8 bytes per telemetry request, including project fields.
  final int maxTelemetryBytes;

  /// ThingsBoard origin with optional port, without a path or credentials.
  final Uri server;

  /// Device profile provisioning key. Changing it selects another identity.
  final String provisionKey;

  /// Shared profile secret. A distributed client cannot keep this confidential.
  final String provisionSecret;

  /// Stable name prefix of 1–32 ASCII letters, digits, underscores or hyphens.
  final String prefix;

  /// Local heartbeat period. Defaults to one minute.
  final Duration interval;

  /// Local backend probe period. Defaults to one minute.
  final Duration apiCheckInterval;

  /// Local external probe period. Defaults to one minute.
  final Duration internetCheckInterval;

  /// An unauthenticated HEAD checks reachability. Every HTTP response counts.
  final Uri? apiProbe;

  /// A public HTTPS endpoint. Expect 2xx, or exactly 204 for /generate_204.
  final Uri? internetProbe;
}

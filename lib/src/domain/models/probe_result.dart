import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';

enum ProbeTarget { api, internet }

enum ProbeStatus {
  ok('OK'),
  disabled('DISABLED'),
  dnsError('DNS_ERROR'),
  tlsError('TLS_ERROR'),
  timeout('TIMEOUT'),
  addressBlocked('ADDRESS_BLOCKED'),
  networkError('NETWORK_ERROR'),
  httpError('HTTP_ERROR'),
  redirect('REDIRECT'),
  unexpectedResponse('UNEXPECTED_RESPONSE');

  const ProbeStatus(this.code);

  final String code;
}

final class ProbeResult {
  const ProbeResult(this.status, {this.httpStatus, this.latencyMs});

  /// Any HTTP response confirms API reachability. External checks also
  /// validate the response to detect redirects and captive portals.
  factory ProbeResult.http({
    required final ProbeTarget target,
    required final int statusCode,
    required final int latencyMs,
    final int? expectedCode,
  }) => ProbeResult(
    switch (statusCode) {
      _ when target == ProbeTarget.api => ProbeStatus.ok,
      >= 300 && < 400 => ProbeStatus.redirect,
      < 200 || >= 400 => ProbeStatus.httpError,
      _ when expectedCode != null && statusCode != expectedCode =>
        ProbeStatus.unexpectedResponse,
      _ => ProbeStatus.ok,
    },
    httpStatus: statusCode,
    latencyMs: latencyMs,
  );

  final ProbeStatus status;
  final int? httpStatus;
  final int? latencyMs;

  Fields toFields(final String prefix) => {
    '${prefix}Status': status.code,
    '${prefix}HttpStatus': httpStatus ?? -1,
    '${prefix}LatencyMs': latencyMs ?? -1,
    '${prefix}CheckedAt': DateTime.now().millisecondsSinceEpoch,
  };

  Fields forTarget(final Uri url) => {
    'url': url.toString(),
    'status': status.code,
    'httpStatus': httpStatus ?? -1,
    'latencyMs': latencyMs ?? -1,
  };
}

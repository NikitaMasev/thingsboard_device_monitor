/// Public diagnostics never carry credentials, request bodies or URLs.
enum MonitorEvent {
  registered,
  sent,
  rejected,
  unavailable,
  metricsUnavailable,
  deviceInfoTimeout,
  deviceInfoUnavailable,
  packageInfoUnavailable,
  attributesUpdated,
  settingsUnavailable,
  invalidSettings,
  storageUnavailable,
  invalidIdentity,
  rateLimited,
  payloadTooLarge,
  metricsTooLarge,
}

enum MonitorOperation {
  storage,
  provisioning,
  attributes,
  settings,
  telemetry,
  sampling,
}

/// A sanitized failure. The original HTTP exception may contain a device token.
final class MonitorException implements Exception {
  const MonitorException({
    required this.event,
    required this.operation,
    this.statusCode,
    this.retryAfter,
  });

  final MonitorEvent event;
  final MonitorOperation operation;
  final int? statusCode;
  final Duration? retryAfter;
}

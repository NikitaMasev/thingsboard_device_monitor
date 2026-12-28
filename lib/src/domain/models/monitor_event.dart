/// Public diagnostics never carry credentials, request bodies or URLs.
enum MonitorEvent {
  /// ThingsBoard accepted the new device identity.
  registered,

  /// ThingsBoard accepted the heartbeat, possibly without custom fields.
  sent,

  /// Provisioning or access was rejected. No new identity is generated.
  rejected,

  /// A request or a monitoring cycle could not be completed.
  unavailable,

  /// Custom fields were unavailable or could not be serialized.
  metricsUnavailable,

  /// Reading Android device information timed out.
  deviceInfoTimeout,

  /// Android device information could not be read.
  deviceInfoUnavailable,

  /// Application version details could not be read.
  packageInfoUnavailable,

  /// Previously missing device attributes were delivered.
  attributesUpdated,

  /// Remote settings could not be read. The previous plan is retained.
  settingsUnavailable,

  /// At least one shared attribute failed validation.
  invalidSettings,

  /// Secure storage failed or timed out.
  storageUnavailable,

  /// The stored identity is malformed and was preserved.
  invalidIdentity,

  /// ThingsBoard or a proxy returned HTTP 429.
  rateLimited,

  /// The base telemetry exceeds a local or server size limit.
  payloadTooLarge,

  /// The heartbeat was sent without oversized custom fields.
  metricsTooLarge,
}

/// Stage associated with a [MonitorException].
enum MonitorOperation {
  /// Read or persist a device identity.
  storage,

  /// Request a new device identity on the server.
  provisioning,

  /// Publish client attributes.
  attributes,

  /// Read shared monitoring settings.
  settings,

  /// Collect or send a heartbeat.
  telemetry,

  /// Collect local measurements.
  sampling,
}

/// A sanitized failure. The original HTTP exception may contain a device token.
final class MonitorException implements Exception {
  /// Describes a failure without including request data.
  const MonitorException({
    required this.event,
    required this.operation,
    this.statusCode,
    this.retryAfter,
  });

  /// Failure classification.
  final MonitorEvent event;

  /// Operation that failed.
  final MonitorOperation operation;

  /// HTTP response code, when a response was received.
  final int? statusCode;

  /// Server-requested minimum retry delay, if supplied.
  final Duration? retryAfter;
}

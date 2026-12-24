import 'dart:async';
import 'dart:convert';

import 'package:thingsboard_device_monitor/src/domain/contracts/credential_store.dart';
import 'package:thingsboard_device_monitor/src/domain/models/device_identity.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_config.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_event.dart';

/// Serialize writes. A timeout does not cancel the underlying Android IO.
final class DeviceCredentials {
  DeviceCredentials({
    required final MonitorConfig config,
    required this._store,
  }) : _prefix = config.prefix,
       _key = _storageKey(config);

  static const _timeout = Duration(seconds: 5);
  final CredentialStore _store;
  final String _prefix;
  final String _key;
  Future<void>? _pendingWrite;

  static String _storageKey(final MonitorConfig config) {
    final parts = [config.server.origin, config.prefix, config.provisionKey];
    return 'tb.v1.${base64Url.encode(utf8.encode(parts.join('|')))}';
  }

  Future<T> _bounded<T>(final Future<T> Function() task) async {
    try {
      return await task().timeout(_timeout);
    } on Object {
      throw const MonitorException(
        operation: MonitorOperation.storage,
        event: MonitorEvent.storageUnavailable,
      );
    }
  }

  Future<void> save(final DeviceIdentity identity) => _bounded(() {
    final pending = _store.write(_key, identity.encode()).whenComplete(() {
      _pendingWrite = null;
    });
    _pendingWrite = pending;
    return pending;
  });

  Future<({DeviceIdentity identity, bool created})> loadOrCreate() async {
    final writing = _pendingWrite;
    if (writing != null) {
      await _bounded(() => writing);
    }
    final raw = await _bounded(() => _store.read(_key));
    if (raw != null) {
      try {
        return (identity: DeviceIdentity.decode(raw), created: false);
      } on FormatException {
        throw const MonitorException(
          operation: MonitorOperation.storage,
          event: MonitorEvent.invalidIdentity,
        );
      }
    }

    final identity = DeviceIdentity.create(_prefix);
    // Persist before the one-shot registration, even if its response is lost.
    await save(identity);
    return (identity: identity, created: true);
  }
}

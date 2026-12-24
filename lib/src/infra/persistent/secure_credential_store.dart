import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/credential_store.dart';

final class SecureCredentialStore implements CredentialStore {
  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(
      storageNamespace: 'device_monitor_v1',
      resetOnError: false,
    ),
  );

  @override
  Future<String?> read(final String key) => _store.read(key: key);

  @override
  Future<void> write(final String key, final String value) =>
      _store.write(key: key, value: value);
}

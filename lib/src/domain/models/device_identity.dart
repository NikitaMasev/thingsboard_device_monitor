import 'dart:convert';
import 'dart:math';

final class DeviceIdentity {
  const DeviceIdentity._({
    required this.name,
    required this.token,
    required this.ready,
  });

  factory DeviceIdentity.create(final String prefix) {
    final random = Random.secure();
    String hex(final int count) => List.generate(
      count,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return DeviceIdentity._(
      name: '$prefix-${hex(10)}',
      token: hex(24),
      ready: false,
    );
  }

  factory DeviceIdentity.decode(final String raw) {
    final Object? json = jsonDecode(raw);
    if (json case {
      'name': final String name,
      'token': final String token,
      'ready': final bool ready,
    } when name.isNotEmpty && token.isNotEmpty) {
      return DeviceIdentity._(name: name, token: token, ready: ready);
    }
    throw const FormatException('Invalid device identity');
  }

  final String name;
  final String token;
  final bool ready;

  DeviceIdentity confirm() => DeviceIdentity._(
    name: name,
    token: token,
    ready: true,
  );

  String encode() => jsonEncode({'name': name, 'token': token, 'ready': ready});
}

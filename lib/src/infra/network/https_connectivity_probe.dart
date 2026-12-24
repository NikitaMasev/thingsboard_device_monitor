import 'dart:async';
import 'dart:io';

import 'package:thingsboard_device_monitor/src/domain/contracts/connectivity_probe.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';

final class HttpsConnectivityProbe implements ConnectivityProbe {
  const HttpsConnectivityProbe();

  static const _connectTimeout = Duration(seconds: 4);
  static const _requestTimeout = Duration(seconds: 6);

  @override
  Future<ProbeResult> check(final Uri uri, final ProbeTarget target) async {
    final watch = Stopwatch()..start();
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    final external = target == ProbeTarget.internet;
    if (external) {
      client
        ..findProxy = ((_) => 'DIRECT')
        ..connectionFactory = (final url, _, _) => _publicConnection(url);
    }
    try {
      final code = await _head(client, uri).timeout(_requestTimeout);
      return ProbeResult.http(
        target: target,
        statusCode: code,
        latencyMs: watch.elapsedMilliseconds,
        expectedCode: external && uri.path == '/generate_204' ? 204 : null,
      );
    } on _BlockedAddress {
      return const ProbeResult(ProbeStatus.addressBlocked);
    } on _LookupFailed {
      return const ProbeResult(ProbeStatus.dnsError);
    } on TimeoutException {
      return const ProbeResult(ProbeStatus.timeout);
    } on TlsException {
      return const ProbeResult(ProbeStatus.tlsError);
    } on SocketException catch (error) {
      final message = error.message.toLowerCase();
      if (message.contains('host lookup')) {
        return const ProbeResult(ProbeStatus.dnsError);
      }
      if (message.contains('timed out')) {
        return const ProbeResult(ProbeStatus.timeout);
      }
      return const ProbeResult(ProbeStatus.networkError);
    } on IOException {
      return const ProbeResult(ProbeStatus.networkError);
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _head(final HttpClient client, final Uri uri) async {
    final request = await client.headUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    return response.statusCode;
  }

  // Resolve once, preserve the hostname for TLS and pin the validated IP.
  Future<ConnectionTask<Socket>> _publicConnection(final Uri uri) async {
    final List<InternetAddress> addresses;
    try {
      addresses = await InternetAddress.lookup(
        uri.host,
      ).timeout(_connectTimeout);
    } on SocketException {
      throw const _LookupFailed();
    }
    if (addresses.isEmpty) {
      throw const _LookupFailed();
    }
    final targets = addresses.where(publicAddress);
    if (targets.isEmpty) {
      throw const _BlockedAddress();
    }
    final address = targets.firstWhere(
      (final item) => item.type == InternetAddressType.IPv4,
      orElse: () => targets.first,
    );
    return SecureSocket.startConnect(address, uri.port);
  }
}

final class _BlockedAddress implements Exception {
  const _BlockedAddress();
}

final class _LookupFailed implements Exception {
  const _LookupFailed();
}

bool publicAddress(final InternetAddress address) {
  final b = address.rawAddress;
  if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
    return false;
  }
  if (b.length == 16) {
    return (b[0] & 0xe0) == 0x20 &&
        !(b[0] == 0x20 && b[1] == 1 && b[2] == 13 && b[3] == 184);
  }
  return !(b[0] == 0 ||
      b[0] == 10 ||
      b[0] == 127 ||
      b[0] >= 224 ||
      b[0] == 100 && b[1] >= 64 && b[1] <= 127 ||
      b[0] == 169 && b[1] == 254 ||
      b[0] == 172 && b[1] >= 16 && b[1] <= 31 ||
      b[0] == 192 && (b[1] == 168 || b[1] == 0) ||
      b[0] == 198 && (b[1] == 18 || b[1] == 19 || b[1] == 51 && b[2] == 100) ||
      b[0] == 203 && b[1] == 0 && b[2] == 113);
}

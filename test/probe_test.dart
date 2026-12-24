import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';
import 'package:thingsboard_device_monitor/src/infra/network/https_connectivity_probe.dart';

void main() {
  test('HTTP response and expected service result are distinct', () {
    for (final (code, status) in [
      (200, ProbeStatus.ok),
      (301, ProbeStatus.redirect),
      (403, ProbeStatus.httpError),
      (500, ProbeStatus.httpError),
    ]) {
      final result = ProbeResult.http(statusCode: code, latencyMs: 42);
      final fields = result.toFields('api');
      expect(result.status, status);
      expect(fields['apiHttpStatus'], code);
      expect(fields['apiLatencyMs'], 42);
      expect(fields['apiCheckedAt'], isA<int>());
    }
  });

  test('a landing page is not a successful 204 probe', () {
    final result = ProbeResult.http(
      statusCode: 200,
      latencyMs: 9,
      expectedCode: 204,
    );
    expect(result.status, ProbeStatus.unexpectedResponse);
  });

  test('Fake IP and reserved addresses stay outside probe targets', () {
    for (final value in [
      '198.18.0.209',
      '198.19.255.255',
      '203.0.113.1',
      '198.51.100.1',
      '2001:db8::1',
    ]) {
      expect(publicAddress(InternetAddress(value)), isFalse);
    }
    expect(publicAddress(InternetAddress('1.1.1.1')), isTrue);
    expect(publicAddress(InternetAddress('2606:4700:4700::1111')), isTrue);
  });
}

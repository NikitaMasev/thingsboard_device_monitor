import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';
import 'package:thingsboard_device_monitor/src/infra/network/https_connectivity_probe.dart';

void main() {
  test(
    'any API response confirms reachability and keeps the code and latency',
    () {
      for (final code in [200, 204, 301, 401, 403, 404, 405, 429, 500, 503]) {
        final result = ProbeResult.http(
          target: ProbeTarget.api,
          statusCode: code,
          latencyMs: 42,
        );
        final fields = result.toFields('api');
        expect(fields['apiStatus'], 'OK', reason: 'HTTP $code');
        expect(fields['apiHttpStatus'], code);
        expect(fields['apiLatencyMs'], 42);
        expect(fields['apiCheckedAt'], isA<int>());
      }
    },
  );

  test('API transport failures remain visible without an HTTP response', () {
    for (final status in [
      ProbeStatus.dnsError,
      ProbeStatus.timeout,
      ProbeStatus.tlsError,
      ProbeStatus.networkError,
    ]) {
      final fields = ProbeResult(status).toFields('api');
      expect(fields['apiStatus'], status.code);
      expect(fields['apiHttpStatus'], -1);
      expect(fields['apiLatencyMs'], -1);
    }
  });

  test('external checks distinguish HTTP errors and redirects', () {
    for (final (code, status) in [
      (200, ProbeStatus.ok),
      (301, ProbeStatus.redirect),
      (403, ProbeStatus.httpError),
      (500, ProbeStatus.httpError),
    ]) {
      final result = ProbeResult.http(
        target: ProbeTarget.internet,
        statusCode: code,
        latencyMs: 42,
      );
      final fields = result.toFields('internet');
      expect(fields['internetStatus'], status.code);
      expect(fields['internetHttpStatus'], code);
      expect(fields['internetLatencyMs'], 42);
      expect(fields['internetCheckedAt'], isA<int>());
    }
  });

  test('a landing page is not a successful 204 probe', () {
    final result = ProbeResult.http(
      target: ProbeTarget.internet,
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

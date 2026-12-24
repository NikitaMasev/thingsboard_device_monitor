import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

import 'support/session_fixture.dart';

void main() {
  test('reads the existing v1 identity without re-provisioning', () async {
    final store = MemoryStore();
    const legacy = 'https://tb.example|test|key';
    final key = 'tb.v1.${base64Url.encode(utf8.encode(legacy))}';
    store.values[key] = jsonEncode({
      'token': 'a' * 48,
      'name': 'test-legacy',
      'ready': true,
    });
    final actions = <String>[];
    final session = testSession(
      config(),
      store,
      post: (final uri, final payload) async {
        actions.add(uri.pathSegments.last);
        expect(uri.pathSegments[2], 'a' * 48);
        return ok;
      },
    );
    expect(await session.connect({}), isFalse);
    await session.send({'heartbeat': 1});
    expect(actions, ['attributes', 'telemetry']);
  });

  test('a corrupt identity never causes silent registration', () async {
    final store = MemoryStore();
    final key =
        'tb.v1.${base64Url.encode(utf8.encode('https://tb.example|test|key'))}';
    store.values[key] = '{bad';
    var calls = 0;
    final session = testSession(
      config(),
      store,
      post: (final uri, final payload) async {
        calls++;
        return ok;
      },
    );
    await expectLater(session.connect({}), throwsA(isA<Exception>()));
    expect(calls, 0);
    expect(store.values[key], '{bad');
  });

  testWidgets('a late sample after dispose cannot send telemetry', (
    final tester,
  ) async {
    final sample = Completer<Fields>();
    final packets = <Fields>[];
    final monitor =
        testMonitor(
            testSession(
              config(),
              MemoryStore(),
              post: (final uri, final body) async {
                if (uri.path.endsWith('/provision')) {
                  return provisioned(body);
                }
                if (uri.path.endsWith('/telemetry')) {
                  packets.add(body);
                }
                return ok;
              },
            ),
            () async => {'model': 'demo'},
            (_) => sample.future,
          )
          ..start()
          ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    monitor.dispose();
    sample.complete({'batteryPercent': 41});
    await tester.pump(const Duration(minutes: 2));
    expect(packets, isEmpty);
  });
}

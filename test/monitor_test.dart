import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

import 'support/session_fixture.dart';

void main() {
  test('refuses HTTP by default and credentials in the server URL', () {
    expect(() => config('http://10.0.0.1'), throwsFormatException);
    expect(() => config('https://user:test@tb.example'), throwsFormatException);
    expect(() => config('https://tb.example?foo=1'), throwsFormatException);
  });

  test('provisions once, then reuses stored token across launches', () async {
    final store = MemoryStore();
    final paths = <String>[];
    String? token;
    Future<({int status, String body})> post(Uri u, Fields f) async {
      paths.add(u.pathSegments.last);
      if (u.path == '/api/v1/provision') {
        expect(f['provisionDeviceKey'], 'key');
        expect(f['provisionDeviceSecret'], 'secret');
        expect(f['deviceName'], startsWith('test-'));
        token = f['token']! as String;
        expect(token, hasLength(48));
        return provisioned(f);
      }
      expect(u.pathSegments[2], token);
      expect(f.containsKey('provisionDeviceSecret'), isFalse);
      return ok;
    }

    for (final launch in [1, 2]) {
      final session = testSession(config(), store, post: post);
      expect(await session.connect({'model': 'demo'}), launch == 1);
      await session.send({'heartbeat': launch});
    }
    expect(paths, [
      'provision',
      'attributes',
      'telemetry',
      'attributes',
      'telemetry',
    ]);
  });

  test(
    'reuses credentials when a registration response is lost',
    () async {
      final store = MemoryStore();
      var count = 0;
      String? accepted;
      Future<({int status, String body})> post(Uri u, Fields f) async {
        if (u.path.endsWith('/provision')) {
          count++;
          accepted = f['token']! as String;
          throw TimeoutException('lost response');
        }
        expect(u.pathSegments[2], accepted);
        return ok;
      }

      await expectLater(
        testSession(config(), store, post: post).connect({}),
        throwsA(isFailure(MonitorEvent.unavailable)),
      );
      await testSession(
        config(),
        store,
        post: post,
      ).connect({'model': 'test'});
      expect(count, 1);
    },
  );

  test(
    'refusal retries same identity, revoked token does not create duplicates',
    () async {
      final store = MemoryStore();
      final names = <Object>[];
      var authorized = false;
      Future<({int status, String body})> post(Uri u, Fields f) async {
        if (u.path.endsWith('/provision')) {
          names.add(f['deviceName']!);
          if (names.length == 1) {
            return (status: 200, body: '{"status":"FAILURE"}');
          }
          authorized = true;
          return provisioned(f);
        }
        return authorized ? ok : (status: 401, body: '');
      }

      Future<bool> launch() => testSession(
        config(),
        store,
        post: post,
      ).connect({'model': 'test'});
      await expectLater(launch(), throwsA(isFailure(MonitorEvent.rejected)));
      expect(await launch(), isTrue);
      authorized = false;
      await expectLater(launch(), throwsA(isFailure(MonitorEvent.rejected)));
      expect(names, hasLength(2));
      expect(names.toSet(), hasLength(1));
    },
  );

  testWidgets(
    'serializes ticks, protects heartbeat and stops on dispose',
    (tester) async {
      final samples = <Fields>[];
      final pending = Completer<Fields>();
      Future<({int status, String body})> post(Uri u, Fields f) async {
        if (u.path.endsWith('/provision')) {
          return provisioned(f);
        }
        if (u.path.endsWith('/telemetry')) {
          samples.add(f);
        }
        return ok;
      }

      var runs = 0;
      final monitor =
          testMonitor(
              testSession(config(), MemoryStore(), post: post),
              () async => {'model': 'generic'},
              (_) {
                runs++;
                return pending.future;
              },
              metrics: () => {'queueSize': 4, 'heartbeat': -1},
            )
            ..start()
            ..didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(seconds: 60));
      expect(runs, 1);
      pending.complete({'networkType': 'Wi-Fi'});
      await tester.pump();
      expect(samples.single, containsPair('queueSize', 4));
      expect(samples.single, containsPair('heartbeat', 1));
      expect(samples.single, containsPair('networkType', 'Wi-Fi'));
      monitor.didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump(const Duration(minutes: 2));
      expect(samples, hasLength(1));
      monitor.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(samples, hasLength(2));
      monitor.dispose();
      await tester.pump(const Duration(minutes: 2));
      expect(samples, hasLength(2));
    },
  );

  testWidgets(
    'fills missing Android attributes after a slow start',
    (tester) async {
      final requests = <Fields>[];
      final heartbeats = <Object?>[];
      final events = <MonitorEvent>[];
      final tokens = <String>{};
      var registrations = 0;
      var reads = 0;
      final monitor =
          testMonitor(
              testSession(
                config(),
                MemoryStore(),
                post: (uri, body) async {
                  if (uri.path.endsWith('/provision')) {
                    registrations++;
                    return provisioned(body);
                  }
                  tokens.add(uri.pathSegments[2]);
                  if (uri.path.endsWith('/attributes')) {
                    requests.add(body);
                    if (requests.length == 2) {
                      throw TimeoutException('upload');
                    }
                  } else {
                    heartbeats.add(body['heartbeat']);
                  }
                  return ok;
                },
              ),
              () async => {
                'simulated': false,
                'appVersion': '1.0.0',
                'appBuild': '1',
                if (++reads >= 3) ...{
                  'model': 'Example Tablet',
                  'androidVersion': '11',
                  'androidSdk': 30,
                },
              },
              (_) async => {'networkType': 'Wi-Fi'},
              onEvent: events.add,
            )
            ..start()
            ..didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      expect(requests, [
        {'simulated': false, 'appVersion': '1.0.0', 'appBuild': '1'},
      ]);
      expect(heartbeats, [1]);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(minutes: 1));
      }
      monitor.dispose();
      expect(heartbeats, [1, 2, 3, 4]);
      expect(registrations, 1);
      expect(tokens, hasLength(1));
      expect(reads, 4);
      expect(requests, hasLength(3));
      expect(requests[1], {
        'model': 'Example Tablet',
        'androidVersion': '11',
        'androidSdk': 30,
      });
      expect(requests.last, requests[1]);
      expect(
        events.where((e) => e == MonitorEvent.attributesUpdated),
        hasLength(1),
      );
    },
  );

  testWidgets('a complete initial snapshot requires no more reads or updates', (
    tester,
  ) async {
    var reads = 0;
    var uploads = 0;
    final monitor =
        testMonitor(
            testSession(
              config(),
              MemoryStore(),
              post: (uri, body) async {
                if (uri.path.endsWith('/provision')) {
                  return provisioned(body);
                }
                if (uri.path.endsWith('/attributes')) {
                  uploads++;
                }
                return ok;
              },
            ),
            () async {
              reads++;
              return {
                'model': 'Tab',
                'androidVersion': '11',
                'androidSdk': 30,
                'appVersion': '1',
                'appBuild': '2',
                'simulated': false,
              };
            },
            (_) async => {},
          )
          ..start()
          ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(minutes: 1));
    monitor.dispose();
    expect(reads, 1);
    expect(uploads, 1);
  });

  testWidgets('network or custom metric errors never escape into host app', (
    tester,
  ) async {
    final events = <MonitorEvent>[];
    var count = 0;
    final monitor =
        testMonitor(
            testSession(
              config(),
              MemoryStore(),
              post: (uri, f) async {
                if (uri.path.endsWith('/provision')) {
                  return provisioned(f);
                }
                if (uri.path.endsWith('/telemetry') && count++ == 0) {
                  throw Exception('private');
                }
                return ok;
              },
            ),
            () async => {'model': 'demo'},
            (_) async => {'networkType': 'Mobile'},
            metrics: () => throw Exception('no metric'),
            onEvent: events.add,
          )
          ..start()
          ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 61));
    monitor.dispose();
    expect(
      events,
      containsAllInOrder([
        MonitorEvent.registered,
        MonitorEvent.metricsUnavailable,
        MonitorEvent.unavailable,
        MonitorEvent.sent,
      ]),
    );
  });
}

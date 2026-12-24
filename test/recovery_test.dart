import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/src/domain/contracts/monitoring_session.dart';
import 'package:thingsboard_device_monitor/src/infra/network/thingsboard_network_client.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

import 'support/session_fixture.dart';

final class _SlowStore extends MemoryStore {
  Completer<String?>? pendingRead;
  Completer<void>? pendingWrite;
  int reads = 0;
  int writes = 0;

  @override
  Future<String?> read(final String key) {
    reads++;
    return pendingRead?.future ?? super.read(key);
  }

  @override
  Future<void> write(final String key, final String value) async {
    writes++;
    await pendingWrite?.future;
    await super.write(key, value);
  }
}

final class _Run {
  final packets = <Fields>[];
  final events = <MonitorEvent>[];
  final failures = <MonitorException>[];
  final store = _SlowStore();
  int registrations = 0;
  int samples = 0;
  int status = 200;
  Fields extra = {};
  Duration? retryAfter;
  Completer<Fields>? delayedSample;
  Completer<void>? delayedUpload;

  late final session = testSession(
    config(),
    store,
    retryAfter: retryAfter,
    post: (final uri, final payload) async {
      if (uri.path.endsWith('/provision')) {
        registrations++;
        return provisioned(payload);
      }
      if (uri.path.endsWith('/telemetry')) {
        packets.add(payload);
        await delayedUpload?.future;
        return (status: status, body: '');
      }
      return ok;
    },
  );

  late final monitor = testMonitor(
    session,
    () async => {'model': 'demo'},
    (_) {
      samples++;
      return delayedSample?.future ??
          Future<Fields>.value({'networkType': 'Wi-Fi'});
    },
    metrics: () => extra,
    onEvent: events.add,
    onFailure: failures.add,
  );

  Future<void> start(final WidgetTester tester) async {
    addTearDown(monitor.dispose);
    monitor
      ..start()
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
  }

  Future<void> hideAndShow(final WidgetTester tester) async {
    monitor.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    monitor.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
  }
}

void main() {
  testWidgets('a stale sample cannot swallow the resume ping', (
    final tester,
  ) async {
    final pending = Completer<Fields>();
    final run = _Run()..delayedSample = pending;
    await run.start(tester);
    await run.hideAndShow(tester);
    await run.hideAndShow(tester);
    expect(run.samples, 1);
    run.delayedSample = null;
    pending.complete({'networkType': 'stale'});
    await tester.pump();
    expect(run.packets.single['networkType'], 'Wi-Fi');
    expect(run.samples, 2);
    expect(run.registrations, 1);
    run.monitor.dispose();
  });

  testWidgets('an in-flight upload finishes before the next resume ping', (
    final tester,
  ) async {
    final pending = Completer<void>();
    final run = _Run()..delayedUpload = pending;
    await run.start(tester);
    await run.hideAndShow(tester);
    expect(run.packets, hasLength(1));
    pending.complete();
    await tester.pump();
    expect(run.packets.map((final packet) => packet['heartbeat']), [1, 2]);
    expect(run.events.where((final e) => e == MonitorEvent.sent), hasLength(1));
    run.monitor.dispose();
  });

  testWidgets('dispose drops a queued resume', (final tester) async {
    final pending = Completer<Fields>();
    final run = _Run()..delayedSample = pending;
    await run.start(tester);
    await run.hideAndShow(tester);
    run.monitor.dispose();
    pending.complete({});
    await tester.pump();
    expect(run.packets, isEmpty);
  });

  testWidgets('expired storage read is ignored and recovery is bounded', (
    final tester,
  ) async {
    final pending = Completer<String?>();
    final run = _Run()..store.pendingRead = pending;
    await run.start(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(run.failures.single.event, MonitorEvent.storageUnavailable);
    expect(run.registrations, 0);
    run.store.pendingRead = null;
    await tester.pump(const Duration(minutes: 1));
    pending.complete(null);
    await tester.pump();
    expect(run.registrations, 1);
    expect(run.store.reads, 2);
    expect(run.packets, hasLength(1));
    run.monitor.dispose();
  });

  testWidgets('late writes never race a second identity', (final tester) async {
    final pending = Completer<void>();
    final run = _Run()..store.pendingWrite = pending;
    await run.start(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(run.failures.single.event, MonitorEvent.storageUnavailable);
    await tester.pump(const Duration(minutes: 1));
    expect(run.store.writes, 1);
    expect(run.registrations, 0);
    pending.complete();
    await tester.pump();
    expect(run.store.reads, 2);
    expect(run.store.values, hasLength(1));
    expect(run.packets, hasLength(1));
    run.monitor.dispose();
  });

  for (final status in [401, 403]) {
    testWidgets('HTTP $status slows retries without creating duplicates', (
      final tester,
    ) async {
      final run = _Run()..status = status;
      await run.start(tester);
      for (var minute = 0; minute < 4; minute++) {
        await tester.pump(const Duration(minutes: 1));
      }
      expect(run.failures.single.statusCode, status);
      expect(run.failures.single.event, MonitorEvent.rejected);
      expect(run.packets, hasLength(1));
      run.status = 200;
      await tester.pump(const Duration(minutes: 2));
      expect(run.events, contains(MonitorEvent.sent));
      expect(run.registrations, 1);
      run.monitor.dispose();
    });
  }

  testWidgets('429 respects Retry-After even after resume', (
    final tester,
  ) async {
    final run = _Run()
      ..status = 429
      ..retryAfter = const Duration(seconds: 90);
    await run.start(tester);
    await run.hideAndShow(tester);
    await tester.pump(const Duration(seconds: 60));
    expect(run.packets, hasLength(1));
    expect(run.failures.single.event, MonitorEvent.rateLimited);
    run.status = 200;
    await tester.pump(const Duration(seconds: 60));
    expect(run.packets, hasLength(2));
    run.monitor.dispose();
  });

  testWidgets('registration respects Retry-After across pauses', (
    final tester,
  ) async {
    var attempts = 0;
    final monitor =
        testMonitor(
            testSession(
              config(),
              MemoryStore(),
              retryAfter: const Duration(seconds: 90),
              post: (final uri, final payload) async {
                if (uri.path.endsWith('/provision')) {
                  attempts++;
                  return (status: 429, body: '');
                }
                return (status: 401, body: '');
              },
            ),
            () async => {},
            (_) async => {},
          )
          ..start()
          ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    monitor
      ..didChangeAppLifecycleState(AppLifecycleState.paused)
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 89));
    expect(attempts, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(attempts, 2);
    monitor.dispose();
  });

  test('429 during provisioning is not a rejected identity', () async {
    final session = testSession(
      config(),
      MemoryStore(),
      post: (_, _) async => (status: 429, body: ''),
    );
    await expectLater(
      session.connect({}),
      throwsA(isFailure(MonitorEvent.rateLimited)),
    );
  });

  test('Retry-After accepts seconds and rejects malformed headers', () {
    expect(
      HttpThingsBoardClient.parseRetryAfter('85'),
      const Duration(seconds: 85),
    );
    expect(HttpThingsBoardClient.parseRetryAfter('broken'), isNull);
  });

  testWidgets('oversized UTF-8 metrics do not suppress a heartbeat', (
    final tester,
  ) async {
    final run = _Run()..extra = {'data': 'я' * 33000};
    await run.start(tester);
    expect(run.packets.single, isNot(contains('data')));
    expect(run.packets.single['heartbeat'], 1);
    expect(run.events, contains(MonitorEvent.metricsTooLarge));
    run.monitor.dispose();
  });

  testWidgets('invalid project metrics do not suppress base data', (
    final tester,
  ) async {
    final run = _Run()..extra = {'bad': Object()};
    await run.start(tester);
    expect(run.packets.single['heartbeat'], 1);
    expect(run.events, contains(MonitorEvent.metricsUnavailable));
    run.monitor.dispose();
  });

  test('413 retries only the base data and preserves sequence', () async {
    final sent = <Fields>[];
    final session = testSession(
      config(),
      MemoryStore(),
      post: (final uri, final body) async {
        if (uri.path.endsWith('/provision')) {
          return provisioned(body);
        }
        if (uri.path.endsWith('/telemetry')) {
          sent.add(body);
          if (body.containsKey('data')) {
            return (status: 413, body: '');
          }
        }
        return ok;
      },
    );
    await session.connect({});
    final result = await session.send({'heartbeat': 77}, extra: {'data': 1});
    expect(result, TelemetryResult.sentWithoutExtras);
    expect(sent, [
      {'data': 1, 'heartbeat': 77},
      {'heartbeat': 77},
    ]);
  });

  test('rejected baseline does not loop or drop error details', () async {
    final run = _Run()..status = 413;
    await run.session.connect({});
    await expectLater(
      run.session.send({'heartbeat': 1}),
      throwsA(isFailure(MonitorEvent.payloadTooLarge)),
    );
    expect(run.packets, hasLength(1));
  });
}

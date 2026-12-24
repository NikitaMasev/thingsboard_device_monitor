import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:thingsboard_device_monitor/src/domain/models/monitor_settings.dart';
import 'package:thingsboard_device_monitor/src/domain/models/probe_result.dart';
import 'package:thingsboard_device_monitor/src/infra/network/https_connectivity_probe.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

import 'support/session_fixture.dart';

MonitorConfig setup() => MonitorConfig(
  server: Uri.parse('https://tb.example'),
  prefix: 'test',
  provisionKey: 'key',
  provisionSecret: 'secret',
  apiProbe: Uri.parse('https://api.example'),
  internetProbe: Uri.parse('https://one.example'),
);

class Fixture {
  final packets = <Fields>[];
  final events = <MonitorEvent>[];
  int reads = 0;
  int api = 0;
  Completer<ProbeResult>? pendingApi;
  int external = 0;
  Map<String, dynamic> attrs = {};
  bool fail = false;
  late final monitor = testMonitor(
    testSession(
      setup(),
      MemoryStore(),
      readShared: () async {
        reads++;
        if (fail) {
          throw TimeoutException('settings');
        }
        return attrs;
      },

      post: (uri, data) async {
        if (uri.path.endsWith('/provision')) {
          return provisioned(data);
        }
        if (uri.path.endsWith('/telemetry')) {
          packets.add(data);
        }
        return ok;
      },
    ),
    () async => {'model': 'Tablet'},
    (_) async => {'networkType': 'Wi-Fi'},
    runProbe: (final url, final target) async {
      if (target == ProbeTarget.api) {
        api++;
        final delayed = pendingApi;
        if (delayed != null) {
          return delayed.future;
        }
        return ProbeResult.http(
          target: target,
          statusCode: 403,
          latencyMs: api,
        );
      }
      external++;
      return url.host == 'bad.example'
          ? const ProbeResult(ProbeStatus.timeout)
          : ProbeResult.http(target: target, statusCode: 204, latencyMs: 1);
    },
    onEvent: events.add,
  );
  Future<void> start(WidgetTester t) async {
    addTearDown(monitor.dispose);
    monitor
      ..start()
      ..didChangeAppLifecycleState(AppLifecycleState.resumed);
    await t.pump();
  }
}

void main() {
  testWidgets('a late HTTPS result cannot replace the check after resume', (
    final tester,
  ) async {
    final pending = Completer<ProbeResult>();
    final fixture = Fixture()..pendingApi = pending;
    await fixture.start(tester);
    expect(fixture.packets, isEmpty);
    fixture.monitor.didChangeAppLifecycleState(AppLifecycleState.paused);
    fixture.pendingApi = null;
    fixture.monitor.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(fixture.api, 2);
    pending.complete(const ProbeResult(ProbeStatus.timeout));
    await tester.pump();
    final packet = fixture.packets.single;
    expect(packet['apiStatus'], 'OK');
    expect(packet['apiLatencyMs'], 2);
    expect(packet['apiHttpStatus'], 403);
    fixture.monitor.dispose();
  });

  test(
    'invalid fields are isolated, absent remote settings restore defaults',
    () {
      final base = MonitorSettings.defaults(setup());
      var errors = 0;
      final one = base.merge(
        {
          'heartbeatIntervalSec': 10,
          'internetUrls': '["https://a.example","https://a.example"]',
        },
        base,
        () => errors++,
      );
      expect(one.urls.single.host, 'a.example');
      final two = one.merge(
        {
          'heartbeatIntervalSec': 0,
          'internetUrls': ['https://127.0.0.1/'],
          'apiCheckIntervalSec': 90,
        },
        base,
        () => errors++,
      );
      expect(errors, 2);
      expect(two.heartbeat.inSeconds, 10);
      expect(two.api.inSeconds, 90);
      expect(two.urls.single.host, 'a.example');
      final three = two.merge({}, base, () => errors++);
      expect(three.heartbeat.inSeconds, 60);
      expect(three.api.inSeconds, 60);
      expect(three.internet.inSeconds, 60);
      expect(three.urls.single.host, 'one.example');
      for (final url in [
        'http://a.example/',
        'https://a.example/?pw=x',
        'https://u:p@a.example',
        'https://device.local',
        'https://a.example:8080',
        'https://[::1]/',
      ]) {
        expect(
          base
              .merge(
                {
                  'internetUrls': [url],
                },
                base,
                () => errors++,
              )
              .urls,
          base.urls,
        );
      }
      for (final value in [
        '192.168.10.1',
        '10.1.1.1',
        '::1',
        'fc00::1',
        'fe80::1',
        '127.0.0.1',
        '169.254.1.1',
      ]) {
        expect(publicAddress(InternetAddress(value)), isFalse);
      }
    },
  );
  testWidgets('all three defaults run once a minute across settings polls', (
    t,
  ) async {
    final f = Fixture();
    await f.start(t);
    for (var i = 0; i <= 4; i++) {
      if (i > 0) {
        await t.pump(const Duration(seconds: 30));
      }
      final count = 1 + i ~/ 2;
      expect([
        f.reads,
        f.packets.length,
        f.api,
        f.external,
      ], everyElement(count));
    }
    expect(f.packets.map((p) => p['apiLatencyMs']), [1, 2, 3]);
    f.monitor.dispose();
  });
  testWidgets(
    'multiple addresses, independent intervals and live edits',
    (t) async {
      final f = Fixture()
        ..attrs = {
          'heartbeatIntervalSec': 10,
          'apiCheckIntervalSec': 20,
          'internetCheckIntervalSec': 15,
          'internetUrls': ['https://one.example', 'https://bad.example'],
        };
      await f.start(t);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(seconds: 10));
      }
      expect([f.packets.length, f.api, f.external], [6, 3, 8]);
      expect(f.packets.last['internetStatus'], 'TIMEOUT');
      final list =
          jsonDecode(f.packets.last['internetResults']! as String)
              as List<dynamic>;
      expect(list.length, 2);
      expect((list.first as Map<String, dynamic>)['httpStatus'], 204);
      f.attrs = {
        ...f.attrs,
        'heartbeatIntervalSec': 5,
        'internetUrls': <String>[],
      };
      await t.pump(const Duration(seconds: 10));
      final prior = f.packets.length;
      final count = f.external;
      await t.pump(const Duration(seconds: 5));
      expect(f.packets, hasLength(prior + 1));
      expect(f.external, count);
      expect(f.packets.last['internetStatus'], 'DISABLED');
      expect(f.packets.last['internetResults'], '[]');
      f.monitor.dispose();
    },
  );
  testWidgets(
    'settings failure preserves intervals and lifecycle stops all traffic',
    (t) async {
      final f = Fixture()..attrs = {'heartbeatIntervalSec': 10};
      await f.start(t);
      f.fail = true;
      for (var i = 0; i < 7; i++) {
        await t.pump(const Duration(seconds: 10));
      }
      expect(f.packets, hasLength(8));
      expect(f.events, contains(MonitorEvent.settingsUnavailable));
      final prior = [f.api, f.external, f.reads];
      f.monitor.didChangeAppLifecycleState(AppLifecycleState.inactive);
      await t.pump(const Duration(minutes: 10));
      expect([f.api, f.external, f.reads], prior);
      f.fail = false;
      f.monitor.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await t.pump();
      expect(f.packets, hasLength(9));
      expect([f.api, f.external, f.reads], prior.map((n) => n + 1));
      f.monitor.dispose();
    },
  );
}

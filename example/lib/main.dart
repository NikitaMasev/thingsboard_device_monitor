import 'package:material_ui/material_ui.dart';
import 'package:monitor_example/config.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

void main() => runApp(MonitorDemo(config: exampleConfig()));

const _teal = Color(0xff08796a);
const _ink = Color(0xff172c42);
const _muted = Color(0xff53697d);

class MonitorDemo extends StatelessWidget {
  const MonitorDemo({required this.config, super.key});

  final MonitorConfig? config;

  @override
  Widget build(final BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: _teal, primary: _teal),
      scaffoldBackgroundColor: const Color(0xfff3f6fa),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xfff3f6fa),
        foregroundColor: _ink,
      ),
    ),
    home: _MonitorPage(config: config),
  );
}

class _MonitorPage extends StatefulWidget {
  const _MonitorPage({required this.config});

  final MonitorConfig? config;

  @override
  State<_MonitorPage> createState() => _MonitorPageState();
}

String _time(final DateTime time) =>
    time.toLocal().toString().substring(11, 19);

class _MonitorPageState extends State<_MonitorPage> {
  DeviceMonitor? _monitor;
  final _events = <({String time, String text, bool warning})>[];
  DateTime? _lastSent;
  int _delivered = 0;

  void _log(final String text, {final bool warning = false}) {
    if (!mounted || _monitor == null) {
      return;
    }
    setState(() {
      _events.insert(0, (
        time: _time(DateTime.now()),
        text: text,
        warning: warning,
      ));
      if (_events.length > 30) {
        _events.removeLast();
      }
    });
  }

  void _event(final MonitorEvent event) {
    if (event == MonitorEvent.sent) {
      _delivered++;
      _lastSent = DateTime.now();
    }
    final label = switch (event) {
      MonitorEvent.registered => 'Device registered',
      MonitorEvent.sent => 'Heartbeat delivered',
      MonitorEvent.attributesUpdated => 'Device details updated',
      _ => event.name,
    };
    _log(
      label,
      warning: !const {
        MonitorEvent.registered,
        MonitorEvent.sent,
        MonitorEvent.attributesUpdated,
      }.contains(event),
    );
  }

  void _toggle() {
    if (_monitor != null) {
      _monitor!.dispose();
      _log('Monitoring stopped');
      setState(() => _monitor = null);
      return;
    }
    final config = widget.config;
    if (config == null) {
      return;
    }
    final elapsed = Stopwatch()..start();
    _monitor = DeviceMonitor(
      config,
      metrics: () => {'uptimeSeconds': elapsed.elapsed.inSeconds},
      onEvent: _event,
      onFailure: (final failure) {
        final code = failure.statusCode;
        _log(
          '${failure.operation.name} · ${failure.event.name}'
          '${code == null ? '' : ' · HTTP $code'}',
          warning: true,
        );
      },
    );
    _log('Monitoring started');
    _monitor!.start();
  }

  @override
  void dispose() {
    _monitor?.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final active = _monitor != null;
    final configured = widget.config != null;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 22,
        title: const Row(
          children: [
            Icon(Icons.monitor_heart_outlined, color: _teal, size: 28),
            SizedBox(width: 10),
            Text(
              'Device Monitor',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 11,
                              color: active
                                  ? const Color(0xff59e0be)
                                  : Colors.white54,
                            ),
                            const SizedBox(width: 9),
                            Text(
                              active
                                  ? 'Monitoring enabled'
                                  : configured
                                  ? 'Ready to start'
                                  : 'Setup required',
                              style: const TextStyle(
                                fontSize: 17,
                                color: Colors.white,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            _Value('Delivered', '$_delivered'),
                            _Value(
                              'Last heartbeat',
                              _lastSent == null ? '—' : _time(_lastSent!),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: configured ? _toggle : null,
                  icon: Icon(
                    active
                        ? Icons.stop_circle_outlined
                        : Icons.play_arrow_rounded,
                  ),
                  label: Text(active ? 'Stop monitoring' : 'Start monitoring'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  configured
                      ? 'Heartbeats run only while the app is in use. '
                            'View measurements in ThingsBoard.'
                      : 'Copy config.example.json to config.local.json. '
                            'Fill in your settings and restart '
                            'with --dart-define-from-file=config.local.json.',
                  style: const TextStyle(color: _muted, height: 1.45),
                ),
                const SizedBox(height: 28),
                const Text(
                  'Event log',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 12),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  child: Column(
                    children: [
                      if (_events.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No events yet',
                            style: TextStyle(color: _muted),
                          ),
                        ),
                      for (final item in _events)
                        ListTile(
                          leading: Icon(
                            item.warning
                                ? Icons.info_outline
                                : Icons.check_circle_outline,
                            color: item.warning ? Colors.deepOrange : _teal,
                            size: 21,
                          ),
                          title: Text(
                            item.text,
                            style: const TextStyle(color: _ink, fontSize: 14),
                          ),
                          trailing: Text(
                            item.time,
                            style: const TextStyle(color: _muted),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Value extends StatelessWidget {
  const _Value(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(final BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 25,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monitor_example/main.dart';
import 'package:thingsboard_device_monitor/thingsboard_device_monitor.dart';

void main() {
  testWidgets('no credentials means no registration', (final tester) async {
    await tester.pumpWidget(const MonitorDemo(config: null));
    expect(find.text('Setup required'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Start monitoring'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('monitoring is opt-in and credentials stay hidden', (
    final tester,
  ) async {
    await tester.pumpWidget(
      MonitorDemo(
        config: MonitorConfig(
          server: Uri.https('example.org'),
          provisionKey: 'example-key',
          provisionSecret: 'example-secret',
          prefix: 'TEST',
        ),
      ),
    );
    expect(find.text('Ready to start'), findsOneWidget);
    expect(find.text('No events yet'), findsOneWidget);
    expect(find.textContaining('example-secret'), findsNothing);
  });
}

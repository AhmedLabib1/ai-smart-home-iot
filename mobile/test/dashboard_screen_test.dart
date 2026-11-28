import 'package:ai_smart_home/core/widgets/device_card.dart';
import 'package:ai_smart_home/data/models/device_telemetry.dart';
import 'package:ai_smart_home/features/dashboard/dashboard_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DeviceTelemetry sample(
  String id,
  Map<String, dynamic> sensors,
  Map<String, dynamic> reported,
) => DeviceTelemetry.fromJson({
  'version': '1.0',
  'device_id': id,
  'last_seen_ms': 0,
  'sensors': sensors,
  'reported': reported,
  'firmware_version': '0.1.0',
});

final devices = [
  sample('door', {'door_closed': true}, {'lock_position': 'locked'}),
  sample(
    'garage',
    {'occupied': true, 'distance_cm': 15.4},
    {'indicator_on': true},
  ),
  sample('lighting', {'light_raw': 450}, {'led_on': true}),
  sample(
    'climate',
    {'temperature_c': 29.2, 'humidity_pct': 54.5},
    {'fan_on': false},
  ),
  sample(
    'security',
    {'motion_detected': false},
    {'armed': true, 'alarm_on': false},
  ),
];

void main() {
  testWidgets(
    'dashboard uses a two-column grid and opens the selected device',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DeviceTelemetry? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardScreen(
              devices: devices,
              onDeviceSelected: (device) => selected = device,
            ),
          ),
        ),
      );
      expect(find.text('5 devices'), findsOneWidget);
      expect(find.byType(DeviceCard), findsNWidgets(5));
      final door = find.text('Smart Door');
      final garage = find.text('Smart Garage');
      expect(tester.getTopLeft(door).dy, tester.getTopLeft(garage).dy);
      expect(
        tester.getTopLeft(garage).dx,
        greaterThan(tester.getTopLeft(door).dx),
      );
      await tester.tap(garage);
      expect(selected?.deviceId, 'garage');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow dashboard with larger text remains scrollable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(300, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: DashboardScreen(devices: devices, onDeviceSelected: (_) {}),
        ),
      ),
    );
    final security = find.text('Smart Security');
    await tester.ensureVisible(security);
    await tester.pumpAndSettle();
    expect(security.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard handles an empty device list', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardScreen(devices: const [], onDeviceSelected: (_) {}),
        ),
      ),
    );
    expect(find.text('0 devices'), findsOneWidget);
    expect(find.text('No devices available.'), findsOneWidget);
    expect(find.byType(DeviceCard), findsNothing);
  });
}

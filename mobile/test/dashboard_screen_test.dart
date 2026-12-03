import 'package:ai_smart_home/core/widgets/home_widgets.dart';
import 'package:ai_smart_home/data/models/device_telemetry.dart';
import 'package:ai_smart_home/data/models/home_models.dart';
import 'package:ai_smart_home/data/services/device_repository.dart';
import 'package:ai_smart_home/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'widget_test.dart' show back, enterDemo, start, tapVisible;

class _EmptyRepository implements DeviceRepository {
  @override
  Stream<List<DeviceTelemetry>> watchDevices() => Stream.value([]);
}

void main() {
  testWidgets(
    'home offers navigation to all five device details and retains the bottom bar',
    (tester) async {
      await start(tester);
      await enterDemo(tester);
      for (final device in HomeDevice.values) {
        final label = device == HomeDevice.door
            ? device.label
            : device.shortName;
        await tapVisible(tester, find.text(label).last);
        expect(find.widgetWithText(AppBar, device.shortName), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);
        await back(tester);
      }
    },
  );

  testWidgets('narrow home stays scrollable at an enlarged text scale', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await start(tester, size: const Size(320, 640));
    await enterDemo(tester);
    final security = find.widgetWithText(DetailTile, 'Security');
    await tester.ensureVisible(security);
    await tester.pumpAndSettle();
    expect(security.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty telemetry shows an empty state', (tester) async {
    await tester.pumpWidget(
      SmartHomeApp(repository: _EmptyRepository(), runHeartbeat: false),
    );
    await tester.pumpAndSettle();
    await enterDemo(tester);
    expect(find.text('No devices found'), findsOneWidget);
  });
}

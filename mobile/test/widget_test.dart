import 'package:ai_smart_home/data/mock_repositories/mock_scenario.dart';
import 'package:ai_smart_home/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> enter(WidgetTester tester) async {
  await tester.pumpWidget(const SmartHomeApp());
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('enter-demo')));
  await tester.pumpAndSettle();
}

Future<void> garage(WidgetTester tester) async {
  // A tall phone viewport keeps command feedback and demo controls in range.
  tester.view.physicalSize = const Size(420, 1450);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await enter(tester);
  await tester.tap(find.text('Garage'));
  await tester.pumpAndSettle();
}

Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(finder, 180, maxScrolls: 20);
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
}

Future<void> chooseMode(WidgetTester tester, bool auto) async {
  final target = find.byKey(const Key('garage-mode'));
  await reveal(tester, target);
  if (tester.widget<SwitchListTile>(target).value != auto) {
    await tester.tap(target);
    await tester.pumpAndSettle();
  }
  expect(tester.widget<SwitchListTile>(target).value, auto);
}

String led(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('reported-led'))).data!;

Future<void> openDemoTools(WidgetTester tester) async {
  final tools = find.text('Demo tools');
  await reveal(tester, tools);
  if (find.byKey(const Key('simulate-arrival')).evaluate().isEmpty) {
    await tester.tap(tools);
    await tester.pumpAndSettle();
  }
}

Future<void> setScenario(
  WidgetTester tester,
  MockScenario scenario,
  String label,
) async {
  await openDemoTools(tester);
  final dropdown = find.byKey(const Key('mock-scenario'));
  await reveal(tester, dropdown);
  await tester.tap(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
  expect(tester.widget<DropdownButton<MockScenario>>(dropdown).value, scenario);
  // Scroll back to the command controls; no pending animation at this point.
  await reveal(tester, find.byKey(const Key('led-switch')));
}

void main() {
  testWidgets('demo login and logout do not request credentials', (
    tester,
  ) async {
    await tester.pumpWidget(const SmartHomeApp());
    await tester.pumpAndSettle();
    expect(find.text('Demo sign-in'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.byKey(const Key('enter-demo')));
    await tester.pumpAndSettle();
    expect(find.text('Mock mode — no live device connection'), findsOneWidget);
    await tester.tap(find.byTooltip('Exit demo'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('enter-demo')), findsOneWidget);
  });

  testWidgets('dashboard contains five device samples at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await enter(tester);
    expect(find.text('AI Smart Home'), findsOneWidget);
    expect(find.text('Your devices'), findsOneWidget);
    for (final name in [
      'Smart Door',
      'Smart Garage',
      'Smart Lighting',
      'Smart Climate',
      'Smart Security',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('garage shows pending then matching simulated ACK and state', (
    tester,
  ) async {
    await garage(tester);
    await chooseMode(tester, false);
    expect(find.text('15.4 cm'), findsOneWidget);
    expect(find.text('Occupied'), findsOneWidget);
    expect(led(tester), 'On');
    final off = find.byKey(const Key('led-switch'));
    await reveal(tester, off);
    await tester.tap(off);
    await tester.pump();
    expect(find.text('Sending command...'), findsOneWidget);
    expect(led(tester), 'On');
    expect(tester.widget<SwitchListTile>(off).onChanged, isNull);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(led(tester), 'Off');
    expect(find.text('LED updated.'), findsOneWidget);
  });

  testWidgets('failed ACK leaves LED unchanged', (tester) async {
    await garage(tester);
    await chooseMode(tester, false);
    await setScenario(tester, MockScenario.failed, 'Failed ACK');
    final off = find.byKey(const Key('led-switch'));
    await reveal(tester, off);
    await tester.tap(off);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(led(tester), 'On');
    expect(find.text('Could not change the LED.'), findsOneWidget);
  });

  testWidgets('timeout does not imply physical success or change LED', (
    tester,
  ) async {
    await garage(tester);
    await chooseMode(tester, false);
    await setScenario(tester, MockScenario.noAck, 'No ACK / timeout');
    final off = find.byKey(const Key('led-switch'));
    await reveal(tester, off);
    await tester.tap(off);
    await tester.pump();
    expect(find.text('Sending command...'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
    await tester.pumpAndSettle();
    expect(find.text('No response. LED change not confirmed.'), findsOneWidget);
    expect(led(tester), 'On');
  });

  testWidgets(
    'auto mode is default; manual buttons and ACK scenarios are disabled',
    (tester) async {
      await garage(tester);
      final mode = find.byKey(const Key('garage-mode'));
      expect(tester.widget<SwitchListTile>(mode).value, isTrue);
      expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('led-switch')))
            .onChanged,
        isNull,
      );
      expect(find.byKey(const Key('simulate-arrival')), findsNothing);
      expect(find.byKey(const Key('mock-scenario')), findsNothing);
      await openDemoTools(tester);
      final dropdown = find.byKey(const Key('mock-scenario'));
      await reveal(tester, dropdown);
      expect(
        tester.widget<DropdownButton<MockScenario>>(dropdown).onChanged,
        isNull,
      );
    },
  );

  testWidgets('demo sensor changes parking and LED in auto mode', (
    tester,
  ) async {
    await garage(tester);
    await openDemoTools(tester);
    final leaves = find.byKey(const Key('simulate-departure'));
    await reveal(tester, leaves);
    await tester.tap(leaves);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Parking status'));
    expect(find.text('Available'), findsOneWidget);
    expect(find.text('65.0 cm'), findsOneWidget);
    expect(led(tester), 'Off');
    final arrives = find.byKey(const Key('simulate-arrival'));
    await reveal(tester, arrives);
    await tester.tap(arrives);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Parking status'));
    expect(find.text('Occupied'), findsOneWidget);
    expect(led(tester), 'On');
  });

  testWidgets('manual mode separates occupancy and LED; auto mode reconciles', (
    tester,
  ) async {
    await garage(tester);
    await chooseMode(tester, false);
    await openDemoTools(tester);
    final leaves = find.byKey(const Key('simulate-departure'));
    await reveal(tester, leaves);
    await tester.tap(leaves);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('Parking status'));
    expect(find.text('Available'), findsOneWidget);
    expect(led(tester), 'On');
    await chooseMode(tester, true);
    expect(led(tester), 'Off');
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('led-switch')))
          .onChanged,
      isNull,
    );
  });

  testWidgets('rejected ACK leaves manual LED unchanged', (tester) async {
    await garage(tester);
    await chooseMode(tester, false);
    await setScenario(tester, MockScenario.rejected, 'Rejected ACK');
    final off = find.byKey(const Key('led-switch'));
    await reveal(tester, off);
    await tester.tap(off);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(led(tester), 'On');
    expect(find.text('Command was rejected.'), findsOneWidget);
  });

  testWidgets(
    'garage is compact on a normal phone and demo tools start hidden',
    (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await enter(tester);
      await tester.tap(find.text('Garage'));
      await tester.pumpAndSettle();
      expect(find.text('Occupied'), findsOneWidget);
      expect(find.text('Distance'), findsOneWidget);
      expect(
        find.byKey(const Key('garage-mode')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(const Key('led-switch')).hitTestable(), findsOneWidget);
      expect(find.text('Demo tools'), findsOneWidget);
      expect(find.text('Car arrives'), findsNothing);
      expect(find.byKey(const Key('mock-scenario')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('assistant remains explicitly disconnected', (tester) async {
    await enter(tester);
    await tester.tap(find.text('Assistant'));
    await tester.pumpAndSettle();
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.textContaining('Not connected.'), findsOneWidget);
  });

  testWidgets('theme switches to dark', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await enter(tester);
    await tester.tap(find.byTooltip('Switch to dark mode'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
      ThemeMode.dark,
    );
  });
}

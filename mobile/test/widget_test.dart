import 'package:ai_smart_home/core/state/home_controller.dart';
import 'package:ai_smart_home/core/state/local_preferences.dart';
import 'package:ai_smart_home/data/models/home_models.dart';
import 'package:ai_smart_home/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> start(
  WidgetTester tester, {
  SharedPreferences? storage,
  Size size = const Size(393, 852),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(SmartHomeApp(storage: storage, runHeartbeat: false));
  await tester.pumpAndSettle();
}

Future<void> enterDemo(WidgetTester tester) =>
    tapVisible(tester, find.text('Enter demo'));

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> tab(WidgetTester tester, String name) => tapVisible(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(name)),
);

Future<void> back(WidgetTester tester) =>
    tapVisible(tester, find.byTooltip('Back'));

Future<void> openSimulator(WidgetTester tester) async {
  await tab(tester, 'Settings');
  await tapVisible(tester, find.text('Demo controls'));
}

void main() {
  testWidgets('login validates credentials and signs out of the demo', (
    tester,
  ) async {
    await start(tester);
    expect(
      Theme.of(tester.element(find.text('Welcome home.'))).brightness,
      Brightness.light,
    );
    await tapVisible(tester, find.text('Sign in'));
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    await tester.enterText(
      find.byType(TextFormField).first,
      'someone@example.com',
    );
    await tester.enterText(find.byType(TextFormField).last, 'incorrect');
    await tapVisible(tester, find.byTooltip('Show password'));
    expect(find.byTooltip('Hide password'), findsOneWidget);
    await tapVisible(tester, find.text('Sign in'));
    expect(
      find.text('Those details do not match the local demo account.'),
      findsOneWidget,
    );
    await tester.enterText(
      find.byType(TextFormField).first,
      'demo@atrium.example',
    );
    await tester.enterText(find.byType(TextFormField).last, 'AtriumDemo');
    await tapVisible(tester, find.text('Sign in'));
    expect(find.text('Atrium Home'), findsOneWidget);
    await tab(tester, 'Settings');
    await tapVisible(tester, find.text('Sign out'));
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Sign out'));
    expect(find.text('Enter demo'), findsOneWidget);
  });

  testWidgets(
    'garage sensor updates demo controls, home, detail and monitoring',
    (tester) async {
      await start(tester);
      await enterDemo(tester);
      await openSimulator(tester);
      await tapVisible(tester, find.text('Leave'));
      expect(find.text('Parking bay is clear'), findsOneWidget);
      await tab(tester, 'Home');
      expect(find.text('Available · 65.0 cm'), findsOneWidget);
      await tab(tester, 'Devices');
      expect(find.text('Available · 65.0 cm'), findsOneWidget);
      await tapVisible(tester, find.text('Garage'));
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('65.0 cm'), findsOneWidget);
      expect(
        tester.widget<Switch>(find.byKey(const Key('garage-output'))).value,
        isFalse,
      );
      await back(tester);
      await tapVisible(tester, find.text('Device monitoring'));
      expect(find.textContaining('Available · 65.0 cm'), findsOneWidget);
    },
  );

  testWidgets(
    'manual garage command shows pending then ACK and reported state',
    (tester) async {
      await start(tester);
      await enterDemo(tester);
      await tapVisible(tester, find.text('Garage'));
      await tapVisible(tester, find.text('Manual'));
      final control = find.byKey(const Key('garage-output'));
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pump();
      expect(find.text('Waiting for device'), findsOneWidget);
      expect(tester.widget<Switch>(control).value, isTrue);
      await tester.pump(const Duration(milliseconds: 750));
      await tester.pumpAndSettle();
      expect(find.text('Command acknowledged'), findsOneWidget);
      expect(tester.widget<Switch>(control).value, isFalse);
    },
  );

  testWidgets('motion alert opens details, marks read and leads to security', (
    tester,
  ) async {
    await start(tester);
    await enterDemo(tester);
    await openSimulator(tester);
    await tapVisible(tester, find.text('Trigger'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tab(tester, 'Alerts');
    await tapVisible(tester, find.text('Security'));
    await tapVisible(tester, find.text('Motion while armed'));
    expect(find.text('The PIR sensor triggered the buzzer.'), findsOneWidget);
    await tapVisible(tester, find.text('Mark as read'));
    expect(find.text('Read'), findsOneWidget);
    await tapVisible(tester, find.text('Open Smart Security'));
    expect(find.text('Alarm active'), findsOneWidget);
    await tapVisible(tester, find.text('Silence alarm'));
    await tapVisible(
      tester,
      find.widgetWithText(FilledButton, 'Silence alarm'),
    );
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    expect(find.text('Home is armed.'), findsOneWidget);
    expect(find.text('No active alarm'), findsWidgets);
  });

  testWidgets('authorized people can be added with consent and revoked', (
    tester,
  ) async {
    await start(tester);
    await enterDemo(tester);
    await tapVisible(tester, find.text('Smart Door'));
    await tapVisible(tester, find.text('Authorized people'));
    await tapVisible(tester, find.text('Add person'));
    final add = find.widgetWithText(OutlinedButton, 'Add demo person');
    expect(tester.widget<OutlinedButton>(add).onPressed, isNull);
    await tester.enterText(find.byType(TextField), 'Taylor Example');
    await tapVisible(tester, find.byType(Switch));
    await tapVisible(tester, add);
    expect(find.text('Taylor Example'), findsOneWidget);
    await tapVisible(tester, find.byTooltip('Manage Taylor Example'));
    await tapVisible(tester, find.text('Revoke Taylor Example'));
    await tapVisible(tester, find.text('Revoke'));
    expect(find.text('Taylor Example'), findsNothing);
  });

  testWidgets(
    'theme, profile and notification preferences persist across launches',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      await start(tester, storage: preferences);
      await enterDemo(tester);
      await tab(tester, 'Settings');
      await tapVisible(tester, find.text('Appearance'));
      await tapVisible(tester, find.text('Dark'));
      await back(tester);
      await tapVisible(tester, find.text('Notifications'));
      await tapVisible(tester, find.byType(Switch).first);
      await back(tester);
      await tapVisible(tester, find.text('Edit profile'));
      await tester.enterText(find.byType(TextField), 'Sam');
      await tapVisible(tester, find.text('Save changes'));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        SmartHomeApp(storage: preferences, runHeartbeat: false),
      );
      await tester.pumpAndSettle();
      await enterDemo(tester);
      final context = tester.element(find.text('Atrium Home'));
      expect(Theme.of(context).brightness, Brightness.dark);
      expect(find.textContaining(', Sam.'), findsOneWidget);
      final local = LocalPreferences(preferences);
      expect(local.enabled(NoticePreference.security), isFalse);
      expect(local.showsBanner(EventCategory.security), isFalse);
      expect(HomeScope.of(context).onlineCount, 5);
      local.dispose();
    },
  );

  testWidgets(
    'device directory filters a simulated disconnection and reconnects',
    (tester) async {
      await start(tester);
      await enterDemo(tester);
      await openSimulator(tester);
      await tapVisible(tester, find.text('Device connection'));
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Heartbeat missed'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tab(tester, 'Devices');
      await tapVisible(tester, find.text('Offline').last);
      await tapVisible(tester, find.text('Garage'));
      expect(find.text('Device offline'), findsOneWidget);
      expect(
        tester.widget<Switch>(find.byKey(const Key('garage-output'))).onChanged,
        isNull,
      );
      await openSimulator(tester);
      await tapVisible(tester, find.text('Device connection'));
      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(find.text('Heartbeat missed'), findsNothing);
    },
  );
}

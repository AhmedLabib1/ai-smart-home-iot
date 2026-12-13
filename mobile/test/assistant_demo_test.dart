import 'package:ai_smart_home/data/mock_repositories/assistant_demo_session.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> openAssistant(WidgetTester tester) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(const SmartHomeApp(runHeartbeat: false));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Enter demo'));
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Assistant'),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> sendMessage(WidgetTester tester, String text) async {
  await tester.enterText(find.byKey(const Key('assistant-input')), text);
  await tester.pump();
  await tester.tap(find.byKey(const Key('assistant-send')));
  await tester.pumpAndSettle();
}

void main() {
  test(
    'assistant status uses the current mock snapshot, not fixed text',
    () async {
      final repository = MockDeviceRepository();
      addTearDown(repository.dispose);
      final session = AssistantDemoSession();
      session.send(
        ' IS THE GARAGE OCCUPIED? ',
        devices: await repository.watchDevices().first,
      );
      expect(session.messages.last.text, 'The demo garage is occupied.');
      repository.simulateGarageDistance(65);
      session.send(
        'Is the garage occupied?',
        devices: await repository.watchDevices().first,
      );
      expect(session.messages.last.text, 'The demo garage is available.');
      session.send(
        'What is the temperature?',
        devices: await repository.watchDevices().first,
      );
      expect(session.messages.last.text, 'The sample temperature is 29.2 °C.');
    },
  );

  test('preview commands cannot mutate the device repository', () async {
    final repository = MockDeviceRepository();
    addTearDown(repository.dispose);
    final before = await repository.watchDevices().first;
    final session = AssistantDemoSession();
    for (final text in [
      'Turn off the lights',
      'Turn off the garage LED',
      'Unlock the door',
    ]) {
      expect(session.send(text, devices: before), isTrue);
      expect(session.messages.last.text, contains('No command sent.'));
    }
    expect(await repository.watchDevices().first, orderedEquals(before));
  });

  test('unknown and unavailable requests do not invent readings', () {
    final session = AssistantDemoSession();
    session.send('Is the garage occupied?', devices: null);
    expect(session.messages.last.text, contains('not available'));
    session.send('Do something', devices: const []);
    expect(session.messages.last.text, contains('No command sent.'));
  });

  test('blank and oversized messages are not added to chat', () {
    final session = AssistantDemoSession();
    expect(session.send('   ', devices: null), isFalse);
    expect(session.send(List.filled(501, 'a').join(), devices: null), isFalse);
    expect(session.messages, hasLength(1));
  });

  testWidgets('assistant suggests examples and replies to the garage query', (
    tester,
  ) async {
    await openAssistant(tester);
    expect(find.text('How can I help?'), findsOneWidget);
    expect(find.text('Mock assistant · voice unavailable'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const Key('assistant-send')))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Is the garage occupied?'));
    await tester.pumpAndSettle();
    expect(find.text('The demo garage is occupied.'), findsOneWidget);
    expect(find.text('Is the garage occupied?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('typed requests are shown without claiming device success', (
    tester,
  ) async {
    await openAssistant(tester);
    await sendMessage(tester, 'Turn off the lights');
    expect(find.text('Turn off the lights'), findsOneWidget);
    expect(
      find.text('Demo preview: turn off the lights. No command sent.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('assistant-input')))
          .controller!
          .text,
      isEmpty,
    );
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('Living on · Outdoor off'), findsOneWidget);
  });

  testWidgets('chat survives tab navigation and can be reset', (tester) async {
    await openAssistant(tester);
    await sendMessage(tester, 'What is the temperature?');
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Assistant'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('The sample temperature is 29.2 °C.'), findsOneWidget);
    await tester.tap(find.byTooltip('Reset conversation'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset chat'));
    await tester.pumpAndSettle();
    expect(find.text('The sample temperature is 29.2 °C.'), findsNothing);
    expect(find.text('Is the garage occupied?'), findsOneWidget);
  });

  testWidgets('voice button clearly reports that recording is unavailable', (
    tester,
  ) async {
    await openAssistant(tester);
    await tester.tap(find.byTooltip('Voice input'));
    await tester.pumpAndSettle();
    expect(
      find.text('Voice processing is unavailable in this demo.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('keyboard resize preserves assistant input focus and draft', (tester) async {
    await openAssistant(tester);
    final input = find.byKey(const Key('assistant-input'));
    await tester.tap(input);
    await tester.enterText(input, 'draft');
    await tester.pumpAndSettle();
    final focus = tester.widget<TextField>(input).focusNode!;
    expect(focus.hasFocus, isTrue);
    addTearDown(tester.view.resetViewInsets);
    tester.view.viewInsets = const FakeViewPadding(bottom: 480);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    expect(tester.widget<TextField>(input).controller!.text, 'draft');
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(tester.widget<TextField>(input).controller!.text, 'draft');
    expect(tester.takeException(), isNull);
  });
}

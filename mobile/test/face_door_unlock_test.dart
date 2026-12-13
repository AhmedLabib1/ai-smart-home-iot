import 'dart:async';

import 'package:ai_smart_home/core/state/home_controller.dart';
import 'package:ai_smart_home/data/models/device_command.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/features/face/face_door_unlock.dart';
import 'package:ai_smart_home/features/face/mobile_face_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('atrium/mobile_face');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const person = {'id': 'enrolled-id', 'name': 'Demo person'};
  const matched = {'status': 'matched', 'id': 'enrolled-id', 'similarity': 0.8};
  late List<String> calls;
  late String? scope;
  late bool active;
  late bool allowed;
  late bool foreground;
  late bool enabled;
  late int sent;
  late List<Map<String, String>> people;
  late Object? nativeResult;
  late void Function()? onVerify;

  final ack = CommandUpdate(
    DeviceCommand(
      commandId: 'test-command', deviceId: 'door', action: 'unlock',
      requestedBy: 'test-user', createdAtMs: 1000, expiresAtMs: 11000,
    ),
    Delivery.acknowledged,
  );

  setUp(() {
    calls = [];
    scope = 'project:account';
    active = true;
    allowed = true;
    foreground = true;
    enabled = true;
    sent = 0;
    people = [person];
    nativeResult = matched;
    onVerify = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      expect(call.arguments['scope'], 'project:account');
      expect(sent, 0, reason: 'Never dispatch before authorization');
      if (call.method == 'list') return people;
      expect(call.method, 'verify');
      onVerify?.call();
      return nativeResult;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<FaceDoorUnlockResult> request() => runFaceDoorUnlock(
    enabled: enabled, supported: true, scopeNow: () => scope,
    sessionActive: () => active, foreground: () => foreground,
    canSend: () => allowed,
    submit: () async { sent++; return ack; },
  );

  test('one fresh authorized face sends one command after current vault check', () async {
    final result = await request();
    expect(calls, ['list', 'verify', 'list']);
    expect(sent, 1);
    expect(result.command, same(ack));
    expect(result.blocked, isNull);
  });

  for (final scenario in ['disabled', 'empty enrollment', 'unknown', 'cancelled',
    'revoked', 'permission changed', 'account changed', 'route changed', 'bad score']) {
    test('face unlock fails closed: $scenario', () async {
      switch (scenario) {
        case 'disabled': enabled = false;
        case 'empty enrollment': people = [];
        case 'unknown': nativeResult = {'status': 'denied'};
        case 'cancelled': nativeResult = null;
        case 'revoked': onVerify = () { people = []; };
        case 'permission changed': onVerify = () { allowed = false; };
        case 'account changed': onVerify = () { scope = 'project:other'; };
        case 'route changed': onVerify = () { active = false; };
        case 'bad score': nativeResult = {...matched, 'similarity': .49};
      }
      final result = await request();
      expect(sent, 0);
      expect(result.command, isNull);
      expect(result.blocked, contains('No device command sent'));
      if (scenario == 'disabled') expect(calls, isEmpty);
      if (scenario == 'empty enrollment') expect(calls, ['list']);
    });
  }

  test('concurrent tap is blocked while camera authorization is pending', () async {
    final cameraOpened = Completer<void>();
    final cameraResult = Completer<Object?>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'list') return [person];
      cameraOpened.complete();
      return cameraResult.future;
    });
    final first = request();
    await cameraOpened.future;
    final second = await request();
    expect(second.blocked, contains('already running'));
    expect(sent, 0);
    cameraResult.complete(matched);
    expect((await first).command, same(ack));
    expect(sent, 1);
  });

  testWidgets('face management has enrollment but no independent verification actions', (tester) async {
    final repository = MockDeviceRepository();
    final home = HomeController(repository, repository, repository, null);
    addTearDown(repository.dispose);
    addTearDown(home.dispose);
    await tester.pumpWidget(MaterialApp(home: MobileFaceScreen(home: home, scope: 'test')));
    await tester.pumpAndSettle();
    expect(find.text('Enroll a person'), findsOneWidget);
    expect(find.text('Verify face only'), findsNothing);
    expect(find.text('Verify & unlock demo door'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

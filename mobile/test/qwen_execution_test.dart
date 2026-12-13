import 'dart:convert';

import 'package:ai_smart_home/core/state/home_controller.dart';
import 'package:ai_smart_home/data/mock_repositories/assistant_demo_session.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/data/models/device_command.dart';
import 'package:ai_smart_home/data/models/device_telemetry.dart';
import 'package:ai_smart_home/data/models/home_models.dart';
import 'package:ai_smart_home/data/services/hosted_qwen_assistant_service.dart';
import 'package:ai_smart_home/features/assistant/assistant_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

HostedQwenAssistantService service(Map<String, Object?> payload) =>
    HostedQwenAssistantService(
      baseUrl: 'https://example.test',
      idTokenProvider: () async => 'test-token',
      client: MockClient((_) async => http.Response(jsonEncode(payload), 200)),
    );

Map<String, Object?> proposal(String? device, String action, {bool executed = false}) => {
  'device_id': device,
  'action': action,
  'needs_confirmation': false,
  'executed': executed,
};

DeviceTelemetry sample(HomeDevice device, String field, Object value) =>
    DeviceTelemetry(
      deviceId: device.name,
      lastSeenMs: 1000,
      sensors: const {},
      reported: {field: value},
      firmwareVersion: 'test',
    );

class _Controller extends HomeController {
  _Controller(MockDeviceRepository repository)
      : super(repository, repository, repository, null);
  bool allowed = true;
  int sent = 0;
  Delivery outcome = Delivery.acknowledged;
  DeviceTelemetry? reported;
  HomeDevice? lastDevice;
  String? lastAction;
  @override
  bool get usesFirebase => true;
  @override
  bool canSend(HomeDevice id, String action) => allowed;
  @override
  bool online(HomeDevice id) => true;
  @override
  DeviceTelemetry? device(HomeDevice id) =>
      reported ?? sample(id, 'lock_position', 'unlocked');
  @override
  Future<CommandUpdate?> sendWithResult(HomeDevice id, String action) async {
    sent++;
    lastDevice = id;
    lastAction = action;
    return CommandUpdate(DeviceCommand(
      commandId: 'test-command', deviceId: id.name, action: action,
      requestedBy: 'test-user', createdAtMs: 1000, expiresAtMs: 11000,
    ), outcome);
  }
}

void main() {
  final cases = <(HomeDevice, String, String, Object)>[
    (HomeDevice.lighting, 'turn_on', 'led_on', true),
    (HomeDevice.lighting, 'turn_off', 'led_on', false),
    (HomeDevice.lighting, 'turn_on_outdoor', 'outdoor_led_on', true),
    (HomeDevice.lighting, 'turn_off_outdoor', 'outdoor_led_on', false),
    (HomeDevice.garage, 'turn_on', 'indicator_on', true),
    (HomeDevice.garage, 'turn_off', 'indicator_on', false),
    (HomeDevice.climate, 'turn_on', 'fan_on', true),
    (HomeDevice.climate, 'turn_off', 'fan_on', false),
    (HomeDevice.door, 'lock', 'lock_position', 'locked'),
    (HomeDevice.door, 'unlock', 'lock_position', 'unlocked'),
    (HomeDevice.security, 'arm', 'armed', true),
    (HomeDevice.security, 'disarm', 'armed', false),
    (HomeDevice.security, 'silence_alarm', 'alarm_on', false),
  ];
  for (final (device, action, field, expected) in cases) {
    test('${device.name}/$action is a typed proposal; checks exact actuator', () async {
      final parsed = await service(proposal(device.name, action)).interpretCommand('test');
      final intent = parsed.intent!;
      expect(intent.device, device);
      expect(intent.action, action);
      expect(intent.matchesReported(sample(device, field, expected)), isTrue);
      expect(intent.matchesReported(sample(device, 'not_the_actuator', expected)), isFalse);
      final wrong = expected is bool ? !expected : 'unknown';
      expect(intent.matchesReported(sample(device, field, wrong)), isFalse);
      if (action == 'unlock' || action == 'disarm' || action == 'silence_alarm') {
        expect(intent.needsConfirmation, isTrue);
      }
    });
  }
  test('invalid pairs, clarification and executed responses produce no proposal', () async {
    for (final payload in [
      proposal('garage', 'unlock'),
      proposal('unknown', 'turn_on'),
      proposal(null, 'clarify'),
      proposal('door', 'unlock', executed: true),
      {'device_id': 'lighting', 'action': 'turn_on'},
    ]) {
      expect((await service(payload).interpretCommand('test')).intent, isNull);
    }
  });
  for (final scenario in ['confirm', 'cancel', 'offline', 'permission changed', 'timeout']) {
    testWidgets('$scenario: execution only through explicitly approved command path', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MockDeviceRepository();
      final controller = _Controller(repository);
      addTearDown(repository.dispose);
      addTearDown(controller.dispose);
      if (scenario == 'offline') controller.allowed = false;
      if (scenario == 'timeout') controller.outcome = Delivery.timeout;
      controller.reported = sample(HomeDevice.security, 'armed', true);
      final session = AssistantDemoSession();
      await tester.pumpWidget(MaterialApp(home: AssistantScreen(
        session: session,
        service: service(proposal('security', 'arm')),
        devices: const [],
        live: true,
        aiPreview: true,
        commandController: controller,
        directDemo: false,
      )));
      await tester.tap(find.text('فعل نظام الحماية'));
      // A progress indicator animates while the confirmation dialog is open.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(controller.sent, 0);
      if (scenario == 'offline') {
        expect(find.text('Confirm & execute'), findsNothing);
        expect(session.messages.last.text, contains('No device command sent'));
      } else {
        expect(find.text('Confirm & execute'), findsOneWidget);
        if (scenario == 'permission changed') controller.allowed = false;
        await tester.tap(find.text(scenario == 'cancel' ? 'Cancel' : 'Confirm & execute'));
        await tester.pumpAndSettle();
        if (scenario == 'confirm' || scenario == 'timeout') {
          expect(controller.sent, 1);
          expect(controller.lastDevice, HomeDevice.security);
          expect(controller.lastAction, 'arm');
          expect(session.messages.last.text, contains(scenario == 'confirm'
              ? 'Latest telemetry matches' : 'Completion was not confirmed'));
        } else {
          expect(controller.sent, 0);
          expect(session.messages.last.text, contains('No device command sent'));
        }
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final scenario in ['routine', 'sensitive', 'server flag', 'cancelled speech', 'offline']) {
    testWidgets('voice $scenario: auto-submit final transcript, protect sensitive actions', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(430, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MockDeviceRepository();
      final controller = _Controller(repository);
      addTearDown(repository.dispose);
      addTearDown(controller.dispose);
      final session = AssistantDemoSession();
      final sensitive = scenario == 'sensitive';
      final transcript = sensitive ? 'الغي نظام الحماية' : 'ولع نور الصالة';
      final payload = sensitive ? proposal('security', 'disarm') : proposal('lighting', 'turn_on');
      if (scenario == 'server flag') payload['needs_confirmation'] = true;
      if (scenario == 'offline') controller.allowed = false;
      if (!sensitive) controller.reported = sample(HomeDevice.lighting, 'led_on', true);
      var calls = 0;
      var speechCalls = 0;
      final backend = HostedQwenAssistantService(
        baseUrl: 'https://example.test',
        idTokenProvider: () async => 'test-token',
        client: MockClient((request) async {
          calls++;
          expect(jsonDecode(request.body)['text'], transcript);
          return http.Response(jsonEncode(payload), 200);
        }),
      );
      const speech = MethodChannel('atrium/speech');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(speech, (call) async {
        speechCalls++;
        expect(call.method, 'recognize');
        expect(call.arguments['locale'], 'ar-EG');
        return scenario == 'cancelled speech' ? null : transcript;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(speech, null));
      await tester.pumpWidget(MaterialApp(home: AssistantScreen(
        session: session,
        service: backend,
        devices: const [],
        live: true,
        aiPreview: true,
        commandController: controller,
        directDemo: false,
      )));
      await tester.tap(find.byTooltip('Voice input'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(speechCalls, 1);
      if (scenario == 'cancelled speech') {
        expect(calls, 0);
        expect(controller.sent, 0);
        expect(session.messages, hasLength(1));
      } else {
        expect(calls, 1);
        expect(session.messages.where((m) => m.fromUser).single.text, transcript);
        if (sensitive || scenario == 'server flag') {
          expect(find.text('Confirm & execute'), findsOneWidget);
          expect(controller.sent, 0);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(controller.sent, 0);
        } else if (scenario == 'offline') {
          expect(find.text('Confirm & execute'), findsNothing);
          expect(controller.sent, 0);
          expect(session.messages.last.text, contains('No device command sent'));
        } else {
          await tester.pumpAndSettle();
          expect(find.text('Confirm & execute'), findsNothing);
          expect(controller.sent, 1);
          expect(controller.lastDevice, HomeDevice.lighting);
          expect(controller.lastAction, 'turn_on');
          expect(session.messages.last.text, contains('Latest telemetry matches'));
        }
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  // Direct demo execution cannot bypass face authorization. The default test
  // build has no face-unlock define, so both door-unlock inputs fail closed.
  for (final voice in [false, true]) {
    for (final scenario in [
      'unlock', 'disarm', 'silence alarm', 'routine', 'server flag',
      'permission revoked', 'clarify', 'timeout',
    ]) {
      testWidgets('direct demo ${voice ? 'voice' : 'text'}: $scenario', (tester) async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        tester.view.physicalSize = const Size(430, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final repository = MockDeviceRepository();
        final controller = _Controller(repository);
        addTearDown(repository.dispose);
        addTearDown(controller.dispose);
        final session = AssistantDemoSession();
        final (device, action, field, value, query) = switch (scenario) {
          'disarm' => (HomeDevice.security, 'disarm', 'armed', false, 'Disarm security'),
          'silence alarm' => (HomeDevice.security, 'silence_alarm', 'alarm_on', false, 'Silence alarm'),
          'routine' || 'server flag' => (HomeDevice.lighting, 'turn_on', 'led_on', true, 'Turn on living lights'),
          'timeout' => (HomeDevice.climate, 'turn_on', 'fan_on', true, 'Turn on fan'),
          _ => (HomeDevice.door, 'unlock', 'lock_position', 'unlocked', 'Unlock door'),
        };
        final payload = scenario == 'clarify'
            ? proposal(null, 'clarify')
            : proposal(device.name, action);
        if (scenario == 'server flag') payload['needs_confirmation'] = true;
        if (scenario == 'timeout') controller.outcome = Delivery.timeout;
        controller.reported = sample(device, field, value);
        var calls = 0;
        final backend = HostedQwenAssistantService(
          baseUrl: 'https://example.test',
          idTokenProvider: () async => 'test-token',
          client: MockClient((request) async {
            calls++;
            expect(jsonDecode(request.body)['text'], query);
            if (scenario == 'permission revoked') controller.allowed = false;
            return http.Response(jsonEncode(payload), 200);
          }),
        );
        if (voice) {
          const speech = MethodChannel('atrium/speech');
          final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(speech, (_) async => query);
          addTearDown(() => messenger.setMockMethodCallHandler(speech, null));
        }
        await tester.pumpWidget(MaterialApp(home: AssistantScreen(
          session: session,
          service: backend,
          devices: const [],
          live: true,
          aiPreview: true,
          commandController: controller,
          directDemo: true,
        )));
        if (voice) {
          await tester.tap(find.byTooltip('Voice input'));
        } else {
          await tester.enterText(find.byKey(const Key('assistant-input')), query);
          await tester.pump();
          await tester.tap(find.byKey(const Key('assistant-send')));
        }
        await tester.pump();
        await tester.pumpAndSettle();
        expect(calls, 1);
        expect(find.text('Confirm & execute'), findsNothing);
        expect(session.messages.where((m) => m.fromUser).single.text, query);
        if (scenario == 'permission revoked' || scenario == 'clarify' || scenario == 'unlock') {
          expect(controller.sent, 0);
          expect(session.messages.last.text, contains('No device command sent'));
        } else {
          expect(controller.sent, 1);
          expect(controller.lastDevice, device);
          expect(controller.lastAction, action);
          expect(session.messages.last.text, contains(scenario == 'timeout'
              ? 'Completion was not confirmed' : 'Latest telemetry matches'));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }
  }
}

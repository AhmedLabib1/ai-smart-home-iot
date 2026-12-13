import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ai_smart_home/data/firebase/firebase_cloud_config.dart';
import 'package:ai_smart_home/data/firebase/firebase_home_records.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/data/models/device_command.dart';
import 'package:ai_smart_home/data/models/home_models.dart';
import 'package:ai_smart_home/data/services/firebase_session.dart';
import 'package:ai_smart_home/data/services/home_repository.dart';
import 'package:ai_smart_home/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestHome extends MockDeviceRepository implements ConnectedHome {
  final result = Completer<DeviceAck?>();
  DeviceCommand? submitted;

  @override
  bool get connected => true;
  @override
  DateTime now() => clock();
  @override
  bool hasSettings(HomeDevice device) => true;
  @override
  bool allowsCommand(HomeDevice device, String action) => true;
  @override
  DeviceCommand createCommand(HomeDevice device, String action) =>
      DeviceCommand(
        commandId: 'test_push_id',
        deviceId: device.name,
        action: action,
        requestedBy: 'firebase-user-uid',
        createdAtMs: now().millisecondsSinceEpoch,
        expiresAtMs: now().millisecondsSinceEpoch + 10000,
      );
  @override
  Future<DeviceAck?> submit(DeviceCommand command) {
    submitted = command;
    return result.future;
  }
}

class _TestSession implements FirebaseSession {
  _TestHome? home;
  bool signedOut = false;

  @override
  Future<String?> signIn(String email, String password) async => email;

  @override
  Future<void> signOut() async => signedOut = true;

  @override
  ConnectedHome openHome() => home = _TestHome();
}

Map<String, dynamic> _fixture(String name) =>
    jsonDecode(File('../contracts/examples/$name.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  test('cloud configuration rejects non-Firebase URLs and emulator IDs', () {
    FirebaseCloudConfig config(String project, String url) =>
        FirebaseCloudConfig(
          projectId: project,
          appId: '1:123:android:a123',
          apiKey: 'fixture-key',
          messagingSenderId: '123',
          databaseUrl: url,
        );
    const url =
        'https://atrium-school-test-default-rtdb.europe-west1.firebasedatabase.app';
    expect(config('atrium-school-test', url).options().databaseURL, url);
    expect(config('demo-smart-home', url).options, throwsFormatException);
    expect(
      config('atrium-school-test', 'http://10.0.2.2:9000').options,
      throwsFormatException,
    );
    expect(
      config('atrium-school-test', '$url/devices').options,
      throwsFormatException,
    );
  });

  for (final id in HomeDevice.values) {
    test('decodes the ${id.name} contract fixtures', () {
      final document = _fixture('telemetry-${id.name}');
      document['last_seen_ms'] = (document['last_seen_ms'] as int).toDouble();
      expect(decodeTelemetry(id, document)?.deviceId, id.name);
      expect(decodeTelemetry(id, null), isNull);
      document['device_id'] = 'different-device';
      expect(() => decodeTelemetry(id, document), throwsFormatException);
      final settings = _fixture('settings-${id.name}');
      expect(decodeSettings(id, settings).toJson(), settings);
    });
  }


  test('garage sensor fault stays readable without inventing occupancy', () {
    final telemetry = _fixture('telemetry-garage');
    final old = decodeTelemetry(HomeDevice.garage, telemetry)!;
    expect(old.sensors['sensor_ok'], true);
    final sensors = telemetry['sensors'] as Map<String, dynamic>;
    sensors.remove('distance_cm');
    sensors.remove('occupied');
    sensors['sensor_ok'] = false;
    final failed = decodeTelemetry(HomeDevice.garage, telemetry)!;
    expect(failed.sensors['sensor_ok'], false);
    expect(failed.sensors.containsKey('distance_cm'), false);
    expect(failed.sensors.containsKey('occupied'), false);
    sensors['distance_cm'] = 0;
    expect(() => decodeTelemetry(HomeDevice.garage, telemetry), throwsFormatException);
  });

  test('door auto-lock settings retain seconds and support both modes', () {
    final record = _fixture('settings-door');
    final initial = decodeSettings(HomeDevice.door, record);
    expect(initial.automatic, false);
    expect(initial.threshold, 15);
    final enabled = initial.copyWith(automatic: true).toJson();
    expect(enabled['auto_enabled'], true);
    expect(enabled['auto_lock_seconds'], 15);
    final restored = decodeSettings(HomeDevice.door, enabled);
    expect(restored.automatic, true);
    expect(restored.threshold, 15);
    final off = restored.copyWith(automatic: false, threshold: 30).toJson();
    expect(off['auto_enabled'], false);
    expect(off['auto_lock_seconds'], 30);
    expect(restored.copyWith(threshold: 301).validationError, isNotNull);
    expect(restored.copyWith(threshold: 4).validationError, isNotNull);
  });

  test('servo-only door uses lock state without a fictional door sensor', () {
    final telemetry = _fixture('telemetry-door');
    final unknown = decodeTelemetry(HomeDevice.door, telemetry)!;
    expect(unknown.sensors['position_verified'], false);
    expect(unknown.sensors.containsKey('door_closed'), false);
    expect(unknown.reported['lock_position'], 'unknown');
    (telemetry['reported'] as Map<String, dynamic>)['lock_position'] = 'locked';
    expect(decodeTelemetry(HomeDevice.door, telemetry)!.reported['lock_position'], 'locked');
    (telemetry['reported'] as Map<String, dynamic>)['lock_position'] = 'unlocked';
    expect(decodeTelemetry(HomeDevice.door, telemetry)!.reported['lock_position'], 'unlocked');
  });

  test('security PIR calibration is explicit and old records still decode', () {
    final telemetry = _fixture('telemetry-security');
    final sensors = telemetry['sensors'] as Map<String, dynamic>;
    sensors['sensor_ready'] = false;
    final unready = decodeTelemetry(HomeDevice.security, telemetry)!;
    expect(unready.sensors['sensor_ready'], false);
    expect(unready.sensors['motion_detected'], false);
    sensors['sensor_ready'] = 'yes';
    expect(() => decodeTelemetry(HomeDevice.security, telemetry),
        throwsFormatException);
    sensors.remove('sensor_ready');
    expect(decodeTelemetry(HomeDevice.security, telemetry)!
        .sensors['sensor_ready'], true);
  });

  test('dual lighting decodes both LDRs and reported LED states', () {
    final telemetry = _fixture('telemetry-lighting');
    final decoded = decodeTelemetry(HomeDevice.lighting, telemetry)!;
    expect(decoded.sensors['light_raw'], 450);
    expect(decoded.sensors['outdoor_light_raw'], 2500);
    expect(decoded.reported['led_on'], true);
    expect(decoded.reported['outdoor_led_on'], false);
    final settings = decodeSettings(
      HomeDevice.lighting, _fixture('settings-lighting'));
    expect(settings.outdoorAutomatic, false);
    expect(settings.outdoorThreshold, 3800);
    final old = Map<String, dynamic>.from(telemetry);
    old['sensors'] = {'light_raw': 500};
    old['reported'] = {'led_on': true};
    final legacy = decodeTelemetry(HomeDevice.lighting, old)!;
    expect(legacy.sensors.containsKey('outdoor_light_raw'), false);
    expect(legacy.reported.containsKey('outdoor_led_on'), false);
  });

  test('Shared lighting mode changes both LEDs without changing thresholds', () {
    final settings = decodeSettings(
      HomeDevice.lighting, _fixture('settings-lighting'));
    for (final automatic in [true, false]) {
      final both = settings.copyWith(
        automatic: automatic,
        outdoorAutomatic: automatic,
      );
      final json = both.toJson();
      expect(json['auto_enabled'], automatic);
      expect(json['outdoor_auto_enabled'], automatic);
      expect(json['light_threshold_raw'], settings.threshold.toInt());
      expect(json['outdoor_light_threshold_raw'], settings.outdoorThreshold.toInt());
    }
  });

  test('rejects invalid optional outdoor telemetry', () {
    final telemetry = _fixture('telemetry-lighting');
    (telemetry['sensors'] as Map<String, dynamic>)['outdoor_light_raw'] = 7000;
    expect(() => decodeTelemetry(HomeDevice.lighting, telemetry),
      throwsFormatException);
  });

  test(
    'rejects an ACK for a different command and loads the alert contract',
    () {
      final ack = _fixture('ack-light-on');
      expect(
        decodeAck(HomeDevice.lighting, ack['command_id'] as String, ack).status,
        AckStatus.completed,
      );
      expect(
        () => decodeAck(HomeDevice.lighting, 'different', ack),
        throwsFormatException,
      );
      final event = _fixture('alert-security');
      expect(decodeEvent(event['event_id'] as String, event).urgent, isTrue);
    },
  );

  testWidgets('Firebase sign-in opens home and waits for a matching ACK', (
    tester,
  ) async {
    final session = _TestSession();
    await tester.pumpWidget(
      SmartHomeApp(
        firebase: session,
        firebaseEnvironment: FirebaseEnvironment.cloud,
        runHeartbeat: false,
      ),
    );
    await tester.enterText(
      find.byType(TextFormField).first,
      'team@example.test',
    );
    await tester.enterText(find.byType(TextFormField).last, 'test-password');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.ensureVisible(signIn);
    await tester.tap(signIn);
    await tester.pumpAndSettle();

    // The quick action is intentionally disabled in automatic mode.
    await session.home!.saveSettings(
      session.home!.settingsFor(HomeDevice.lighting).copyWith(
        automatic: false,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('FIREBASE CONNECTED'), findsOneWidget);
    final button = find.text('Living off');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Living pending'), findsOneWidget);
    expect(find.text('Command acknowledged'), findsNothing);

    final sent = session.home!.submitted!;
    expect(sent.requestedBy, 'firebase-user-uid');
    expect(sent.action, 'turn_off');
    session.home!.result.complete(
      DeviceAck(
        commandId: sent.commandId,
        deviceId: sent.deviceId,
        status: AckStatus.completed,
        recordedAtMs: sent.createdAtMs + 1,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Command acknowledged'), findsOneWidget);
    expect(find.text('Living off'), findsOneWidget);
  });

  testWidgets('Enter demo stays independent of Firebase sign-in', (
    tester,
  ) async {
    final session = _TestSession();
    await tester.pumpWidget(
      SmartHomeApp(firebase: session, runHeartbeat: false),
    );
    final button = find.text('Enter demo');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Atrium Home'), findsOneWidget);
    expect(session.home, isNull);
  });
}

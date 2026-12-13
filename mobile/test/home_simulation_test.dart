import 'package:ai_smart_home/core/state/home_controller.dart';
import 'package:ai_smart_home/data/mock_repositories/lighting_automation.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_people_repository.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_scenario.dart';
import 'package:ai_smart_home/data/models/device_command.dart';
import 'package:ai_smart_home/data/models/home_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late DateTime now;
  late MockDeviceRepository repo;
  late HomeController state;

  setUp(() {
    now = DateTime.utc(2026, 12, 3, 21);
    repo = MockDeviceRepository(clock: () => now, responseDelay: Duration.zero);
    state = HomeController(
      repo,
      repo,
      repo,
      MockPeopleRepository(),
      clock: () => now,
    );
  });

  tearDown(() {
    state.dispose();
    repo.dispose();
  });

  Future<void> update() => Future<void>.delayed(Duration.zero);

  test(
    'fan uses hysteresis and rejects manual commands in automatic mode',
    () async {
      await update();
      repo.simulateTemperature(30);
      repo.simulateTemperature(29);
      await update();
      expect(state.device(HomeDevice.climate)!.reported['fan_on'], isTrue);
      await state.send(HomeDevice.climate, 'turn_off');
      expect(state.command(HomeDevice.climate)!.delivery, Delivery.rejected);
      expect(state.device(HomeDevice.climate)!.reported['fan_on'], isTrue);
      repo.simulateTemperature(28);
      await update();
      expect(state.device(HomeDevice.climate)!.reported['fan_on'], isFalse);
      await state.save(
        repo.settingsFor(HomeDevice.climate).copyWith(automatic: false),
      );
      await state.send(HomeDevice.climate, 'turn_on');
      await update();
      expect(state.device(HomeDevice.climate)!.reported['fan_on'], isTrue);
      expect(repo.history.last.temperature, 28);
    },
  );

  test(
    'Cairo schedule crosses midnight, holds an override and restores on an edge',
    () async {
      await update();
      const id = HomeDevice.lighting;
      await state.save(
        repo
            .settingsFor(id)
            .copyWith(
              automatic: false,
              schedule: const LightingSchedule(
                enabled: true,
                on: 1320,
                off: 360,
              ),
            ),
      );
      await update();
      expect(state.device(id)!.reported['led_on'], isTrue);
      await state.send(id, 'turn_off');
      repo.simulateLight(50);
      now = DateTime.utc(2026, 12, 4, 2);
      repo.tick();
      await update();
      expect(state.device(id)!.reported['led_on'], isFalse);
      now = DateTime.utc(2026, 12, 4, 20);
      repo.tick();
      await update();
      expect(
        state.device(id)!.reported['led_on'],
        isFalse,
        reason: 'Skipped edges are not replayed',
      );
      now = DateTime.utc(2026, 12, 5, 4);
      repo.tick();
      now = DateTime.utc(2026, 12, 5, 20);
      repo.tick();
      await update();
      expect(state.device(id)!.reported['led_on'], isTrue);
    },
  );

  test('Cairo daylight saving changes at the documented UTC boundaries', () {
    expect(cairoWallTime(DateTime.utc(2026, 4, 23, 21, 59)).hour, 23);
    expect(cairoWallTime(DateTime.utc(2026, 4, 23, 22)).hour, 1);
    expect(cairoWallTime(DateTime.utc(2026, 10, 29, 20, 59)).hour, 23);
    expect(cairoWallTime(DateTime.utc(2026, 10, 29, 21)).hour, 23);
  });

  test(
    'an open door cancels auto-lock until the reed switch reports closed',
    () async {
      await update();
      await state.send(HomeDevice.door, 'unlock');
      repo.simulateDoor(false);
      now = now.add(const Duration(seconds: 20));
      repo.tick();
      await update();
      expect(
        state.device(HomeDevice.door)!.reported['lock_position'],
        'unlocked',
      );
      expect(state.device(HomeDevice.door)!.sensors['door_closed'], false);
      repo.simulateDoor(true);
      now = now.add(const Duration(seconds: 15));
      repo.tick();
      await update();
      expect(
        state.device(HomeDevice.door)!.reported['lock_position'],
        'locked',
      );
      expect(repo.events.first.title, 'Door auto-locked');
    },
  );

  test(
    'connection is derived from heartbeat and syncs after reconnect',
    () async {
      await update();
      expect(state.onlineCount, 5);
      repo.setConnected(HomeDevice.security, false);
      await update();
      expect(state.onlineCount, 4);
      expect(state.device(HomeDevice.security)!.onlineAt(now), false);
      expect(repo.events.first.title, 'Smart Security offline');
      repo.setConnected(HomeDevice.security, true);
      await update();
      expect(state.onlineCount, 5);
    },
  );

  test('disarmed motion is recorded without turning on the buzzer', () async {
    await update();
    await state.send(HomeDevice.security, 'disarm');
    repo.simulateMotion(true);
    await update();
    expect(state.device(HomeDevice.security)!.reported['alarm_on'], false);
    expect(repo.events.first.title, 'Motion detected');
    expect(repo.events.first.urgent, false);
  });

  test(
    'failed and rejected lighting actions retain reported outputs',
    () async {
      await update();
      const id = HomeDevice.lighting;
      await state.save(repo.settingsFor(id).copyWith(automatic: false));
      repo.scenario = MockScenario.failed;
      await state.send(id, 'turn_off');
      expect(state.command(id)!.delivery, Delivery.failed);
      repo.scenario = MockScenario.rejected;
      await state.send(id, 'turn_off');
      expect(state.command(id)!.delivery, Delivery.rejected);
      expect(state.device(id)!.reported['led_on'], true);
      expect(state.errors(id), hasLength(2));
    },
  );

  testWidgets('missing ACK expires without publishing a state change', (
    tester,
  ) async {
    const id = HomeDevice.lighting;
    await tester.pump();
    await state.save(repo.settingsFor(id).copyWith(automatic: false));
    repo.scenario = MockScenario.noAck;
    final request = state.send(id, 'turn_off');
    expect(state.command(id)!.delivery, Delivery.pending);
    await tester.pump(const Duration(seconds: 10));
    await request;
    expect(state.command(id)!.delivery, Delivery.timeout);
    expect(state.device(id)!.reported['led_on'], true);
  });

  test('Living and Outdoor manual commands affect only their own LEDs',
      () async {
    await update();
    const id = HomeDevice.lighting;
    await state.save(repo.settingsFor(id).copyWith(
      automatic: false,
      outdoorAutomatic: false,
    ));

    expect(state.device(id)!.reported['led_on'], isTrue);
    expect(state.device(id)!.reported['outdoor_led_on'], isFalse);

    await state.send(id, 'turn_on_outdoor');
    await update(); // Wait for the telemetry stream to reach HomeController.
    expect(state.command(id)!.delivery, Delivery.acknowledged);
    expect(repo.events.first.title, 'Smart Lighting output on');
    expect(state.device(id)!.reported['led_on'], isTrue);
    expect(state.device(id)!.reported['outdoor_led_on'], isTrue);

    await state.send(id, 'turn_off');
    await update();
    expect(state.command(id)!.delivery, Delivery.acknowledged);
    expect(state.device(id)!.reported['led_on'], isFalse);
    expect(state.device(id)!.reported['outdoor_led_on'], isTrue);

    await state.send(id, 'turn_off_outdoor');
    await update();
    expect(state.command(id)!.delivery, Delivery.acknowledged);
    expect(state.device(id)!.reported['led_on'], isFalse);
    expect(state.device(id)!.reported['outdoor_led_on'], isFalse);
  });

  test('offline transition blocks a command that was already queued', () async {
    final request = DeviceCommand(
      commandId: 'demo_queued_offline',
      deviceId: 'lighting',
      action: 'turn_off',
      requestedBy: 'demo-user',
      createdAtMs: now.millisecondsSinceEpoch,
      expiresAtMs: now.add(const Duration(seconds: 10)).millisecondsSinceEpoch,
    );
    final ack = repo.submit(request);
    repo.setConnected(HomeDevice.lighting, false);
    expect((await ack)!.status, AckStatus.rejected);
    expect(
      (await repo.watchDevices().first)
          .singleWhere((d) => d.deviceId == 'lighting')
          .reported['led_on'],
      true,
    );
  });
}

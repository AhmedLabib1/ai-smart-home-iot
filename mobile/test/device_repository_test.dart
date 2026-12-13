import 'package:ai_smart_home/data/mock_repositories/mock_device_repository.dart';
import 'package:ai_smart_home/data/mock_repositories/mock_scenario.dart';
import 'package:ai_smart_home/data/models/device_command.dart';
import 'package:ai_smart_home/data/models/device_telemetry.dart';
import 'package:flutter_test/flutter_test.dart';

DeviceCommand command({
  String id = 'demo_cmd_001',
  String action = 'turn_off',
  String deviceId = 'garage',
  bool expired = false,
}) {
  final now = DateTime.now().millisecondsSinceEpoch;
  return DeviceCommand(
    commandId: id,
    deviceId: deviceId,
    action: action,
    requestedBy: 'demo-user',
    createdAtMs: now - 100,
    expiresAtMs: expired ? now - 1 : now + 10000,
  );
}

DeviceTelemetry garage(List<DeviceTelemetry> devices) =>
    devices.singleWhere((device) => device.deviceId == 'garage');

void main() {
  late MockDeviceRepository repository;
  setUp(() => repository = MockDeviceRepository(responseDelay: Duration.zero));
  tearDown(() => repository.dispose());

  test('all five sample device IDs and original garage readings', () async {
    final devices = await repository.watchDevices().first;
    expect(devices.map((device) => device.deviceId).toSet(), {
      'door',
      'garage',
      'lighting',
      'climate',
      'security',
    });
    expect(garage(devices).version, '1.0');
    expect(garage(devices).sensors['distance_cm'], 15.4);
    expect(garage(devices).sensors['occupied'], true);
    expect(garage(devices).reported['indicator_on'], true);
  });

  test(
    'successful simulated ACK matches and changes only reported LED',
    () async {
      repository.setGarageAutoEnabled(false);
      final request = command();
      final before = await repository.watchDevices().first;
      final readings = repository.watchDevices().take(2).toList();
      final ack = await repository.submit(request);
      expect(ack!.matches(request), isTrue);
      expect(ack.status, AckStatus.completed);
      final after = (await readings).last;
      expect(garage(after).reported['indicator_on'], false);
      expect(garage(after).sensors, garage(before).sensors);
      expect(garage(after).lastSeenMs, garage(before).lastSeenMs);
      expect(
        after.where((item) => item.deviceId != 'garage'),
        orderedEquals(before.where((item) => item.deviceId != 'garage')),
      );
      expect(request.toJson()['status'], 'pending');
      expect(ack.toJson()['status'], 'completed');
      expect(ack.toJson()['error_code'], isNull);
    },
  );

  test('failed and rejected scenarios never change reported state', () async {
    repository.setGarageAutoEnabled(false);
    repository.scenario = MockScenario.failed;
    expect((await repository.submit(command()))!.status, AckStatus.failed);
    repository.scenario = MockScenario.rejected;
    expect(
      (await repository.submit(command(id: 'demo_cmd_002')))!.status,
      AckStatus.rejected,
    );
    expect(
      garage(await repository.watchDevices().first).reported['indicator_on'],
      true,
    );
  });

  test(
    'wrong device, wrong action, expired and duplicate commands rejected',
    () async {
      repository.setGarageAutoEnabled(false);
      expect(
        (await repository.submit(command(deviceId: 'unknown')))!.status,
        AckStatus.rejected,
      );
      expect(
        (await repository.submit(command(action: 'unlock')))!.status,
        AckStatus.rejected,
      );
      expect(
        (await repository.submit(
          command(id: 'demo_expired', expired: true),
        ))!.errorCode,
        'expired_command',
      );
      final request = command(action: 'turn_on');
      expect((await repository.submit(request))!.status, AckStatus.completed);
      expect(
        (await repository.submit(request))!.errorCode,
        'duplicate_command',
      );
      expect(
        garage(await repository.watchDevices().first).reported['indicator_on'],
        true,
      );
    },
  );
  test('garage starts in automatic mode with the contract settings', () {
    expect(repository.garageSettings.toJson(), {
      'version': '1.0',
      'device_id': 'garage',
      'auto_enabled': true,
      'garage_distance_threshold_cm': 30,
    });
  });

  test(
    'automatic mode follows occupancy and only changes garage telemetry',
    () async {
      final before = await repository.watchDevices().first;
      repository.simulateGarageDistance(65.0);
      final after = await repository.watchDevices().first;
      expect(garage(after).sensors['distance_cm'], 65.0);
      expect(garage(after).sensors['occupied'], false);
      expect(garage(after).reported['indicator_on'], false);
      expect(
        after.where((item) => item.deviceId != 'garage'),
        orderedEquals(before.where((item) => item.deviceId != 'garage')),
      );
      repository.simulateGarageDistance(30.0);
      final atThreshold = garage(await repository.watchDevices().first);
      expect(atThreshold.sensors['occupied'], true);
      expect(atThreshold.reported['indicator_on'], true);
    },
  );

  test('auto mode rejects manual commands without changing the LED', () async {
    final ack = await repository.submit(command());
    expect(ack!.status, AckStatus.rejected);
    expect(ack.errorCode, 'garage_auto_mode');
    expect(
      garage(await repository.watchDevices().first).reported['indicator_on'],
      true,
    );
  });

  test(
    'manual mode preserves LED independently of sensor and auto restores it',
    () async {
      repository.setGarageAutoEnabled(false);
      expect(repository.garageSettings.autoEnabled, false);
      expect(
        garage(await repository.watchDevices().first).reported['indicator_on'],
        true,
      );
      repository.simulateGarageDistance(65.0);
      final empty = garage(await repository.watchDevices().first);
      expect(empty.sensors['occupied'], false);
      expect(empty.reported['indicator_on'], true);
      repository.setGarageAutoEnabled(true);
      final restored = garage(await repository.watchDevices().first);
      expect(restored.sensors['occupied'], false);
      expect(restored.reported['indicator_on'], false);
      repository.simulateGarageDistance(15.4);
      expect(
        garage(await repository.watchDevices().first).reported['indicator_on'],
        true,
      );
    },
  );

  test('manual command pending during a mode change is rejected', () async {
    repository.setGarageAutoEnabled(false);
    final pending = repository.submit(command());
    repository.setGarageAutoEnabled(true);
    repository.setGarageAutoEnabled(false);
    final ack = await pending;
    expect(ack!.status, AckStatus.rejected);
    expect(ack.errorCode, 'garage_mode_changed');
    expect(
      garage(await repository.watchDevices().first).reported['indicator_on'],
      true,
    );
  });

  test('invalid demo sensor values cannot change telemetry', () async {
    for (final distance in [-1.0, 401.0, double.nan, double.infinity]) {
      expect(
        () => repository.simulateGarageDistance(distance),
        throwsArgumentError,
      );
    }
    expect(
      garage(await repository.watchDevices().first).sensors['distance_cm'],
      15.4,
    );
  });
}

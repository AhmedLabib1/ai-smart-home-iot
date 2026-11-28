import 'dart:async';
import 'dart:convert';

import '../models/device_command.dart';
import '../models/device_telemetry.dart';
import '../models/garage_settings.dart';
import '../services/command_repository.dart';
import '../services/device_repository.dart';
import 'garage_demo_controls.dart';
import 'mock_scenario.dart';

/// In-memory simulator seeded with contracts/examples/telemetry-*.json.
/// Fixture timestamps are not live heartbeats. No network or hardware I/O.
class MockDeviceRepository
    implements DeviceRepository, CommandRepository, GarageDemoControls {
  MockDeviceRepository({
    this.responseDelay = const Duration(milliseconds: 700),
  });

  final Duration responseDelay;
  final _updates = StreamController<List<DeviceTelemetry>>.broadcast();
  final _seen = <String>{};
  List<DeviceTelemetry> _devices = List.unmodifiable(
    (jsonDecode(_fixtures) as List<dynamic>).map(
      (row) => DeviceTelemetry.fromJson(row as Map<String, dynamic>),
    ),
  );
  MockScenario scenario = MockScenario.completed;
  bool _disposed = false;
  GarageSettings _garageSettings = const GarageSettings();
  int _modeGeneration = 0;

  @override
  GarageSettings get garageSettings => _garageSettings;

  DeviceTelemetry get _garage =>
      _devices.singleWhere((device) => device.deviceId == 'garage');

  void _publishGarage({required double distanceCm, required bool indicatorOn}) {
    final occupied = distanceCm <= _garageSettings.distanceThresholdCm;
    _devices = List.unmodifiable(
      _devices.map((device) {
        if (device.deviceId != 'garage') return device;
        return DeviceTelemetry.fromJson({
          'version': device.version,
          'device_id': device.deviceId,
          'last_seen_ms': device.lastSeenMs,
          'sensors': {
            ...device.sensors,
            'distance_cm': distanceCm,
            'occupied': occupied,
          },
          'reported': {...device.reported, 'indicator_on': indicatorOn},
          'firmware_version': device.firmwareVersion,
        });
      }),
    );
    _updates.add(_devices);
  }

  void _ensureOpen() {
    if (_disposed) throw StateError('Mock repository closed');
  }

  @override
  void setGarageAutoEnabled(bool enabled) {
    _ensureOpen();
    if (enabled == _garageSettings.autoEnabled) return;
    _garageSettings = _garageSettings.withAutoEnabled(enabled);
    _modeGeneration++;
    final garage = _garage;
    final distance = (garage.sensors['distance_cm'] as num).toDouble();
    // Entering manual mode preserves the actual last reported LED state.
    // Returning to auto mode immediately reconciles it with occupancy.
    _publishGarage(
      distanceCm: distance,
      indicatorOn: enabled
          ? distance <= _garageSettings.distanceThresholdCm
          : garage.reported['indicator_on'] == true,
    );
  }

  @override
  void simulateGarageDistance(double distanceCm) {
    _ensureOpen();
    if (!distanceCm.isFinite || distanceCm < 0 || distanceCm > 400) {
      throw ArgumentError.value(distanceCm, 'distanceCm', 'Expected 0–400 cm');
    }
    _publishGarage(
      distanceCm: distanceCm,
      indicatorOn: _garageSettings.autoEnabled
          ? distanceCm <= _garageSettings.distanceThresholdCm
          : _garage.reported['indicator_on'] == true,
    );
  }

  @override
  Stream<List<DeviceTelemetry>> watchDevices() => Stream.multi((controller) {
    if (_disposed) {
      controller.close();
      return;
    }
    final subscription = _updates.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
    controller.add(_devices);
  });

  DeviceAck _ack(DeviceCommand command, AckStatus status, [String? error]) =>
      DeviceAck(
        commandId: command.commandId,
        deviceId: command.deviceId,
        status: status,
        recordedAtMs: DateTime.now().millisecondsSinceEpoch,
        errorCode: error,
      );

  @override
  Future<DeviceAck?> submit(DeviceCommand command) async {
    if (_disposed) throw StateError('Mock repository closed');
    final now = DateTime.now().millisecondsSinceEpoch;
    if (command.deviceId != 'garage' ||
        !{'turn_on', 'turn_off'}.contains(command.action) ||
        command.source != 'manual' ||
        command.requestedBy != 'demo-user' ||
        !RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(command.commandId)) {
      return _ack(command, AckStatus.rejected, 'unsupported_demo_command');
    }
    if (!_seen.add(command.commandId)) {
      return _ack(command, AckStatus.rejected, 'duplicate_command');
    }
    if (command.expiresAtMs <= now ||
        command.expiresAtMs <= command.createdAtMs) {
      return _ack(command, AckStatus.rejected, 'expired_command');
    }
    if (_garageSettings.autoEnabled) {
      return _ack(command, AckStatus.rejected, 'garage_auto_mode');
    }
    final modeGeneration = _modeGeneration;
    final selected = scenario;
    if (selected == MockScenario.noAck) {
      await Future<void>.delayed(
        Duration(milliseconds: command.expiresAtMs - now),
      );
      return null;
    }
    await Future<void>.delayed(responseDelay);
    if (_disposed) return null;
    if (DateTime.now().millisecondsSinceEpoch >= command.expiresAtMs) {
      return _ack(command, AckStatus.rejected, 'expired_command');
    }
    // Reject an old manual request if the mode changed while it was pending.
    if (_garageSettings.autoEnabled || modeGeneration != _modeGeneration) {
      return _ack(command, AckStatus.rejected, 'garage_mode_changed');
    }
    if (selected == MockScenario.failed) {
      return _ack(command, AckStatus.failed, 'mock_failure');
    }
    if (selected == MockScenario.rejected) {
      return _ack(command, AckStatus.rejected, 'mock_rejected');
    }
    _publishGarage(
      distanceCm: (_garage.sensors['distance_cm'] as num).toDouble(),
      indicatorOn: command.action == 'turn_on',
    );
    return _ack(command, AckStatus.completed);
  }

  void dispose() {
    _disposed = true;
    unawaited(_updates.close());
  }
}

const _fixtures = r'''
[
  {
    "version": "1.0",
    "device_id": "door",
    "last_seen_ms": 1795219200000,
    "sensors": {
      "door_closed": true
    },
    "reported": {
      "lock_position": "locked"
    },
    "firmware_version": "0.1.0"
  },
  {
    "version": "1.0",
    "device_id": "garage",
    "last_seen_ms": 1795219200000,
    "sensors": {
      "distance_cm": 15.4,
      "occupied": true
    },
    "reported": {
      "indicator_on": true
    },
    "firmware_version": "0.1.0"
  },
  {
    "version": "1.0",
    "device_id": "lighting",
    "last_seen_ms": 1795219200000,
    "sensors": {
      "light_raw": 450
    },
    "reported": {
      "led_on": true
    },
    "firmware_version": "0.1.0"
  },
  {
    "version": "1.0",
    "device_id": "climate",
    "last_seen_ms": 1795219200000,
    "sensors": {
      "temperature_c": 29.2,
      "humidity_pct": 54.5
    },
    "reported": {
      "fan_on": false
    },
    "firmware_version": "0.1.0"
  },
  {
    "version": "1.0",
    "device_id": "security",
    "last_seen_ms": 1795219200000,
    "sensors": {
      "motion_detected": false
    },
    "reported": {
      "armed": true,
      "alarm_on": false
    },
    "firmware_version": "0.1.0"
  }
]
''';

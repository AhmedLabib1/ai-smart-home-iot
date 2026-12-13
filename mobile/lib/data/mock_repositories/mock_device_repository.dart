import 'dart:async';
import 'dart:math';

import '../models/device_command.dart';
import '../models/device_telemetry.dart';
import '../models/garage_settings.dart';
import '../models/home_models.dart';
import '../services/command_repository.dart';
import '../services/device_repository.dart';
import '../services/home_repository.dart';
import 'garage_demo_controls.dart';
import 'lighting_automation.dart';
import 'mock_scenario.dart';

class MockDeviceRepository
    implements
        DeviceRepository,
        CommandRepository,
        HomeRepository,
        GarageDemoControls {
  MockDeviceRepository({
    this.responseDelay = const Duration(milliseconds: 700),
    DateTime Function()? clock,
  }) : clock = clock ?? DateTime.now {
    reset();
  }

  final Duration responseDelay;
  final DateTime Function() clock;
  final _updates = StreamController<List<DeviceTelemetry>>.broadcast();
  final _homeUpdates = StreamController<void>.broadcast();
  final _devices = <HomeDevice, DeviceTelemetry>{};
  final _settings = <HomeDevice, AutomationSettings>{};
  final _events = <HomeEvent>[];
  final _history = <ClimateSample>[];
  final _seen = <String>{};
  final _inFlight = <HomeDevice, String>{};
  final _disconnected = <HomeDevice>{};
  final _policyRevision = <HomeDevice, int>{};
  final _lighting = LightingAutomation();
  Timer? _ticker;
  DateTime? _autoLockAt;
  bool _disposed = false;
  int _generation = 0;
  int _sequence = 0;
  MockScenario scenario = MockScenario.completed;

  void start() =>
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());

  void reset() {
    _generation++;
    scenario = MockScenario.completed;
    _autoLockAt = null;
    _inFlight.clear();
    _disconnected.clear();
    _policyRevision.clear();
    _settings
      ..clear()
      ..addAll({
        for (final device in HomeDevice.values)
          device: AutomationSettings.defaults(device),
      });
    final now = clock();
    for (final device in HomeDevice.values) {
      final (sensors, reported) = switch (device) {
        HomeDevice.door => ({'door_closed': true}, {'lock_position': 'locked'}),
        HomeDevice.garage => (
          {'distance_cm': 15.4, 'occupied': true},
          {'indicator_on': true},
        ),
        HomeDevice.lighting => (
          {'light_raw': 280, 'outdoor_light_raw': 3000},
          {'led_on': true, 'outdoor_led_on': false},
        ),
        HomeDevice.climate => (
          {'temperature_c': 29.2, 'humidity_pct': 54.5},
          {'fan_on': false},
        ),
        HomeDevice.security => (
          {'motion_detected': false},
          {'armed': true, 'alarm_on': false},
        ),
      };
      _devices[device] = DeviceTelemetry(
        deviceId: device.name,
        lastSeenMs: now.millisecondsSinceEpoch,
        sensors: sensors,
        reported: reported,
        firmwareVersion: '0.1.0',
      );
    }
    _lighting.settingsChanged();
    _evaluate(HomeDevice.lighting);
    _history.clear();
    for (var hour = 720; hour > 0; hour--) {
      final cycle = sin(hour * pi / 12);
      _history.add(
        ClimateSample(
          now.subtract(Duration(hours: hour)),
          27.6 + 2.2 * cycle + .6 * cos(hour * 1.7),
          57 - 5 * cycle + 2 * cos(hour * .9),
        ),
      );
    }
    _sample();
    _events.clear();
    _log(
      HomeDevice.lighting,
      EventCategory.devices,
      'Lighting reconnected',
      'A fresh heartbeat restored the connection.',
      at: now.subtract(const Duration(hours: 1)),
    );
    _log(
      HomeDevice.garage,
      EventCategory.activity,
      'Car arrived',
      'The ultrasonic sensor detected a vehicle in the parking bay.',
      at: now.subtract(const Duration(minutes: 25)),
    );
    _log(
      HomeDevice.door,
      EventCategory.access,
      'Front door locked',
      'The demo servo reported the locked position.',
      at: now.subtract(const Duration(minutes: 12)),
    );
    _log(
      HomeDevice.security,
      EventCategory.security,
      'Security armed',
      'Motion monitoring is enabled for the whole home.',
      at: now.subtract(const Duration(minutes: 4)),
    );
    _publish();
  }

  List<DeviceTelemetry> get _snapshot => List.unmodifiable(_devices.values);
  DeviceTelemetry _device(HomeDevice id) => _devices[id]!;
  @override
  AutomationSettings settingsFor(HomeDevice device) => _settings[device]!;
  @override
  List<HomeEvent> get events => List.unmodifiable(_events);
  @override
  List<ClimateSample> get history => List.unmodifiable(_history);

  void _publish() {
    if (_disposed) return;
    _updates.add(_snapshot);
    _homeUpdates.add(null);
  }

  @override
  Stream<void> watchHome() => _homeUpdates.stream;

  @override
  Stream<List<DeviceTelemetry>> watchDevices() => Stream.multi((controller) {
    if (_disposed) {
      controller.close();
      return;
    }
    final sub = _updates.stream.listen(
      controller.add,
      onDone: controller.close,
    );
    controller.onCancel = sub.cancel;
    controller.add(_snapshot);
  });

  void _update(
    HomeDevice id, {
    Map<String, Object?> sensors = const {},
    Map<String, Object?> reported = const {},
    DateTime? heartbeat,
  }) {
    final device = _device(id);
    _devices[id] = DeviceTelemetry(
      deviceId: device.deviceId,
      lastSeenMs: heartbeat?.millisecondsSinceEpoch ?? device.lastSeenMs,
      sensors: {...device.sensors, ...sensors},
      reported: {...device.reported, ...reported},
      firmwareVersion: device.firmwareVersion,
    );
  }

  void _log(
    HomeDevice id,
    EventCategory category,
    String title,
    String details, {
    bool urgent = false,
    DateTime? at,
  }) {
    _events.insert(
      0,
      HomeEvent(
        'demo_event_${++_sequence}',
        id,
        category,
        title,
        details,
        at ?? clock(),
        urgent: urgent,
      ),
    );
    if (_events.length > 200) _events.removeLast();
  }

  void _sample() {
    final sensor = _device(HomeDevice.climate).sensors;
    _history.add(
      ClimateSample(
        clock(),
        (sensor['temperature_c'] as num).toDouble(),
        (sensor['humidity_pct'] as num).toDouble(),
      ),
    );
    final cutoff = clock().subtract(const Duration(days: 30));
    _history.removeWhere((sample) => sample.time.isBefore(cutoff));
    if (_history.length > 45000) _history.removeAt(0);
  }

  void _restartAutoLock() {
    final settings = settingsFor(HomeDevice.door);
    final door = _device(HomeDevice.door);
    _autoLockAt =
        settings.automatic &&
            door.sensors['door_closed'] == true &&
            door.reported['lock_position'] == 'unlocked'
        ? clock().add(Duration(seconds: settings.threshold.toInt()))
        : null;
  }

  void tick() {
    final now = clock();
    final lockAt = _autoLockAt;
    if (lockAt != null &&
        !now.isBefore(lockAt) &&
        !_disconnected.contains(HomeDevice.door)) {
      _autoLockAt = null;
      _update(HomeDevice.door, reported: {'lock_position': 'locked'});
      _log(
        HomeDevice.door,
        EventCategory.access,
        'Door auto-locked',
        'The door was closed when the auto-lock delay elapsed.',
      );
    }
    // Lighting's local scheduler continues when disconnected. Its updated
    // actuator is exposed only after the next heartbeat on reconnect.
    if (_disconnected.contains(HomeDevice.lighting)) {
      _offlineLighting = _lighting.step(
        settingsFor(HomeDevice.lighting),
        _device(HomeDevice.lighting).sensors['light_raw'] as int,
        _offlineLighting!,
        now,
      );
    } else {
      _evaluate(HomeDevice.lighting);
    }
    for (final device in HomeDevice.values.where(
      (device) => !_disconnected.contains(device),
    )) {
      _update(device, heartbeat: now);
    }
    if (!_disconnected.contains(HomeDevice.climate) &&
        now.difference(_history.last.time) >= const Duration(minutes: 1)) {
      _sample();
    }
    _publish();
  }

  bool? _offlineLighting;

  void setConnected(HomeDevice id, bool connected) {
    if (connected == !_disconnected.contains(id)) return;
    _changePolicy(id);
    if (connected) {
      _disconnected.remove(id);
      _update(
        id,
        heartbeat: clock(),
        reported: id == HomeDevice.lighting
            ? {'led_on': _offlineLighting}
            : const {},
      );
      _log(
        id,
        EventCategory.devices,
        '${id.label} reconnected',
        'A fresh heartbeat restored the connection.',
      );
      tick();
    } else {
      if (id == HomeDevice.lighting) {
        _offlineLighting = _device(id).reported['led_on'] as bool;
      }
      _disconnected.add(id);
      _update(id, heartbeat: clock().subtract(const Duration(seconds: 13)));
      _log(
        id,
        EventCategory.devices,
        '${id.label} offline',
        'The simulated heartbeat is older than 12 seconds.',
        urgent: true,
      );
      _publish();
    }
  }

  void _changePolicy(HomeDevice id) =>
      _policyRevision.update(id, (value) => value + 1, ifAbsent: () => 1);

  @override
  Future<void> saveSettings(AutomationSettings settings) async =>
      _applySettings(settings);

  void _applySettings(AutomationSettings settings) {
    final problem = settings.validationError;
    if (problem != null) throw FormatException(problem);
    final id = settings.device;
    if (_disconnected.contains(id)) throw StateError('Device offline');
    if (_settings[id]!.automatic != settings.automatic ||
        (id == HomeDevice.lighting &&
            _settings[id]!.outdoorAutomatic != settings.outdoorAutomatic)) {
      _changePolicy(id);
    }
    _settings[id] = settings;
    if (id == HomeDevice.lighting) _lighting.settingsChanged();
    if (id == HomeDevice.door) _restartAutoLock();
    _evaluate(id);
    _publish();
  }

  void _evaluate(HomeDevice id) {
    final settings = settingsFor(id);
    final device = _device(id);
    switch (id) {
      case HomeDevice.garage:
        final occupied =
            (device.sensors['distance_cm'] as num) <= settings.threshold;
        _update(
          id,
          sensors: {'occupied': occupied},
          reported: {if (settings.automatic) 'indicator_on': occupied},
        );
      case HomeDevice.climate:
        if (!settings.automatic) return;
        final temperature = device.sensors['temperature_c'] as num;
        if (temperature >= settings.threshold ||
            temperature <= settings.offThreshold) {
          _update(id, reported: {'fan_on': temperature >= settings.threshold});
        }
      case HomeDevice.lighting:
        final previous = device.reported['led_on'] as bool;
        final next = _lighting.step(
          settings,
          device.sensors['light_raw'] as int,
          previous,
          clock(),
        );
        final outdoorPrevious = device.reported['outdoor_led_on'] == true;
        final outdoorRaw = device.sensors['outdoor_light_raw'] as int;
        final outdoorNext = !settings.outdoorAutomatic
            ? outdoorPrevious
            : outdoorRaw >= settings.outdoorThreshold
                ? true
                : outdoorRaw <= settings.outdoorThreshold - 200
                    ? false
                    : outdoorPrevious;
        if (previous != next || outdoorPrevious != outdoorNext) {
          _update(id, reported: {
            'led_on': next,
            'outdoor_led_on': outdoorNext,
          });
        }
      case HomeDevice.door:
      case HomeDevice.security:
        break;
    }
  }

  @override
  GarageSettings get garageSettings => GarageSettings(
    autoEnabled: settingsFor(HomeDevice.garage).automatic,
    distanceThresholdCm: settingsFor(HomeDevice.garage).threshold,
  );

  @override
  void setGarageAutoEnabled(bool enabled) {
    if (enabled == garageSettings.autoEnabled) return;
    _applySettings(settingsFor(HomeDevice.garage).copyWith(automatic: enabled));
  }

  @override
  void simulateGarageDistance(double distanceCm) {
    if (!distanceCm.isFinite || distanceCm < 0 || distanceCm > 400) {
      throw ArgumentError.value(distanceCm, 'distanceCm', 'Expected 0–400 cm');
    }
    const id = HomeDevice.garage;
    if (_disconnected.contains(id)) return;
    final wasOccupied = _device(id).sensors['occupied'];
    _update(id, sensors: {'distance_cm': distanceCm});
    _evaluate(id);
    final occupied = _device(id).sensors['occupied'] == true;
    if (wasOccupied != occupied) {
      _log(
        id,
        EventCategory.activity,
        occupied ? 'Car arrived' : 'Car left',
        'Parking distance is ${distanceCm.toStringAsFixed(1)} cm.',
      );
    }
    _publish();
  }

  void simulateTemperature(double temperature) {
    if (!temperature.isFinite || temperature < -10 || temperature > 80) {
      throw ArgumentError.value(temperature);
    }
    const id = HomeDevice.climate;
    if (_disconnected.contains(id)) return;
    final before = _device(id).reported['fan_on'];
    final humidity = (54.5 - (temperature - 29.2) * 1.8).clamp(0.0, 100.0);
    _update(
      id,
      sensors: {'temperature_c': temperature, 'humidity_pct': humidity},
    );
    _evaluate(id);
    _sample();
    final fanOn = _device(id).reported['fan_on'] == true;
    if (fanOn != before) {
      _log(
        id,
        EventCategory.activity,
        fanOn ? 'Automatic fan on' : 'Automatic fan off',
        'The indoor temperature reached ${temperature.toStringAsFixed(1)} °C.',
      );
    }
    _publish();
  }

  void simulateLight(int raw) {
    if (raw < 0 || raw > 4095) throw ArgumentError.value(raw);
    const id = HomeDevice.lighting;
    if (_disconnected.contains(id)) return;
    _update(id, sensors: {'light_raw': raw});
    _evaluate(id);
    _publish();
  }

  void simulateDoor(bool closed) {
    const id = HomeDevice.door;
    if (_disconnected.contains(id) ||
        _device(id).sensors['door_closed'] == closed) {
      return;
    }
    _update(id, sensors: {'door_closed': closed});
    _restartAutoLock();
    _log(
      id,
      EventCategory.access,
      closed ? 'Front door closed' : 'Front door opened',
      'The reed switch reported the physical door position.',
    );
    _publish();
  }

  void simulateMotion(bool active) {
    const id = HomeDevice.security;
    final device = _device(id);
    if (_disconnected.contains(id) ||
        device.sensors['motion_detected'] == active) {
      return;
    }
    final trigger = active && device.reported['armed'] == true;
    _update(
      id,
      sensors: {'motion_detected': active},
      reported: {if (trigger) 'alarm_on': true},
    );
    if (active) {
      _log(
        id,
        EventCategory.security,
        trigger ? 'Motion while armed' : 'Motion detected',
        trigger
            ? 'The PIR sensor triggered the buzzer.'
            : 'Motion detected while the security system was disarmed.',
        urgent: trigger,
      );
    }
    _publish();
  }

  DeviceAck _ack(DeviceCommand command, AckStatus status, [String? code]) =>
      DeviceAck(
        commandId: command.commandId,
        deviceId: command.deviceId,
        status: status,
        recordedAtMs: clock().millisecondsSinceEpoch,
        errorCode: code,
      );

  String? _manualBlock(HomeDevice id, [String action = '']) {
    if (_disconnected.contains(id)) return 'device_offline';
    if (settingsFor(id).automatic) {
      if (id == HomeDevice.garage) return 'garage_auto_mode';
      if (id == HomeDevice.climate) return 'AUTO_MODE_ENABLED';
      if (id == HomeDevice.lighting && !action.endsWith('_outdoor')) {
        return 'AUTO_MODE_ENABLED';
      }
    }
    if (id == HomeDevice.lighting &&
        action.endsWith('_outdoor') &&
        settingsFor(id).outdoorAutomatic) {
      return 'AUTO_MODE_ENABLED';
    }
    return null;
  }

  @override
  Future<DeviceAck?> submit(DeviceCommand command) async {
    if (_disposed) throw StateError('Mock repository closed');
    final id = HomeDevice.values.asNameMap()[command.deviceId];
    if (id == null ||
        !id.actions.contains(command.action) ||
        command.source != 'manual' ||
        command.requestedBy != 'demo-user' ||
        !RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(command.commandId)) {
      return _ack(command, AckStatus.rejected, 'unsupported_demo_command');
    }
    if (!_seen.add(command.commandId)) {
      return _ack(command, AckStatus.rejected, 'duplicate_command');
    }
    if (_seen.length > 512) _seen.remove(_seen.first);
    final now = clock().millisecondsSinceEpoch;
    if (command.expiresAtMs <= now ||
        command.expiresAtMs <= command.createdAtMs ||
        command.createdAtMs > now) {
      return _ack(command, AckStatus.rejected, 'expired_command');
    }
    final block = _manualBlock(id, command.action);
    if (block != null) return _ack(command, AckStatus.rejected, block);
    if (_inFlight.containsKey(id)) {
      return _ack(command, AckStatus.rejected, 'device_busy');
    }
    final selected = scenario;
    final revision = _policyRevision[id];
    final generation = _generation;
    final remaining = Duration(milliseconds: command.expiresAtMs - now);
    _inFlight[id] = command.commandId;
    try {
      if (selected == MockScenario.noAck || responseDelay >= remaining) {
        await Future<void>.delayed(remaining);
        return null;
      }
      await Future<void>.delayed(responseDelay);
      if (_disposed ||
          generation != _generation ||
          clock().millisecondsSinceEpoch >= command.expiresAtMs) {
        return null;
      }
      final currentBlock = _manualBlock(id, command.action);
      if (currentBlock != null) {
        return _ack(command, AckStatus.rejected, currentBlock);
      }
      if (revision != _policyRevision[id]) {
        return _ack(command, AckStatus.rejected, '${id.name}_mode_changed');
      }
      if (selected == MockScenario.failed) {
        return _ack(command, AckStatus.failed, 'ACTUATOR_FAILURE');
      }
      if (selected == MockScenario.rejected) {
        return _ack(command, AckStatus.rejected, 'demo_policy_rejection');
      }
      _applyCommand(id, command.action);
      _publish();
      return _ack(command, AckStatus.completed);
    } finally {
      if (generation == _generation && _inFlight[id] == command.commandId) {
        _inFlight.remove(id);
      }
    }
  }

  void _applyCommand(HomeDevice id, String action) {
    final on = action == 'turn_on' || action == 'turn_on_outdoor';
    switch (id) {
      case HomeDevice.door:
        final lock = action == 'lock';
        _update(id, reported: {'lock_position': lock ? 'locked' : 'unlocked'});
        _restartAutoLock();
        _log(
          id,
          EventCategory.access,
          lock ? 'Front door locked' : 'Front door unlocked',
          'The demo servo reported a new lock position.',
        );
      case HomeDevice.garage:
        _update(id, reported: {'indicator_on': on});
      case HomeDevice.lighting:
        if (action.endsWith('_outdoor')) {
          _update(id, reported: {
            'outdoor_led_on': action == 'turn_on_outdoor',
          });
        } else {
          _update(id, reported: {'led_on': on});
        }
      case HomeDevice.climate:
        _update(id, reported: {'fan_on': on});
      case HomeDevice.security:
        final (title, reported) = switch (action) {
          'arm' => ('Security armed', {'armed': true}),
          'disarm' => (
            'Security disarmed',
            {'armed': false, 'alarm_on': false},
          ),
          _ => ('Alarm silenced', {'alarm_on': false}),
        };
        _update(id, reported: reported);
        _log(
          id,
          EventCategory.security,
          title,
          'The security controller completed the requested action.',
        );
    }
    if (id == HomeDevice.garage ||
        id == HomeDevice.lighting ||
        id == HomeDevice.climate) {
      _log(
        id,
        EventCategory.activity,
        '${id.label} output ${on ? 'on' : 'off'}',
        'The demo actuator completed the manual request.',
      );
    }
  }

  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    unawaited(_updates.close());
    unawaited(_homeUpdates.close());
  }
}

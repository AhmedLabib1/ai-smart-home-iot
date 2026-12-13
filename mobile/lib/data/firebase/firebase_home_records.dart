import '../models/device_command.dart';
import '../models/device_telemetry.dart';
import '../models/home_models.dart';

Map<Object?, Object?> _object(Object? value) {
  if (value is Map) return Map<Object?, Object?>.from(value);
  throw const FormatException('Expected a Firebase record.');
}

Map<Object?, Object?> _record(HomeDevice device, Object? value) {
  final record = _object(value);
  if (record['version'] != '1.0' || record['device_id'] != device.name) {
    throw const FormatException(
      'Unexpected Firebase record version or device.',
    );
  }
  return record;
}

int firebaseTimestamp(Object? value) {
  if (value is num &&
      value.isFinite &&
      value == value.truncateToDouble() &&
      value >= 0 &&
      value <= 8640000000000000) {
    return value.toInt();
  }
  throw const FormatException('Invalid Firebase timestamp.');
}

bool _boolean(Object? value) {
  if (value is bool) return value;
  throw const FormatException('Expected a boolean.');
}

double _number(Object? value, num min, num max) {
  if (value is num && value.isFinite && value >= min && value <= max) {
    return value.toDouble();
  }
  throw const FormatException('Invalid device reading.');
}

DeviceTelemetry? decodeTelemetry(HomeDevice device, Object? value) {
  if (value == null) return null;
  final record = _record(device, value);
  final sensors = _object(record['sensors']);
  final reported = _object(record['reported']);
  final firmware = record['firmware_version'];
  if (firmware is! String || firmware.isEmpty || firmware.length > 32) {
    throw const FormatException('Invalid firmware version.');
  }
  if (device == HomeDevice.garage && sensors['sensor_ok'] == false &&
      (sensors.containsKey('distance_cm') || sensors.containsKey('occupied'))) {
    throw const FormatException('Invalid stale garage reading.');
  }
  return DeviceTelemetry(
    deviceId: device.name,
    lastSeenMs: firebaseTimestamp(record['last_seen_ms']),
    firmwareVersion: firmware,
    sensors: switch (device) {
      HomeDevice.door => {
        // A servo command is not physical position feedback.
        'position_verified': sensors.containsKey('position_verified')
            ? _boolean(sensors['position_verified'])
            : false, // Accept older demo records without inventing a sensor.
      },
      HomeDevice.garage => {
        'sensor_ok': sensors.containsKey('sensor_ok')
            ? _boolean(sensors['sensor_ok'])
            : true, // Backward compatible with the Phase 3/4 records.
        if (sensors['sensor_ok'] != false)
          'distance_cm': _number(sensors['distance_cm'], 0, 400),
        if (sensors['sensor_ok'] != false)
          'occupied': _boolean(sensors['occupied']),
      },
      HomeDevice.lighting => {
        'light_raw': _lightRaw(sensors['light_raw']),
        if (sensors.containsKey('outdoor_light_raw'))
          'outdoor_light_raw': _lightRaw(sensors['outdoor_light_raw']),
      },
      HomeDevice.climate => {
        'temperature_c': _number(sensors['temperature_c'], -10, 80),
        'humidity_pct': _number(sensors['humidity_pct'], 0, 100),
      },
      HomeDevice.security => {
        'motion_detected': _boolean(sensors['motion_detected']),
        'sensor_ready': sensors.containsKey('sensor_ready')
            ? _boolean(sensors['sensor_ready'])
            : true, // Older telemetry fixtures predate PIR warm-up reporting.
      },
    },
    reported: switch (device) {
      HomeDevice.door => {
        'lock_position': switch (reported['lock_position']) {
          'locked' => 'locked',
          'unlocked' => 'unlocked',
          'unknown' => 'unknown',
          _ => throw const FormatException('Invalid lock position.'),
        },
      },
      HomeDevice.garage => {'indicator_on': _boolean(reported['indicator_on'])},
      HomeDevice.lighting => {
        'led_on': _boolean(reported['led_on']),
        if (reported.containsKey('outdoor_led_on'))
          'outdoor_led_on': _boolean(reported['outdoor_led_on']),
      },
      HomeDevice.climate => {'fan_on': _boolean(reported['fan_on'])},
      HomeDevice.security => {
        'armed': _boolean(reported['armed']),
        'alarm_on': _boolean(reported['alarm_on']),
      },
    },
  );
}

int _lightRaw(Object? value) {
  final raw = firebaseTimestamp(value);
  if (raw > 4095) throw const FormatException('Invalid light ADC.');
  return raw;
}

AutomationSettings decodeSettings(HomeDevice device, Object? value) {
  final record = _record(device, value);
  final settings = AutomationSettings(
    device,
    automatic: _boolean(record['auto_enabled']),
    threshold: switch (device) {
      HomeDevice.door => _number(record['auto_lock_seconds'], 5, 300),
      HomeDevice.garage => _number(
        record['garage_distance_threshold_cm'],
        0,
        400,
      ),
      HomeDevice.lighting => _lightRaw(
        record['light_threshold_raw'],
      ).toDouble(),
      HomeDevice.climate => _number(record['temperature_on_c'], 5, 50),
      HomeDevice.security => 0,
    },
    offThreshold: device == HomeDevice.climate
        ? _number(record['temperature_off_c'], 0, 49)
        : 0,
    outdoorAutomatic: device == HomeDevice.lighting &&
            record.containsKey('outdoor_auto_enabled')
        ? _boolean(record['outdoor_auto_enabled'])
        : false,
    outdoorThreshold: device == HomeDevice.lighting &&
            record.containsKey('outdoor_light_threshold_raw')
        ? _lightRaw(record['outdoor_light_threshold_raw']).toDouble()
        : 3800,
    schedule: device == HomeDevice.lighting && record['schedule'] != null
        ? _decodeSchedule(record['schedule'])
        : const LightingSchedule(),
  );
  if (settings.validationError != null) {
    throw FormatException(settings.validationError!);
  }
  return settings;
}

LightingSchedule _decodeSchedule(Object? value) {
  final record = _object(value);
  if (record['timezone'] != 'Africa/Cairo') {
    throw const FormatException('Invalid lighting timezone.');
  }
  return LightingSchedule(
    enabled: _boolean(record['enabled']),
    on: _minutes(record['on_time_local']),
    off: _minutes(record['off_time_local']),
  );
}

int _minutes(Object? value) {
  if (value is! String ||
      !RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(value)) {
    throw const FormatException('Invalid lighting schedule time.');
  }
  return int.parse(value.substring(0, 2)) * 60 + int.parse(value.substring(3));
}

DeviceAck decodeAck(HomeDevice device, String commandId, Object? value) {
  final record = _record(device, value);
  final status = AckStatus.values.asNameMap()[record['status']];
  final error = record['error_code'];
  if (record['command_id'] != commandId ||
      status == null ||
      (error != null && (error is! String || error.length > 64))) {
    throw const FormatException('Invalid device acknowledgment.');
  }
  return DeviceAck(
    commandId: commandId,
    deviceId: device.name,
    status: status,
    recordedAtMs: firebaseTimestamp(record['recorded_at_ms']),
    errorCode: error as String?,
  );
}

HomeEvent decodeEvent(String id, Object? value) {
  final record = _object(value);
  final device = HomeDevice.values.asNameMap()[record['device_id']];
  final severity = record['severity'];
  if (record['version'] != '1.0' ||
      record['event_id'] != id ||
      device == null ||
      !const {'info', 'warning', 'critical'}.contains(severity)) {
    throw const FormatException('Invalid home event.');
  }
  final (category, title, details) = switch ((device, record['type'])) {
    (HomeDevice.door, 'door_open_too_long') => (
      EventCategory.access,
      'Door left open',
      'The front door reported that it remained open.',
    ),
    (HomeDevice.security, 'motion_while_armed') => (
      EventCategory.security,
      'Motion detected',
      'The security sensor reported motion while armed.',
    ),
    (HomeDevice.garage, 'garage_occupied') => (
      EventCategory.devices,
      'Garage occupied',
      'The garage sensor reported occupancy.',
    ),
    (HomeDevice.climate, 'high_temperature') => (
      EventCategory.devices,
      'High temperature',
      'The climate sensor reported a high temperature.',
    ),
    (_, 'device_error') => (
      EventCategory.devices,
      '${device.label} reported an error',
      'Check the device and its latest readings.',
    ),
    _ => throw const FormatException('Unknown home event.'),
  };
  return HomeEvent(
    id,
    device,
    category,
    title,
    details,
    DateTime.fromMillisecondsSinceEpoch(
      firebaseTimestamp(record['created_at_ms']),
    ),
    urgent: severity == 'critical',
  );
}

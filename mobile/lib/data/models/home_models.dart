enum HomeDevice {
  door('Smart Door', 'Entryway', ['lock', 'unlock']),
  garage('Smart Garage', 'Driveway', ['turn_on', 'turn_off']),
  lighting('Smart Lighting', 'Living room & outdoor', [
    'turn_on', 'turn_off', 'turn_on_outdoor', 'turn_off_outdoor',
  ]),
  climate('Smart Climate', 'Living room', ['turn_on', 'turn_off']),
  security('Smart Security', 'Whole home', ['arm', 'disarm', 'silence_alarm']);

  const HomeDevice(this.label, this.location, this.actions);
  final String label;
  final String location;
  final List<String> actions;
}

class LightingSchedule {
  const LightingSchedule({
    this.enabled = false,
    this.on = 19 * 60,
    this.off = 23 * 60,
  });
  final bool enabled;
  final int on;
  final int off;

  bool contains(int minute) =>
      on < off ? minute >= on && minute < off : minute >= on || minute < off;

  LightingSchedule copyWith({bool? enabled, int? on, int? off}) =>
      LightingSchedule(
        enabled: enabled ?? this.enabled,
        on: on ?? this.on,
        off: off ?? this.off,
      );

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'on_time_local': clockLabel(on),
    'off_time_local': clockLabel(off),
    'timezone': 'Africa/Cairo',
  };
}

String clockLabel(int minutes) =>
    '${(minutes ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}';

class AutomationSettings {
  const AutomationSettings(
    this.device, {
    this.automatic = true,
    this.threshold = 0,
    this.offThreshold = 0,
    this.outdoorAutomatic = false,
    this.outdoorThreshold = 3800,
    this.schedule = const LightingSchedule(),
  });

  factory AutomationSettings.defaults(HomeDevice device) => switch (device) {
    HomeDevice.door => const AutomationSettings(HomeDevice.door, threshold: 15),
    HomeDevice.garage => const AutomationSettings(
      HomeDevice.garage,
      threshold: 30,
    ),
    HomeDevice.lighting => const AutomationSettings(
      HomeDevice.lighting,
      threshold: 400,
    ),
    HomeDevice.climate => const AutomationSettings(
      HomeDevice.climate,
      threshold: 30,
      offThreshold: 28,
    ),
    HomeDevice.security => const AutomationSettings(HomeDevice.security),
  };

  final HomeDevice device;
  final bool automatic;
  final double threshold;
  final double offThreshold;
  // Lighting extension: independent Outdoor LDR / LED settings.
  final bool outdoorAutomatic;
  final double outdoorThreshold;
  final LightingSchedule schedule;

  AutomationSettings copyWith({
    bool? automatic,
    double? threshold,
    double? offThreshold,
    bool? outdoorAutomatic,
    double? outdoorThreshold,
    LightingSchedule? schedule,
  }) => AutomationSettings(
    device,
    automatic: automatic ?? this.automatic,
    threshold: threshold ?? this.threshold,
    offThreshold: offThreshold ?? this.offThreshold,
    outdoorAutomatic: outdoorAutomatic ?? this.outdoorAutomatic,
    outdoorThreshold: outdoorThreshold ?? this.outdoorThreshold,
    schedule: schedule ?? this.schedule,
  );

  String? get validationError {
    final valid = switch (device) {
      HomeDevice.door =>
        threshold >= 5 &&
            threshold <= 300 &&
            threshold == threshold.roundToDouble(),
      HomeDevice.garage => threshold > 0 && threshold <= 400,
      HomeDevice.lighting =>
        threshold >= 0 &&
            threshold <= 4095 &&
            threshold == threshold.roundToDouble() &&
            outdoorThreshold >= 0 &&
            outdoorThreshold <= 4095 &&
            outdoorThreshold == outdoorThreshold.roundToDouble(),
      HomeDevice.climate =>
        threshold >= 5 &&
            threshold <= 50 &&
            offThreshold >= 0 &&
            offThreshold <= 49 &&
            threshold > offThreshold,
      HomeDevice.security => true,
    };
    if (!valid) {
      return 'Enter thresholds within range. The fan ON value must exceed OFF.';
    }
    if (device == HomeDevice.lighting &&
        (schedule.on < 0 ||
            schedule.off < 0 ||
            schedule.on >= 1440 ||
            schedule.off >= 1440 ||
            schedule.on == schedule.off)) {
      return 'Choose different valid times for switching on and off.';
    }
    return null;
  }

  Map<String, Object?> toJson() => {
    'version': '1.0',
    'device_id': device.name,
    'auto_enabled': automatic,
    ...switch (device) {
      HomeDevice.door => {'auto_lock_seconds': threshold.toInt()},
      HomeDevice.garage => {'garage_distance_threshold_cm': threshold},
      HomeDevice.lighting => {
        'light_threshold_raw': threshold.toInt(),
        'outdoor_auto_enabled': outdoorAutomatic,
        'outdoor_light_threshold_raw': outdoorThreshold.toInt(),
        'schedule': schedule.toJson(),
      },
      HomeDevice.climate => {
        'temperature_on_c': threshold,
        'temperature_off_c': offThreshold,
      },
      HomeDevice.security => const <String, Object?>{},
    },
  };
}

enum EventCategory {
  security('Security'),
  access('Door access'),
  devices('Devices'),
  activity('Activity');

  const EventCategory(this.label);
  final String label;
}

class HomeEvent {
  const HomeEvent(
    this.id,
    this.device,
    this.category,
    this.title,
    this.details,
    this.time, {
    this.urgent = false,
  });
  final String id;
  final HomeDevice device;
  final EventCategory category;
  final String title;
  final String details;
  final DateTime time;
  final bool urgent;
}

class ClimateSample {
  const ClimateSample(this.time, this.temperature, this.humidity);
  final DateTime time;
  final double temperature;
  final double humidity;
}

enum PersonRole {
  resident('Resident'),
  guest('Guest');

  const PersonRole(this.label);
  final String label;
}

class AuthorizedPerson {
  const AuthorizedPerson(this.id, this.name, this.role, this.created);
  final String id;
  final String name;
  final PersonRole role;
  final DateTime created;
}

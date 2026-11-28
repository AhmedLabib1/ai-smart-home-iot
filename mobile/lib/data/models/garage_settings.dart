/// Proposed device-settings.v1 shape for garage only.
/// The demo uses the exact defaults from contracts/examples/settings-garage.json.
class GarageSettings {
  const GarageSettings({
    this.autoEnabled = true,
    this.distanceThresholdCm = 30,
  });

  final bool autoEnabled;
  final double distanceThresholdCm;

  GarageSettings withAutoEnabled(bool enabled) => GarageSettings(
    autoEnabled: enabled,
    distanceThresholdCm: distanceThresholdCm,
  );

  Map<String, Object?> toJson() => {
    'version': '1.0',
    'device_id': 'garage',
    'auto_enabled': autoEnabled,
    'garage_distance_threshold_cm': distanceThresholdCm,
  };
}

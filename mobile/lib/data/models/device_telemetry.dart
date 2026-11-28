class DeviceTelemetry {
  DeviceTelemetry.fromJson(Map<String, dynamic> json)
    : version = json['version'] as String,
      deviceId = json['device_id'] as String,
      lastSeenMs = json['last_seen_ms'] as int,
      sensors = Map<String, Object?>.unmodifiable(
        json['sensors'] as Map<String, dynamic>,
      ),
      reported = Map<String, Object?>.unmodifiable(
        json['reported'] as Map<String, dynamic>,
      ),
      firmwareVersion = json['firmware_version'] as String;

  final String version;
  final String deviceId;
  final int lastSeenMs;
  final Map<String, Object?> sensors;
  final Map<String, Object?> reported;
  final String firmwareVersion;
}

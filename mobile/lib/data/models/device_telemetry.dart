class DeviceTelemetry {
  DeviceTelemetry({
    this.version = '1.0',
    required this.deviceId,
    required this.lastSeenMs,
    required Map<String, Object?> sensors,
    required Map<String, Object?> reported,
    required this.firmwareVersion,
  }) : sensors = Map.unmodifiable(sensors),
       reported = Map.unmodifiable(reported);

  DeviceTelemetry.fromJson(Map<String, dynamic> json)
    : this(
        version: json['version'] as String,
        deviceId: json['device_id'] as String,
        lastSeenMs: json['last_seen_ms'] as int,
        sensors: json['sensors'] as Map<String, dynamic>,
        reported: json['reported'] as Map<String, dynamic>,
        firmwareVersion: json['firmware_version'] as String,
      );

  final String version;
  final String deviceId;
  final int lastSeenMs;
  final Map<String, Object?> sensors;
  final Map<String, Object?> reported;
  final String firmwareVersion;

  bool onlineAt(DateTime now) {
    final age = now.millisecondsSinceEpoch - lastSeenMs;
    return age >= -5000 && age <= 12000;
  }
}

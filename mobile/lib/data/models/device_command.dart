/// Proposed v1 wire shape. Commands are immutable; ACKs are separate records.
class DeviceCommand {
  const DeviceCommand({
    required this.commandId,
    required this.deviceId,
    required this.action,
    required this.requestedBy,
    required this.createdAtMs,
    required this.expiresAtMs,
    this.source = 'manual',
  });

  final String commandId;
  final String deviceId;
  final String action;
  final String requestedBy;
  final int createdAtMs;
  final int expiresAtMs;
  final String source;

  Map<String, Object?> toJson() => {
    'version': '1.0',
    'command_id': commandId,
    'device_id': deviceId,
    'action': action,
    'source': source,
    'requested_by': requestedBy,
    'created_at_ms': createdAtMs,
    'expires_at_ms': expiresAtMs,
    'status': 'pending',
  };
}

enum AckStatus { completed, failed, rejected }

class DeviceAck {
  const DeviceAck({
    required this.commandId,
    required this.deviceId,
    required this.status,
    required this.recordedAtMs,
    this.errorCode,
  });

  final String commandId;
  final String deviceId;
  final AckStatus status;
  final int recordedAtMs;
  final String? errorCode;

  bool matches(DeviceCommand command) =>
      commandId == command.commandId && deviceId == command.deviceId;

  Map<String, Object?> toJson() => {
    'version': '1.0',
    'command_id': commandId,
    'device_id': deviceId,
    'status': status.name,
    'recorded_at_ms': recordedAtMs,
    'error_code': errorCode,
  };
}

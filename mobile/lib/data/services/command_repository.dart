import '../models/device_command.dart';

/// Submits a command and waits for its terminal ACK. Null means no ACK
/// received within the applicable timeout, not a successful action.
abstract interface class CommandRepository {
  Future<DeviceAck?> submit(DeviceCommand command);
}

class CommandDenied implements Exception {
  const CommandDenied();
}

import '../models/device_telemetry.dart';

/// Read boundary shared by all device screens. No Firebase SDK in widgets.
abstract interface class DeviceRepository {
  Stream<List<DeviceTelemetry>> watchDevices();
}

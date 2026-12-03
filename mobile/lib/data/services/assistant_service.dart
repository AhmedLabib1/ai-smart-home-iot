import '../models/device_telemetry.dart';

abstract interface class AssistantService {
  Future<String> reply(String text, List<DeviceTelemetry>? telemetry);
}

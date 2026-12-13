import '../models/garage_settings.dart';

/// Local simulator controls, deliberately separate from production services.
/// These operations do not write Firebase or generate a device command/ACK.
abstract interface class GarageDemoControls {
  GarageSettings get garageSettings;
  void setGarageAutoEnabled(bool enabled);
  void simulateGarageDistance(double distanceCm);
}

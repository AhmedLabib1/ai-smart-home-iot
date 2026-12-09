import '../models/device_command.dart';
import '../models/home_models.dart';
import 'command_repository.dart';
import 'device_repository.dart';

/// Settings and activity projections used by the shared app controller.
/// HomeEvent is a UI projection, not the v1 alert record written to RTDB.
abstract interface class HomeRepository {
  Stream<void> watchHome();
  AutomationSettings settingsFor(HomeDevice device);
  Future<void> saveSettings(AutomationSettings settings);
  List<HomeEvent> get events;
  List<ClimateSample> get history;
}

abstract interface class ConnectedHome
    implements DeviceRepository, HomeRepository, CommandRepository {
  bool get connected;
  DateTime now();
  bool hasSettings(HomeDevice device);
  bool allowsCommand(HomeDevice device, String action);
  DeviceCommand createCommand(HomeDevice device, String action);
  void dispose();
}

abstract interface class PeopleRepository {
  Future<List<AuthorizedPerson>> listPeople();
  Future<void> addPerson(String name, PersonRole role, {required bool consent});
  Future<void> revokePerson(String id);
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/models/device_command.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/home_models.dart';
import '../../data/services/command_repository.dart';
import '../../data/services/device_repository.dart';
import '../../data/services/home_repository.dart';

enum Delivery { pending, acknowledged, failed, rejected, timeout, unavailable }

class CommandUpdate {
  const CommandUpdate(this.request, this.delivery, [this.detail]);
  final DeviceCommand request;
  final Delivery delivery;
  final String? detail;

  String get title => switch (delivery) {
    Delivery.pending => 'Waiting for device',
    Delivery.acknowledged => 'Command acknowledged',
    Delivery.failed => 'Command failed',
    Delivery.rejected => 'Command rejected',
    Delivery.timeout => 'Command timed out',
    Delivery.unavailable => 'Confirmation unavailable',
  };
}

class HomeController extends ChangeNotifier {
  HomeController(
    this._devices,
    this.commands,
    this.home,
    this.people, {
    this.connectedHome,
    DateTime Function()? clock,
  }) : clock = clock ?? connectedHome?.now ?? DateTime.now {
    _subscribe();
    _homeSub = home.watchHome().listen((_) => notifyListeners());
  }

  final DeviceRepository _devices;
  final CommandRepository? commands;
  final HomeRepository home;
  final PeopleRepository? people;
  final ConnectedHome? connectedHome;
  final DateTime Function() clock;
  late StreamSubscription<List<DeviceTelemetry>> _deviceSub;
  late StreamSubscription<void> _homeSub;
  final _commands = <HomeDevice, CommandUpdate>{};
  final _errors = <HomeDevice, List<CommandUpdate>>{};
  final _read = <String>{};
  final _saving = <HomeDevice>{};
  List<DeviceTelemetry>? telemetry;
  bool loadError = false;
  bool _disposed = false;
  bool _refreshing = false;
  int _sequence = 0;

  void _subscribe() {
    _deviceSub = _devices.watchDevices().listen(
      (devices) {
        telemetry = devices;
        loadError = false;
        notifyListeners();
      },
      onError: (Object error) {
        loadError = true;
        notifyListeners();
      },
      onDone: () {
        if (telemetry == null) {
          loadError = true;
          notifyListeners();
        }
      },
    );
  }

  Future<void> retry() async {
    if (!loadError) return;
    loadError = false;
    telemetry = null;
    notifyListeners();
    await refresh();
  }

  Future<void> refresh() async {
    if (_refreshing || _disposed) return;
    _refreshing = true;
    try {
      await _deviceSub.cancel();
      if (!_disposed) _subscribe();
    } finally {
      _refreshing = false;
    }
  }

  DeviceTelemetry? device(HomeDevice id) {
    for (final device in telemetry ?? const <DeviceTelemetry>[]) {
      if (device.deviceId == id.name) return device;
    }
    return null;
  }

  bool get usesFirebase => connectedHome != null;
  bool get isConnected => connectedHome?.connected ?? true;
  bool sampleReading(HomeDevice id) =>
      usesFirebase && device(id)?.firmwareVersion == 'cloud-demo-fixture';
  bool online(HomeDevice id) =>
      !loadError &&
      isConnected &&
      !sampleReading(id) &&
      (device(id)?.onlineAt(clock()) ?? false);
  int get onlineCount => HomeDevice.values.where(online).length;
  CommandUpdate? command(HomeDevice id) => _commands[id];
  bool pending(HomeDevice id) => command(id)?.delivery == Delivery.pending;
  List<CommandUpdate> errors(HomeDevice id) =>
      List.unmodifiable(_errors[id] ?? const []);
  bool get hasPending => HomeDevice.values.any(pending);
  bool read(HomeEvent event) => _read.contains(event.id);
  int get unread => home.events.where((event) => !read(event)).length;
  bool saving(HomeDevice id) => _saving.contains(id);
  bool _available(HomeDevice id) => online(id) && !pending(id) && !saving(id);
  bool canSave(HomeDevice id) => commands != null && _available(id);
  bool hasSettings(HomeDevice id) => connectedHome?.hasSettings(id) ?? true;
  bool canSend(HomeDevice id, String action) =>
      !_disposed &&
      commands != null &&
      _available(id) &&
      id.actions.contains(action) &&
      (connectedHome?.allowsCommand(id, action) ?? true);

  void markRead(HomeEvent event) {
    if (_read.add(event.id)) notifyListeners();
  }

  void markAllRead() {
    _read.addAll(home.events.map((event) => event.id));
    notifyListeners();
  }

  void clearActivity() {
    _commands.clear();
    _errors.clear();
    _read.clear();
    notifyListeners();
  }

  Future<void> save(AutomationSettings settings) async {
    final id = settings.device;
    if (!canSave(id)) throw StateError('Device settings unavailable');
    _saving.add(id);
    notifyListeners();
    try {
      await home.saveSettings(settings);
      if (!pending(id)) _commands.remove(id);
    } finally {
      _saving.remove(id);
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> send(HomeDevice id, String action) async {
    await sendWithResult(id, action);
  }

  /// Same manual command path as the device screen, but returns the exact ACK
  /// outcome for this request (never another command's result).
  Future<CommandUpdate?> sendWithResult(HomeDevice id, String action) async {
    final repository = commands;
    if (repository == null || !canSend(id, action)) {
      return null;
    }
    final now = clock();
    const timeout = Duration(seconds: 10);
    final request =
        connectedHome?.createCommand(id, action) ??
        DeviceCommand(
          commandId: 'demo_${now.microsecondsSinceEpoch}_${++_sequence}',
          deviceId: id.name,
          action: action,
          requestedBy: 'demo-user',
          createdAtMs: now.millisecondsSinceEpoch,
          expiresAtMs: now.add(timeout).millisecondsSinceEpoch,
        );
    _commands[id] = CommandUpdate(
      request,
      Delivery.pending,
      'Waiting for a matching device acknowledgment.',
    );
    notifyListeners();
    CommandUpdate result;
    try {
      final ack = await repository
          .submit(request)
          .timeout(timeout, onTimeout: () => null);
      result = switch (ack) {
        null => CommandUpdate(
          request,
          Delivery.timeout,
          'No acknowledgment arrived within 10 seconds.',
        ),
        _
            when !ack.matches(request) ||
                ack.recordedAtMs < request.createdAtMs ||
                ack.recordedAtMs >= request.expiresAtMs =>
          CommandUpdate(
            request,
            Delivery.unavailable,
            'The acknowledgment did not match this request or arrived outside its validity window.',
          ),
        _ => CommandUpdate(
          request,
          switch (ack.status) {
            AckStatus.completed => Delivery.acknowledged,
            AckStatus.failed => Delivery.failed,
            AckStatus.rejected => Delivery.rejected,
          },
          switch ((ack.status, ack.errorCode)) {
            (_, final error?) => _explain(error),
            (AckStatus.completed, _) =>
              'The device reported completion. See the latest telemetry above.',
            (AckStatus.failed, _) =>
              'The device reported that the action failed.',
            (AckStatus.rejected, _) => 'The device declined this request.',
          },
        ),
      };
    } on CommandDenied {
      result = CommandUpdate(
        request,
        Delivery.rejected,
        'Your account or the current device mode does not allow this command.',
      );
    } catch (_) {
      result = CommandUpdate(
        request,
        Delivery.unavailable,
        'The command service could not confirm this request.',
      );
    }
    if (_disposed || _commands[id]?.request != request) return null;
    _commands[id] = result;
    if (result.delivery != Delivery.acknowledged) {
      final entries = _errors.putIfAbsent(id, () => []);
      entries.insert(0, result);
      if (entries.length > 6) entries.removeLast();
    }
    notifyListeners();
    return result;
  }

  static String _explain(String error) => switch (error) {
    'ACTUATOR_FAILURE' => 'The actuator could not complete the action.',
    'demo_policy_rejection' => 'The simulated device rejected the request.',
    'device_offline' =>
      'The device went offline before it could confirm the request.',
    'garage_auto_mode' ||
    'AUTO_MODE_ENABLED' => 'Switch to manual mode before using this control.',
    'garage_mode_changed' || 'climate_mode_changed' =>
      'The operating mode changed while the request was pending.',
    _ => error,
  };

  @override
  void dispose() {
    _disposed = true;
    unawaited(_deviceSub.cancel());
    unawaited(_homeSub.cancel());
    super.dispose();
  }
}

class HomeScope extends InheritedNotifier<HomeController> {
  const HomeScope({
    super.key,
    required HomeController controller,
    required super.child,
  }) : super(notifier: controller);

  static HomeController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeScope>()!.notifier!;
}

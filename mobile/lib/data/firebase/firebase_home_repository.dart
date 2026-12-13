import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';

import '../models/device_command.dart';
import '../models/device_telemetry.dart';
import '../models/home_models.dart';
import '../services/command_repository.dart';
import '../services/home_repository.dart';
import 'firebase_home_records.dart';

class FirebaseHomeRepository implements ConnectedHome {
  FirebaseHomeRepository(this._auth, this._database, this._uid) {
    _subscriptions.add(
      _database
          .ref('.info/connected')
          .onValue
          .listen(
            (event) {
              _connected = event.snapshot.value == true;
              _changes.add(null);
            },
            onError: (Object _) {
              _connected = false;
              _changes.add(null);
            },
          ),
    );
    _subscriptions.add(
      _database.ref('.info/serverTimeOffset').onValue.listen((event) {
        final value = event.snapshot.value;
        if (value is num && value.isFinite) _clockOffsetMs = value.round();
      }, onError: (Object _) {}),
    );
    _subscriptions.add(
      _database.ref('home_access/$_uid').onValue.listen(
        (event) {
          _isMember = event.snapshot.value == true;
          _changes.add(null);
        },
        onError: (Object _) {
          _isMember = false;
          _changes.add(null);
        },
      ),
    );
    for (final device in HomeDevice.values) {
      _subscriptions.add(
        _device(device)
            .child('settings')
            .onValue
            .listen(
              (event) {
                final value = event.snapshot.value;
                _settings.remove(device);
                if (value != null) {
                  try {
                    _settings[device] = decodeSettings(device, value);
                  } on FormatException {
                    // A malformed record must not authorize mode-dependent controls.
                  }
                }
                _changes.add(null);
              },
              onError: (Object _) {
                _settings.remove(device);
                _changes.add(null);
              },
            ),
      );
    }
    _subscriptions.add(
      _database
          .ref('events')
          .orderByChild('created_at_ms')
          .limitToLast(100)
          .onValue
          .listen(_readEvents, onError: (Object _) {}),
    );
    _expiryTicker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _changes.add(null),
    );
  }

  final FirebaseAuth _auth;
  final FirebaseDatabase _database;
  final String _uid;
  final _changes = StreamController<void>.broadcast();
  final _subscriptions = <StreamSubscription<dynamic>>[];
  final _settings = <HomeDevice, AutomationSettings>{};
  final _history = <ClimateSample>[];
  List<HomeEvent> _events = const [];
  late final Timer _expiryTicker;
  bool _isMember = false;
  bool _connected = false;
  int _clockOffsetMs = 0;

  DatabaseReference _device(HomeDevice device) =>
      _database.ref('devices/${device.name}');

  @override
  bool get connected => _connected && _isMember && _auth.currentUser?.uid == _uid;

  // Device-local face templates are scoped to the signed-in account and project.
  // This value does not grant Firebase permissions or create a trusted biometric claim.
  String? get localFaceScope => _auth.currentUser?.uid == _uid
      ? '${_auth.app.options.projectId}:$_uid'
      : null;

  @override
  DateTime now() => DateTime.now().add(Duration(milliseconds: _clockOffsetMs));

  @override
  Stream<void> watchHome() => _changes.stream;

  @override
  Stream<List<DeviceTelemetry>> watchDevices() => Stream.multi((stream) {
    final readings = <HomeDevice, DeviceTelemetry?>{};
    final errors = <HomeDevice, Object>{};

    void publish() {
      if (readings.isEmpty && errors.length == HomeDevice.values.length) {
        stream.addError(errors.values.first);
      } else if (readings.isNotEmpty &&
          readings.length + errors.length == HomeDevice.values.length) {
        stream.add(readings.values.whereType<DeviceTelemetry>().toList());
      }
    }

    void failed(HomeDevice device, Object error) {
      readings.remove(device);
      errors[device] = error;
      publish();
    }

    final listeners = [
      for (final device in HomeDevice.values)
        _device(device).child('telemetry').onValue.listen((event) {
          try {
            final reading = decodeTelemetry(device, event.snapshot.value);
            errors.remove(device);
            readings[device] = reading;
            if (device == HomeDevice.climate && reading != null) {
              _storeClimate(reading);
            }
            publish();
          } on FormatException catch (error) {
            failed(device, error);
          }
        }, onError: (Object error) => failed(device, error)),
    ];
    stream.onCancel = () async {
      await Future.wait(listeners.map((listener) => listener.cancel()));
    };
  });

  void _storeClimate(DeviceTelemetry reading) {
    final time = DateTime.fromMillisecondsSinceEpoch(reading.lastSeenMs);
    if (_history.isNotEmpty &&
        time.difference(_history.last.time) < const Duration(minutes: 1)) {
      return;
    }
    _history.add(
      ClimateSample(
        time,
        reading.sensors['temperature_c'] as double,
        reading.sensors['humidity_pct'] as double,
      ),
    );
    final oldest = time.subtract(const Duration(days: 31));
    _history.removeWhere((sample) => sample.time.isBefore(oldest));
  }

  void _readEvents(DatabaseEvent event) {
    final events = <HomeEvent>[];
    for (final row in event.snapshot.children) {
      try {
        events.add(decodeEvent(row.key!, row.value));
      } on FormatException {
        // One invalid event cannot hide the rest of the feed.
      }
    }
    _events = List.unmodifiable(events.reversed);
    _changes.add(null);
  }

  @override
  List<HomeEvent> get events => _events;

  @override
  List<ClimateSample> get history => List.unmodifiable(_history);

  @override
  bool hasSettings(HomeDevice device) => _settings.containsKey(device);

  @override
  AutomationSettings settingsFor(HomeDevice device) =>
      _settings[device] ??
      (device == HomeDevice.door
          ? AutomationSettings.defaults(device).copyWith(automatic: false)
          : AutomationSettings.defaults(device));

  @override
  Future<void> saveSettings(AutomationSettings settings) async {
    if (!connected) throw const CommandDenied();
    final issue = settings.validationError;
    if (issue != null) throw FormatException(issue);
    await _device(settings.device).child('settings').set(settings.toJson());
  }

  @override
  bool allowsCommand(HomeDevice device, String action) {
    if (!connected || !device.actions.contains(action)) {
      return false;
    }
    if (device == HomeDevice.garage || device == HomeDevice.climate) {
      return _settings[device]?.automatic == false;
    }
    if (device == HomeDevice.lighting) {
      final settings = _settings[device];
      if (settings == null) return false;
      return action.endsWith('_outdoor')
          ? !settings.outdoorAutomatic
          : !settings.automatic;
    }
    return true;
  }

  @override
  DeviceCommand createCommand(HomeDevice device, String action) {
    final created = now().millisecondsSinceEpoch;
    return DeviceCommand(
      commandId: _device(device).child('commands').push().key!,
      deviceId: device.name,
      action: action,
      requestedBy: _uid,
      createdAtMs: created,
      expiresAtMs: created + 10000,
    );
  }

  @override
  Future<DeviceAck?> submit(DeviceCommand command) async {
    final device = HomeDevice.values.byName(command.deviceId);
    if (!allowsCommand(device, command.action) || command.requestedBy != _uid) {
      throw const CommandDenied();
    }
    Duration remaining() => Duration(
      milliseconds: command.expiresAtMs - now().millisecondsSinceEpoch,
    );
    final writeWindow = remaining();
    if (writeWindow <= Duration.zero) return null;
    try {
      await _device(device)
          .child('commands/${command.commandId}')
          .set(command.toJson())
          .timeout(writeWindow);
      final ackWindow = remaining();
      if (ackWindow <= Duration.zero) return null;
      final ack = await _device(device)
          .child('acks/${command.commandId}')
          .onValue
          .map((event) => event.snapshot.value)
          .where((value) => value != null)
          .timeout(ackWindow)
          .first;
      return decodeAck(device, command.commandId, ack);
    } on TimeoutException {
      return null;
    } on FirebaseException catch (error) {
      if (error.code == 'permission-denied') throw const CommandDenied();
      rethrow;
    }
  }

  @override
  void dispose() {
    _expiryTicker.cancel();
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_changes.close());
  }
}

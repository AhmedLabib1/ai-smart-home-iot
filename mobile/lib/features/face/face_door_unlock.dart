
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';
import 'mobile_face_screen.dart';

/// The sole connected-door unlock path used by the manual UI and Assistant.
/// This is a client-side check for the miniature university model, not a
/// trusted biometric credential or an alternative to Firebase authorization.
class FaceDoorUnlockResult {
  const FaceDoorUnlockResult({this.command, this.blocked});
  final CommandUpdate? command;
  final String? blocked;
}

const _channel = MethodChannel('atrium/mobile_face');
bool _busy = false;

bool _foreground() =>
    WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

Future<FaceDoorUnlockResult> requestFaceDoorUnlock(
  BuildContext context,
  HomeController home, {
  bool Function()? stillActive,
}) {
  final route = ModalRoute.of(context);
  return runFaceDoorUnlock(
    enabled: faceDemoUnlockEnabled,
    supported: mobileFaceSupported,
    scopeNow: () => localFaceScope(home),
    sessionActive: () => context.mounted && route?.isCurrent == true &&
        (stillActive?.call() ?? true),
    foreground: _foreground,
    canSend: () => home.usesFirebase && home.canSend(HomeDevice.door, 'unlock'),
    submit: () => home.sendWithResult(HomeDevice.door, 'unlock'),
  );
}

@visibleForTesting
Future<FaceDoorUnlockResult> runFaceDoorUnlock({
  required bool enabled,
  required bool supported,
  required String? Function() scopeNow,
  required bool Function() sessionActive,
  required bool Function() foreground,
  required bool Function() canSend,
  required Future<CommandUpdate?> Function() submit,
}) async {
  FaceDoorUnlockResult deny(String reason) =>
      FaceDoorUnlockResult(blocked: '$reason No device command sent.');

  if (!enabled || !supported) {
    return deny('Face unlock is available only in the Android miniature-door debug demo.');
  }
  final scope = scopeNow();
  if (scope == null || scope.isEmpty) return deny('Sign in to an approved home account.');
  bool sameSession() => sessionActive() && scopeNow() == scope;
  if (!sameSession() || !foreground() || !canSend()) {
    return deny('Door unavailable or request cancelled.');
  }
  if (_busy) return deny('Another face authorization is already running.');
  _busy = true;
  try {
    final args = {'scope': scope};
    final people = await _channel.invokeListMethod<Object?>('list', args);
    if (!sameSession() || !foreground() || !canSend()) {
      return deny('Door unavailable or account changed.');
    }
    if (people == null || people.isEmpty) {
      return deny('Enroll a person under Face recognition first.');
    }
    final result = await _channel.invokeMapMethod<String, dynamic>('verify', args);
    final age = Stopwatch()..start();
    if (!sameSession()) return deny('Face authorization cancelled.');
    if (result == null || result['status'] != 'matched') {
      return deny('Face not authorized or verification cancelled.');
    }
    // Android can deliver an Activity result just before Flutter resumes.
    for (var i = 0; i < 40 && sameSession() && !foreground(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    if (!sameSession() || !foreground() || !canSend()) {
      return deny('Door unavailable or request cancelled.');
    }
    // Re-read the vault after the camera; revoked profiles cannot authorize.
    final currentPeople = await _channel.invokeListMethod<Object?>('list', args);
    final enrolled = (currentPeople ?? const []).whereType<Map>().any(
      (person) => person['id'] == result['id'],
    );
    if (!faceDemoMaySend(
      enabled: enabled,
      sameSession: sameSession(),
      foreground: foreground(),
      canSend: canSend() && enrolled,
      explicitUnlock: true,
      age: age.elapsed,
      result: result,
    )) {
      return deny('Face authorization expired, revoked or unavailable.');
    }
    // No await between the last authorization check and the existing command
    // submission. Firebase still checks the signed-in user's permissions.
    try {
      return FaceDoorUnlockResult(command: await submit());
    } catch (_) {
      return const FaceDoorUnlockResult(
        blocked: 'Command outcome unavailable. Check the door before retrying.',
      );
    }
  } catch (_) {
    return deny('Face authorization unavailable.');
  } finally {
    _busy = false;
  }
}

Future<void> unlockDoorFromDeviceScreen(BuildContext context, HomeController home) async {
  final authorization = await requestFaceDoorUnlock(context, home);
  if (!context.mounted) return;
  if (authorization.blocked case final reason?) {
    showMessage(context, reason);
    return;
  }
  final command = authorization.command;
  if (command == null || command.delivery != Delivery.acknowledged) {
    showMessage(context, '${command?.title ?? 'Command unavailable'}. Check the door before retrying.');
    return;
  }
  final timer = Stopwatch()..start();
  do {
    if (!context.mounted) return;
    final sample = home.device(HomeDevice.door);
    if (sample != null && home.online(HomeDevice.door) &&
        sample.lastSeenMs >= command.request.createdAtMs &&
        sample.reported['lock_position'] == 'unlocked') {
      showMessage(context, 'Face authorized. Unlock acknowledged; servo target is unlocked.');
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  } while (timer.elapsed < const Duration(seconds: 4));
  if (context.mounted) {
    showMessage(context, 'ACK received; fresh unlock telemetry not confirmed. Check Devices.');
  }
}

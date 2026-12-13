import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/device_telemetry.dart';
import '../models/home_models.dart';
import 'assistant_service.dart';

/// Supplies a short-lived Firebase Auth ID token for the currently signed-in user.
/// Never supply a Firebase Web API key or a Groq API key here.
typedef FirebaseIdTokenProvider = Future<String?> Function();

/// A validated proposal, not authorization or proof of execution.
class QwenIntent {
  const QwenIntent(this.device, this.action, this.label, this.needsConfirmation);
  final HomeDevice device;
  final String action;
  final String label;
  final bool needsConfirmation;

  /// Match only the actuator field defined by the existing device contract.
  bool matchesReported(DeviceTelemetry sample) {
    if (sample.deviceId != device.name) return false;
    final (field, expected) = switch (device) {
      HomeDevice.door => ('lock_position', action == 'lock' ? 'locked' : 'unlocked'),
      HomeDevice.garage => ('indicator_on', action == 'turn_on'),
      HomeDevice.lighting => (
        action.endsWith('_outdoor') ? 'outdoor_led_on' : 'led_on',
        action == 'turn_on' || action == 'turn_on_outdoor',
      ),
      HomeDevice.climate => ('fan_on', action == 'turn_on'),
      HomeDevice.security => switch (action) {
        'arm' => ('armed', true),
        'disarm' => ('armed', false),
        _ => ('alarm_on', false),
      },
    };
    return sample.reported[field] == expected;
  }
}

class QwenInterpretation {
  const QwenInterpretation(this.message, [this.intent]);
  final String message;
  final QwenIntent? intent;
}

/// Calls Phase C's authenticated intent-only endpoint. No Firebase writes.
/// In a debug build, HTTP is allowed ONLY for Android emulator / USB loopback.
/// Hosted release builds must use HTTPS.
class HostedQwenAssistantService implements AssistantService {
  const HostedQwenAssistantService({
    required this.baseUrl,
    required this.idTokenProvider,
    this.client,
  });

  final String baseUrl;
  final FirebaseIdTokenProvider idTokenProvider;
  final http.Client? client;

  static const _timeout = Duration(seconds: 25);

  static Uri? _endpoint(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return null;
    }
    final localDebug = kDebugMode &&
        uri.scheme == 'http' &&
        const {'10.0.2.2', '127.0.0.1', 'localhost'}.contains(uri.host);
    if (uri.scheme != 'https' && !localDebug) return null;
    return uri.resolve('/v1/assistant/interpret');
  }

  @override
  Future<String> reply(String text, List<DeviceTelemetry>? telemetry) async =>
      (await interpretCommand(text)).message;

  Future<QwenInterpretation> interpretCommand(String text) async {
    final command = text.trim();
    if (command.isEmpty || command.length > 250) {
      return const QwenInterpretation('Enter one command (up to 250 characters). No device command sent.');
    }
    final endpoint = _endpoint(baseUrl);
    if (endpoint == null) {
      return const QwenInterpretation('AI backend URL is not configured securely. No device command sent.');
    }

    try {
      final token = await idTokenProvider();
      if (token == null || token.isEmpty) {
        return const QwenInterpretation('Sign in to Firebase before using Qwen. No device command sent.');
      }

      final body = jsonEncode({'text': command});
      final headers = <String, String>{
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };
      final response = await (client?.post(endpoint, headers: headers, body: body) ??
              http.post(endpoint, headers: headers, body: body))
          .timeout(_timeout);
      switch (response.statusCode) {
        case 200:
          if (response.bodyBytes.length > 65536) {
            return const QwenInterpretation('AI response is too large. No device command sent.');
          }
          final decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is! Map<String, dynamic>) {
            return const QwenInterpretation('Unexpected AI response. No device command sent.');
          }
          return _presentIntent(decoded);
        case 401:
          return const QwenInterpretation('Firebase session expired. Sign in again. No device command sent.');
        case 403:
          return const QwenInterpretation('Home access is not approved for this account. No device command sent.');
        case 422:
          return const QwenInterpretation('Use one short, clear command. No device command sent.');
        case 429:
          return const QwenInterpretation('AI request limit reached. Try again later. No device command sent.');
        default:
          return QwenInterpretation('AI backend unavailable (HTTP ${response.statusCode}). No device command sent.');
      }
    } on TimeoutException {
      return const QwenInterpretation('Qwen took too long to respond. No device command sent.');
    } on FormatException {
      return const QwenInterpretation('Unexpected AI response. No device command sent.');
    } catch (_) {
      // Never show API tokens, raw HTTP errors or backend exception details.
      return const QwenInterpretation('Unable to reach the AI backend. No device command sent.');
    }
  }

  static QwenInterpretation _presentIntent(Map<String, dynamic> payload) {
    // Fail closed: the server never executes a device command.
    if (payload['executed'] != false) {
      return const QwenInterpretation('Unexpected AI result. No device command sent.');
    }
    final device = payload['device_id'];
    final action = payload['action'];
    if (device == null && (action == 'clarify' || action == 'unsupported')) {
      final label = action == 'clarify'
          ? 'Please clarify your request.'
          : 'That request is not supported.';
      return QwenInterpretation('$label No device command sent.');
    }
    if (device is! String || action is! String) {
      return const QwenInterpretation('No supported device command was identified. No command sent.');
    }

    const deviceNames = <String, String>{
      'lighting': 'Living room lighting',
      'garage': 'Garage indicator LED',
      'climate': 'Fan',
      'door': 'Front door',
      'security': 'Security system',
    };
    const actionNames = <String, String>{
      'turn_on': 'Turn on',
      'turn_off': 'Turn off',
      'turn_on_outdoor': 'Turn on outdoor light',
      'turn_off_outdoor': 'Turn off outdoor light',
      'lock': 'Lock',
      'unlock': 'Unlock',
      'arm': 'Arm',
      'disarm': 'Disarm',
      'silence_alarm': 'Silence alarm',
    };
    const allowed = <String, Set<String>>{
      'lighting': {'turn_on', 'turn_off', 'turn_on_outdoor', 'turn_off_outdoor'},
      'garage': {'turn_on', 'turn_off'},
      'climate': {'turn_on', 'turn_off'},
      'door': {'lock', 'unlock'},
      'security': {'arm', 'disarm', 'silence_alarm'},
    };
    final deviceName = deviceNames[device];
    final actionName = actionNames[action];
    if (deviceName == null ||
        actionName == null ||
        !(allowed[device]?.contains(action) ?? false)) {
      return const QwenInterpretation('Unknown device/action. No device command sent.');
    }
    // Make the living-vs-outdoor distinction explicit, not implied by device ID.
    final target = action.endsWith('_outdoor') ? 'Outdoor lighting' : deviceName;
    final homeDevice = HomeDevice.values.byName(device);
    final sensitive = (device == 'door' && action == 'unlock') ||
        (device == 'security' && (action == 'disarm' || action == 'silence_alarm'));
    final confirmation = sensitive || payload['needs_confirmation'] == true
        ? 'This action would need confirmation. '
        : '';
    return QwenInterpretation(
      'Qwen understood: $actionName · $target.\n'
      '${confirmation}Preview only — no device command sent.',
      QwenIntent(homeDevice, action, '$actionName · $target',
          sensitive || payload['needs_confirmation'] == true),
    );
  }
}

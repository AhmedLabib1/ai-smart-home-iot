import '../models/device_telemetry.dart';
import '../models/home_models.dart';
import '../services/assistant_service.dart';

class AssistantDemoMessage {
  const AssistantDemoMessage(this.text, {this.fromUser = false, this.preview});

  final String text;
  final bool fromUser;
  final AssistantPreview? preview;
}

class AssistantPreview {
  const AssistantPreview(this.device, this.title, this.detail);
  final HomeDevice device;
  final String title;
  final String detail;
}

/// Local-only chat preview. This is not NLP, authorization or dispatch.
/// It has no command repository, network client or write access to devices.
class AssistantDemoSession {
  static const examples = [
    'Is the garage occupied?',
    'What is the temperature?',
    'Turn on the lights',
    'Is the front door locked?',
    'Is the security system armed?',
  ];

  static const _welcome = AssistantDemoMessage(
    'Hi! Ask about your home or try a command.',
  );
  final _messages = <AssistantDemoMessage>[_welcome];
  int generation = 0;

  List<AssistantDemoMessage> get messages => List.unmodifiable(_messages);

  void reset() {
    generation++;
    _messages
      ..clear()
      ..add(_welcome);
  }

  void addMessage(AssistantDemoMessage message) => _messages.add(message);

  bool send(String input, {required List<DeviceTelemetry>? devices}) {
    final text = input.trim();
    if (text.isEmpty || text.length > 500) return false;
    _messages.add(AssistantDemoMessage(text, fromUser: true));
    _messages.add(
      AssistantDemoMessage(MockAssistantService.response(text, devices)),
    );
    return true;
  }
}

class MockAssistantService implements AssistantService {
  const MockAssistantService({this.live = false});
  final bool live;

  @override
  Future<String> reply(String text, List<DeviceTelemetry>? telemetry) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));
    return response(text, telemetry, live: live);
  }

  static String response(
    String text,
    List<DeviceTelemetry>? devices, {
    bool live = false,
  }) {
    final phrase = text
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceFirst(RegExp(r'[.!?]+$'), '')
        .trim();

    DeviceTelemetry? findDevice(String id) {
      for (final device in devices ?? const <DeviceTelemetry>[]) {
        if (device.deviceId == id) return device;
      }
      return null;
    }

    final label = live ? '' : 'demo ';
    final unavailable = live
        ? 'That device reading is unavailable right now.'
        : 'That sample reading is not available right now.';
    switch (phrase) {
      case 'is the garage occupied':
      case 'is the garage empty':
      case 'garage status':
        final occupied = findDevice('garage')?.sensors['occupied'];
        return occupied == true
            ? 'The ${label}garage is occupied.'
            : occupied == false
            ? 'The ${label}garage is available.'
            : unavailable;
      case 'what is the temperature':
      case 'temperature':
        final temperature = findDevice('climate')?.sensors['temperature_c'];
        return temperature is num && temperature.isFinite
            ? 'The ${live ? 'latest' : 'sample'} temperature is $temperature °C.'
            : unavailable;
      case 'is the door closed':
      case 'door status':
        final closed = findDevice('door')?.sensors['door_closed'];
        return closed == true
            ? 'The ${label}door is closed.'
            : closed == false
            ? 'The ${label}door is open.'
            : unavailable;
      case 'is the front door locked':
      case 'is the door locked':
        return switch (findDevice('door')?.reported['lock_position']) {
          'locked' => 'The ${label}servo is in the locked position.',
          'unlocked' => 'The ${label}servo is in the unlocked position.',
          _ => unavailable,
        };
      case 'are the lights on':
      case 'lighting status':
        final lightsOn = findDevice('lighting')?.reported['led_on'];
        return lightsOn == true
            ? 'The ${label}lights are on.'
            : lightsOn == false
            ? 'The ${label}lights are off.'
            : unavailable;
      case 'is security armed':
      case 'is the security system armed':
      case 'security status':
        final armed = findDevice('security')?.reported['armed'];
        return armed == true
            ? 'The ${label}security system is armed.'
            : armed == false
            ? 'The ${label}security system is disarmed.'
            : unavailable;
      case 'turn on the lights':
      case 'turn off the lights':
      case 'turn on the fan':
      case 'turn off the fan':
      case 'turn on the garage led':
      case 'turn off the garage led':
        return live
            ? 'Use the device’s controls in the Devices tab to $phrase.'
            : 'Demo preview: $phrase. No command sent.';
      case 'unlock the door':
      case 'lock the door':
      case 'disarm security':
      case 'arm security':
      case 'silence the alarm':
        return live
            ? 'Open the device in the Devices tab to manage the door or security system.'
            : 'Security and door commands are unavailable from the demo assistant. '
                  'No command sent.';
      default:
        return live
            ? 'Try a status question like “Is the garage occupied?”'
            : 'I only match a few demo phrases for now. Try asking about '
                  'the garage or temperature. No command sent.';
    }
  }
}

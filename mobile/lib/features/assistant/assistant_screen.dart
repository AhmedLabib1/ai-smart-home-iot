import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/mock_repositories/assistant_demo_session.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/home_models.dart';
import '../../data/services/assistant_service.dart';
import '../../data/services/hosted_qwen_assistant_service.dart';
import '../face/face_door_unlock.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    required this.session,
    required this.service,
    required this.devices,
    this.live = false,
    this.aiPreview = false,
    this.commandController,
    this.active = true,
    this.directDemo = const bool.fromEnvironment('ATRIUM_ASSISTANT_DIRECT_DEMO'),
  });
  final AssistantDemoSession session;
  final AssistantService service;
  final List<DeviceTelemetry>? devices;
  final bool live;
  final bool aiPreview;
  final HomeController? commandController;
  final bool active;
  final bool directDemo;
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _inputFocus = FocusNode(debugLabel: 'assistant input');
  final _scroll = ScrollController();
  bool _waiting = false;
  bool _recording = false;
  String _voiceLocale = 'ar-EG';
  int _interactionEpoch = 0;
  static const _speech = MethodChannel('atrium/speech');

  bool get _execution => widget.aiPreview &&
      widget.commandController?.usesFirebase == true &&
      widget.service is HostedQwenAssistantService;

  // Direct execution is opt-in and limited to debug builds of the prototype.
  bool get _directDemo => kDebugMode && widget.directDemo && _execution;

  bool _current(AssistantDemoSession session, int generation) =>
      mounted && session == widget.session && generation == session.generation;

  Future<void> _voice() async {
    if (_waiting || _recording || !widget.active) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      showMessage(context, 'Use your keyboard microphone or type your command.');
      return;
    }
    final session = widget.session;
    final generation = session.generation;
    final epoch = _interactionEpoch;
    bool stillCurrent() => _current(session, generation) && widget.active &&
        epoch == _interactionEpoch;
    _inputFocus.unfocus();
    setState(() => _recording = true);
    String? spoken;
    try {
      final result = await _speech.invokeMethod<String>(
        'recognize', {'locale': _voiceLocale},
      );
      if (!mounted || !stillCurrent() || result == null) return;
      final text = result.trim();
      if (text.isEmpty || text.length > 250) {
        showMessage(context, 'Use one short command (up to 250 characters).');
        return;
      }
      // The external speech activity can return its final result just before
      // Flutter receives the resumed lifecycle event. Never dispatch while
      // the app is in the background, or after a tab/session change.
      for (var i = 0; i < 40 && stillCurrent() &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!stillCurrent() ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      spoken = text;
    } on PlatformException {
      if (mounted && stillCurrent()) {
        showMessage(context, 'Speech recognition unavailable. Use the keyboard microphone or type.');
      }
    } on MissingPluginException {
      if (mounted && stillCurrent()) {
        showMessage(context, 'Speech recognition unavailable. Use the keyboard microphone or type.');
      }
    } finally {
      if (mounted) setState(() => _recording = false);
    }
    if (spoken != null && stillCurrent()) {
      await _send(example: spoken, fromVoice: true);
    }
  }

  Future<String> _execute(
    QwenInterpretation interpretation,
    HomeController controller,
    AssistantDemoSession session,
    int generation,
    int epoch, {
    required bool fromVoice,
  }) async {
    final intent = interpretation.intent;
    if (intent == null) return interpretation.message;
    bool currentSession() => _current(session, generation) && widget.active &&
        epoch == _interactionEpoch &&
        identical(widget.commandController, controller) && _execution;
    bool validSession() => currentSession() &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!validSession()) return 'Request cancelled. No device command sent.';
    if (!controller.canSend(intent.device, intent.action)) {
      return 'Qwen understood: ${intent.label}.\n'
          'Device unavailable, busy, not approved or in Auto mode. No device command sent.';
    }
    // Normal builds retain confirmation for typed and sensitive voice commands.
    // The explicitly enabled debug demo accepts the original Send/mic action
    // instead of a second confirmation. Session and device checks still apply.
    final needsFace = intent.device == HomeDevice.door && intent.action == 'unlock';
    if (!needsFace && !_directDemo && (!fromVoice || intent.needsConfirmation)) {
      final age = Stopwatch()..start();
      final approved = await confirm(
        context,
        title: 'Confirm device command',
        detail: '${intent.label}\n\nThis will control a real device. '
            '${intent.needsConfirmation ? 'Security-sensitive action. ' : ''}'
            'Review the action before confirming. Approval expires after 60 seconds.',
        action: 'Confirm & execute',
      );
      if (!approved || !validSession() || age.elapsed >= const Duration(seconds: 60)) {
        return 'Request cancelled or expired. No device command sent.';
      }
    }
    if (!validSession()) return 'Request cancelled. No device command sent.';
    if (!controller.canSend(intent.device, intent.action)) {
      return 'Device no longer available or allowed. No device command sent.';
    }
    final CommandUpdate? result;
    if (needsFace) {
      if (!mounted) return 'Request cancelled. No device command sent.';
      _inputFocus.unfocus();
      final authorization = await requestFaceDoorUnlock(
        context, controller, stillActive: currentSession,
      );
      if (authorization.blocked case final reason?) return reason;
      result = authorization.command;
    } else {
      result = await controller.sendWithResult(intent.device, intent.action);
    }
    if (result == null) {
      return 'Command outcome unavailable. Check the device before trying again.';
    }
    if (result.delivery != Delivery.acknowledged) {
      return '${intent.label}\n${result.title}. '
          'Completion was not confirmed. Check Devices before trying again.';
    }
    // The ACK is exact; telemetry can arrive just after it. Never report an
    // observed state from an old sample or claim physical door verification.
    final timer = Stopwatch()..start();
    do {
      if (!validSession()) break;
      final sample = controller.device(intent.device);
      if (sample != null && controller.online(intent.device) &&
          sample.lastSeenMs >= result.request.createdAtMs &&
          intent.matchesReported(sample)) {
        return '${intent.label}\nDevice acknowledged the command. '
            'Latest telemetry matches the requested state.'
            '${intent.device == HomeDevice.door ? ' Door lock position is estimated, not physically verified.' : ''}';
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    } while (timer.elapsed < const Duration(seconds: 4));
    return '${intent.label}\nDevice acknowledged the command, but matching '
        'fresh telemetry has not been confirmed. Check Devices for the actual state.';
  }

  @override
  void didUpdateWidget(covariant AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active) {
      _interactionEpoch++;
      _inputFocus.unfocus();
    }
    if (oldWidget.session != widget.session) {
      _interactionEpoch++;
      _inputFocus.unfocus();
      _input.clear();
      _waiting = false;
    }
  }

  @override
  void dispose() {
    _inputFocus.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToLatest() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  Future<void> _send({String? example, bool fromVoice = false}) async {
    final text = (example ?? _input.text).trim();
    if (_waiting || _recording || !widget.active ||
        text.isEmpty ||
        text.length > (widget.aiPreview ? 250 : 500)) {
      return;
    }
    final session = widget.session;
    final generation = session.generation;
    final samples = widget.devices;
    final epoch = _interactionEpoch;
    _inputFocus.unfocus();
    setState(() {
      session.addMessage(AssistantDemoMessage(text, fromUser: true));
      _waiting = true;
      if (!fromVoice) _input.clear();
    });
    _scrollToLatest();
    String reply;
    try {
      final service = widget.service;
      final controller = widget.commandController;
      if (_execution && service is HostedQwenAssistantService && controller != null) {
        final interpretation = await service.interpretCommand(text);
        if (!_current(session, generation)) return;
        reply = await _execute(
          interpretation, controller, session, generation, epoch,
          fromVoice: fromVoice,
        );
      } else {
        reply = await service.reply(text, samples);
      }
    } catch (_) {
      reply = _execution
          ? 'Command outcome unavailable. Check Devices before trying again.'
          : 'The assistant preview is unavailable. Try again in a moment.';
    }
    if (!mounted ||
        session != widget.session ||
        generation != session.generation) {
      return;
    }
    setState(() {
      _waiting = false;
      session.addMessage(
        AssistantDemoMessage(
          reply,
          preview: widget.aiPreview ? null : _preview(reply, samples),
        ),
      );
    });
    _scrollToLatest();
  }

  AssistantPreview? _preview(String reply, List<DeviceTelemetry>? samples) {
    if (reply.startsWith('Demo preview:')) {
      final device = reply.contains('garage')
          ? HomeDevice.garage
          : reply.contains('fan')
          ? HomeDevice.climate
          : HomeDevice.lighting;
      return AssistantPreview(
        device,
        '${device.shortName} · ${reply.contains('turn on') ? 'Turn on' : 'Turn off'}',
        'Preview only · command unsent',
      );
    }
    for (final sample in samples ?? const []) {
      if (sample.deviceId == 'garage' &&
          reply.startsWith(
            widget.live ? 'The garage is' : 'The demo garage is',
          )) {
        return AssistantPreview(
          HomeDevice.garage,
          'Garage',
          sample.sensors['sensor_ok'] == false
              ? 'Ultrasonic unavailable · occupancy unknown'
              : '${sample.sensors['occupied'] == true ? 'Occupied' : 'Available'} · ${sample.sensors['distance_cm']} cm',
        );
      }
    }
    return null;
  }

  Future<void> _reset() async {
    if (_waiting || _recording) return;
    if (!await confirm(
          context,
          title: 'Reset conversation?',
          detail: 'Clear this conversation on your phone.',
          action: 'Reset chat',
        ) ||
        !mounted) {
      return;
    }
    setState(() {
      widget.session.reset();
      _input.clear();
      _waiting = false;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _bubble(AssistantDemoMessage message) {
    final colors = Theme.of(context).colorScheme;
    return Align(
      alignment: message.fromUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 292),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: message.fromUser
              ? colors.primaryContainer
              : colors.surfaceContainerLow,
          border: Border.all(
            color: message.fromUser
                ? Colors.transparent
                : colors.outlineVariant,
          ),
          borderRadius: BorderRadiusDirectional.only(
            topStart: const Radius.circular(16),
            topEnd: const Radius.circular(16),
            bottomStart: Radius.circular(message.fromUser ? 16 : 5),
            bottomEnd: Radius.circular(message.fromUser ? 5 : 16),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              message.text,
              style: TextStyle(
                color: message.fromUser
                    ? colors.onPrimaryContainer
                    : colors.onSurface,
              ),
            ),
            if (message.preview case final preview?) ...[
              const SizedBox(height: 8),
              SurfacePanel(
                muted: true,
                padding: const EdgeInsets.all(8),
                radius: 12,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconTile(preview.device.icon, size: 31),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            preview.title,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          Text(
                            preview.detail,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final messages = widget.session.messages;
    return Scaffold(
      appBar: pageBar(
        context,
        'Assistant',
        back: false,
        action: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.aiPreview)
              PopupMenuButton<String>(
                tooltip: 'Voice language',
                enabled: !_waiting && !_recording,
                initialValue: _voiceLocale,
                onSelected: (locale) => setState(() => _voiceLocale = locale),
                itemBuilder: (_) => const [
                  PopupMenuItem<String>(value: 'ar-EG', child: Text('العربية')),
                  PopupMenuItem<String>(value: 'en-US', child: Text('English')),
                ],
                icon: const Icon(Icons.language),
              ),
            RoundAction(
              icon: Icons.restart_alt,
              tooltip: 'Reset conversation',
              onPressed: messages.length > 1 && !_waiting && !_recording ? _reset : null,
            ),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 660),
            child: LayoutBuilder(
              builder: (context, viewport) {
                final compact = viewport.maxHeight < 400;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!compact)
                      Padding(
                        key: const ValueKey('assistant-header'),
                        padding: const EdgeInsets.fromLTRB(20, 7, 20, 6),
                        child: TileGroup([
                          DetailTile(
                            icon: Icons.auto_awesome_outlined,
                            title: widget.aiPreview
                                ? 'Qwen assistant'
                                : 'How can I help?',
                            subtitle: widget.aiPreview
                                ? (_execution ? 'Voice control · real devices' : 'Understand commands · no execution')
                                : 'Your home assistant',
                            trailing: StatusPill(
                              widget.aiPreview
                                  ? (_execution ? (_directDemo ? 'AI Demo' : 'AI Control') : 'AI Preview')
                                  : 'Demo',
                              tone: Mood.warning,
                            ),
                          ),
                        ]),
                      ),
                    Expanded(
                      key: const ValueKey('assistant-messages'),
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(20, 9, 20, 5),
                        children: [
                          if (!compact)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Center(
                                child: Text(
                                  widget.aiPreview
                                      ? (_execution ? 'Qwen command control' : 'Qwen intent preview')
                                      : 'Local conversation',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                            ),
                          for (final message in messages) _bubble(message),
                          if (_waiting)
                            Row(
                              children: [
                                SizedBox.square(
                                  dimension: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    widget.aiPreview
                                        ? (_execution ? 'Preparing or checking command…' : 'Asking Qwen…')
                                        : widget.live
                                            ? 'Checking the latest status…'
                                            : 'Preparing demo reply…',
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (!compact)
                      Padding(
                        key: const ValueKey('assistant-suggestions'),
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final suggestion
                                in widget.aiPreview
                                    ? [
                                        'ولع نور الصالة',
                                        'اطفي لمبة الجراج',
                                        'افتح الباب',
                                        if (_execution) 'ولع نور برا',
                                        if (_execution) 'شغل المروحة',
                                        if (_execution) 'فعل نظام الحماية',
                                      ]
                                    : messages.length == 1
                                        ? AssistantDemoSession.examples
                                        : AssistantDemoSession.examples.where(
                                            (prompt) =>
                                                prompt.contains('temperature') ||
                                                prompt.contains('door locked'),
                                          ))
                              ActionChip(
                                label: Text(
                                  suggestion,
                                  style: theme.textTheme.bodySmall,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                onPressed: _waiting || _recording ? null : () => _send(example: suggestion),
                              ),
                          ],
                        ),
                      ),
                    Padding(
                      key: const ValueKey('assistant-composer'),
                      padding: const EdgeInsets.fromLTRB(20, 5, 20, 5),
                      child: SurfacePanel(
                        radius: 28,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 2,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Voice input',
                              onPressed: _waiting || _recording
                                  ? null
                                  : widget.aiPreview
                                      ? _voice
                                      : () => showMessage(
                                          context,
                                          widget.live
                                              ? 'Use text to check device status.'
                                              : 'Voice processing is unavailable in this demo.',
                                        ),
                              icon: const Icon(
                                Icons.mic_none_rounded,
                                size: 20,
                              ),
                            ),
                            Expanded(
                              child: TextField(
                                key: const Key('assistant-input'),
                                controller: _input,
                                focusNode: _inputFocus,
                                enabled: !_waiting && !_recording,
                                maxLength: widget.aiPreview ? 250 : 500,
                                textInputAction: TextInputAction.send,
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (_) => _send(),
                                decoration: const InputDecoration(
                                  hintText: 'Ask about your home…',
                                  counterText: '',
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            IconButton.filled(
                              key: const Key('assistant-send'),
                              tooltip: 'Send message',
                              onPressed: _waiting || _recording || _input.text.trim().isEmpty
                                  ? null
                                  : () => _send(),
                              icon: const Icon(Icons.send_outlined, size: 18),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (!compact)
                      Padding(
                        key: const ValueKey('assistant-footer'),
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Text(
                          widget.aiPreview
                              ? (_execution
                                  ? (_directDemo
                                      ? 'Direct demo · unlock requires face'
                                      : 'Voice auto-sends · unlock requires face')
                                  : 'Qwen AI preview · no commands are sent')
                              : 'Mock assistant · voice unavailable',
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

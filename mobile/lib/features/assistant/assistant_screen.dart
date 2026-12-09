import 'package:flutter/material.dart';

import '../../core/widgets/home_widgets.dart';
import '../../data/mock_repositories/assistant_demo_session.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/home_models.dart';
import '../../data/services/assistant_service.dart';

class AssistantScreen extends StatefulWidget {
  const AssistantScreen({
    super.key,
    required this.session,
    required this.service,
    required this.devices,
    this.live = false,
  });
  final AssistantDemoSession session;
  final AssistantService service;
  final List<DeviceTelemetry>? devices;
  final bool live;
  @override
  State<AssistantScreen> createState() => _AssistantScreenState();
}

class _AssistantScreenState extends State<AssistantScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  bool _waiting = false;

  @override
  void didUpdateWidget(covariant AssistantScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != widget.session) {
      _input.clear();
      _waiting = false;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToLatest() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  Future<void> _send([String? example]) async {
    final text = (example ?? _input.text).trim();
    if (_waiting || text.isEmpty || text.length > 500) return;
    final session = widget.session;
    final generation = session.generation;
    final samples = widget.devices;
    setState(() {
      session.addMessage(AssistantDemoMessage(text, fromUser: true));
      _waiting = true;
      _input.clear();
    });
    _scrollToLatest();
    String reply;
    try {
      reply = await widget.service.reply(text, samples);
    } catch (_) {
      reply = 'The assistant preview is unavailable. Try again in a moment.';
    }
    if (!mounted ||
        session != widget.session ||
        generation != session.generation) {
      return;
    }
    setState(() {
      _waiting = false;
      session.addMessage(
        AssistantDemoMessage(reply, preview: _preview(reply, samples)),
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
          '${sample.sensors['occupied'] == true ? 'Occupied' : 'Available'} · ${sample.sensors['distance_cm']} cm',
        );
      }
    }
    return null;
  }

  Future<void> _reset() async {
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
        action: RoundAction(
          icon: Icons.restart_alt,
          tooltip: 'Reset conversation',
          onPressed: messages.length > 1 ? _reset : null,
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
                        padding: const EdgeInsets.fromLTRB(20, 7, 20, 6),
                        child: TileGroup([
                          DetailTile(
                            icon: Icons.auto_awesome_outlined,
                            title: 'How can I help?',
                            subtitle: 'Your home assistant',
                            trailing: const StatusPill(
                              'Demo',
                              tone: Mood.warning,
                            ),
                          ),
                        ]),
                      ),
                    Expanded(
                      child: ListView(
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(20, 9, 20, 5),
                        children: [
                          if (!compact)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Center(
                                child: Text(
                                  'Local conversation',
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
                                Text(
                                  widget.live
                                      ? 'Checking the latest status…'
                                      : 'Preparing demo reply…',
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (!compact)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          children: [
                            for (final suggestion
                                in messages.length == 1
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
                                onPressed: () => _send(suggestion),
                              ),
                          ],
                        ),
                      ),
                    Padding(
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
                              onPressed: () => showMessage(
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
                                maxLength: 500,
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
                              onPressed: _waiting || _input.text.trim().isEmpty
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
                        padding: const EdgeInsets.only(bottom: 9),
                        child: Text(
                          'Mock assistant · voice unavailable',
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

import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';

Future<bool> saveAutomation(
  BuildContext context,
  AutomationSettings settings,
) async {
  final issue = settings.validationError;
  if (issue != null) {
    final message = settings.device == HomeDevice.climate
        ? 'The fan ON threshold must be higher than the OFF threshold.'
        : settings.device == HomeDevice.lighting &&
              settings.schedule.on == settings.schedule.off
        ? 'Choose different times for switching on and off.'
        : 'Enter a value within the supported range.';
    showMessage(context, message);
    return false;
  }
  try {
    await HomeScope.of(context).save(settings);
    return true;
  } catch (_) {
    if (context.mounted) {
      showMessage(
        context,
        'Could not save settings. Check the device connection.',
      );
    }
    return false;
  }
}

String _number(double value, int decimals) =>
    value.toStringAsFixed(decimals).replaceFirst(RegExp(r'\.0+$'), '');

class ThresholdSlider extends StatefulWidget {
  const ThresholdSlider({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    this.icon,
    this.detail,
    this.decimals = 0,
    this.suffix = '',
    this.onSave,
    this.onDraft,
  });
  final String title;
  final String? detail;
  final IconData? icon;
  final double value;
  final double min;
  final double max;
  final int decimals;
  final String suffix;
  final ValueChanged<double>? onSave;
  final ValueChanged<double>? onDraft;
  @override
  State<ThresholdSlider> createState() => _ThresholdSliderState();
}

class _ThresholdSliderState extends State<ThresholdSlider> {
  double? _drag;
  @override
  Widget build(BuildContext context) {
    final input = _drag ?? widget.value;
    final enabled = widget.onSave != null || widget.onDraft != null;
    final label = '${_number(input, widget.decimals)}${widget.suffix}';
    final colors = Theme.of(context).colorScheme;
    return SurfacePanel(
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 1),
      child: Column(
        children: [
          Row(
            children: [
              if (widget.icon case final icon?) ...[
                IconTile(icon, size: 36),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (widget.detail != null)
                      Text(
                        widget.detail!,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              TextButton(
                onPressed: !enabled
                    ? null
                    : () async {
                        final edit = await showDialog<double>(
                          context: context,
                          builder: (_) => _NumberDialog(
                            title: widget.title,
                            value: input,
                            min: widget.min,
                            max: widget.max,
                            decimals: widget.decimals,
                          ),
                        );
                        if (edit != null && mounted) {
                          (widget.onSave ?? widget.onDraft)?.call(edit);
                        }
                      },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: colors.primary,
                  ),
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                '${_number(widget.min, widget.decimals)}${widget.suffix}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Expanded(
                child: Slider(
                  min: widget.min,
                  max: widget.max,
                  value: input.clamp(widget.min, widget.max),
                  label: label,
                  semanticFormatterCallback: (value) =>
                      '${widget.title} ${_number(value, widget.decimals)}${widget.suffix}',
                  onChanged: !enabled
                      ? null
                      : (next) {
                          final rounded = double.parse(
                            next.toStringAsFixed(widget.decimals),
                          );
                          if (widget.onDraft case final callback?) {
                            callback(rounded);
                          } else {
                            setState(() => _drag = rounded);
                          }
                        },
                  onChangeEnd: widget.onSave == null
                      ? null
                      : (next) {
                          setState(() => _drag = null);
                          widget.onSave!(
                            double.parse(next.toStringAsFixed(widget.decimals)),
                          );
                        },
                ),
              ),
              Text(
                '${_number(widget.max, widget.decimals)}${widget.suffix}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.decimals,
  });
  final String title;
  final double value;
  final double min;
  final double max;
  final int decimals;
  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  final _form = GlobalKey<FormState>();
  late final _text = TextEditingController(
    text: _number(widget.value, widget.decimals),
  );
  void _submit() {
    if (_form.currentState!.validate()) {
      Navigator.pop(context, double.parse(_text.text.trim()));
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    scrollable: true,
    content: Form(
      key: _form,
      child: TextFormField(
        controller: _text,
        autofocus: true,
        textInputAction: TextInputAction.done,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: '${widget.min}–${widget.max}'),
        onFieldSubmitted: (_) => _submit(),
        validator: (raw) {
          final value = double.tryParse((raw ?? '').trim());
          if (value == null ||
              !value.isFinite ||
              value < widget.min ||
              value > widget.max ||
              (widget.decimals == 0 && value != value.roundToDouble())) {
            return 'Enter a valid value in this range.';
          }
          return null;
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}

class ClimateThreshold extends StatelessWidget {
  const ClimateThreshold({
    super.key,
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    this.onSave,
  });
  final String title;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onSave;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.bodySmall),
        InkWell(
          onTap: onSave == null
              ? null
              : () async {
                  final wanted = await showDialog<double>(
                    context: context,
                    builder: (_) => _NumberDialog(
                      title: title,
                      value: value,
                      min: min,
                      max: max,
                      decimals: 1,
                    ),
                  );
                  if (wanted != null && context.mounted) onSave!(wanted);
                },
          child: Text(
            '${_number(value, 1)}°C',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
        const SizedBox(height: 5),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: IconButton(
                tooltip: 'Decrease $title',
                icon: const Icon(Icons.remove_rounded, size: 18),
                onPressed: onSave == null || value <= min
                    ? null
                    : () => onSave!((value - 1).clamp(min, max)),
              ),
            ),
            Expanded(
              child: IconButton(
                tooltip: 'Increase $title',
                icon: const Icon(Icons.add_rounded, size: 18),
                onPressed: onSave == null || value >= max
                    ? null
                    : () => onSave!((value + 1).clamp(min, max)),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class DoorSettings extends StatefulWidget {
  const DoorSettings({super.key, required this.initial});
  final AutomationSettings initial;
  @override
  State<DoorSettings> createState() => _DoorSettingsState();
}

class _DoorSettingsState extends State<DoorSettings> {
  late bool _enabled = widget.initial.automatic;
  late double _seconds = widget.initial.threshold;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final canEdit = state.canSave(HomeDevice.door);
    return Scaffold(
      appBar: pageBar(context, 'Door settings', subtitle: 'Smart door'),
      body: AtriumPage(
        children: [
          Intro(
            'Automatic locking',
            state.usesFirebase
                ? 'Configure the front door auto-lock.'
                : 'Configure the simulated front door behavior.',
            kicker: 'ACCESS SETTINGS',
          ),
          TileGroup([
            DetailTile(
              icon: Icons.lock_outline,
              title: 'Auto-lock enabled',
              subtitle: 'Apply when the door sensor is closed',
              trailing: Semantics(
                label: 'Auto-lock enabled',
                child: Switch(
                  value: _enabled,
                  onChanged: canEdit
                      ? (value) => setState(() => _enabled = value)
                      : null,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 10),
          ThresholdSlider(
            title: 'Auto-lock delay',
            value: _seconds,
            min: 5,
            max: 300,
            suffix: ' s',
            onDraft: canEdit
                ? (value) => setState(() => _seconds = value)
                : null,
          ),
          const SizedBox(height: 10),
          const FeedbackPanel(
            icon: Icons.shield_outlined,
            title: 'Door safety',
            detail:
                'The auto-lock timer follows the physical door sensor. The lock position is a servo estimate.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save settings'),
            onPressed: !canEdit
                ? null
                : () async {
                    final saved = await saveAutomation(
                      context,
                      widget.initial.copyWith(
                        automatic: _enabled,
                        threshold: _seconds,
                      ),
                    );
                    if (saved && context.mounted) Navigator.pop(context);
                  },
          ),
        ],
      ),
    );
  }
}

class LightingScheduleScreen extends StatefulWidget {
  const LightingScheduleScreen({super.key, required this.initial});
  final AutomationSettings initial;
  @override
  State<LightingScheduleScreen> createState() => _LightingScheduleScreenState();
}

class _LightingScheduleScreenState extends State<LightingScheduleScreen> {
  late LightingSchedule _schedule = widget.initial.schedule;

  Future<void> _choose(bool on) async {
    final current = on ? _schedule.on : _schedule.off;
    final chosen = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      helpText: on ? 'TURN ON · AFRICA/CAIRO' : 'TURN OFF · AFRICA/CAIRO',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (chosen != null && mounted) {
      final value = chosen.hour * 60 + chosen.minute;
      setState(
        () => _schedule = on
            ? _schedule.copyWith(on: value)
            : _schedule.copyWith(off: value),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final canEdit = state.canSave(HomeDevice.lighting);
    return Scaffold(
      appBar: pageBar(context, 'Lighting schedule', subtitle: 'Smart lighting'),
      body: AtriumPage(
        children: [
          const Intro(
            'Set the rhythm.',
            'Choose when the light turns on and off.',
            kicker: 'AUTOMATION',
          ),
          TileGroup([
            DetailTile(
              icon: Icons.calendar_today_outlined,
              title: 'Daily schedule',
              subtitle: 'Repeats every day',
              trailing: Semantics(
                label: 'Daily schedule enabled',
                child: Switch(
                  value: _schedule.enabled,
                  onChanged: canEdit
                      ? (value) => setState(
                          () => _schedule = _schedule.copyWith(enabled: value),
                        )
                      : null,
                ),
              ),
            ),
          ]),
          const SizedBox(height: 11),
          TwoUp(
            _TimeCard(
              'TURN ON',
              Icons.light_mode_outlined,
              _schedule.on,
              canEdit ? () => _choose(true) : null,
            ),
            _TimeCard(
              'TURN OFF',
              Icons.dark_mode_outlined,
              _schedule.off,
              canEdit ? () => _choose(false) : null,
            ),
          ),
          const SectionHeading('Daily timeline'),
          _ScheduleTimeline(_schedule),
          const SizedBox(height: 11),
          const TileGroup([
            DetailTile(
              icon: Icons.schedule,
              title: 'Time zone',
              subtitle: 'Africa/Cairo · local time',
              trailing: StatusPill('Fixed'),
            ),
          ]),
          const SizedBox(height: 10),
          const FeedbackPanel(
            icon: Icons.info_outline,
            title: 'Schedule takes priority',
            detail:
                'An enabled schedule overrides threshold automation. Overnight windows continue into the next day.',
          ),
          const SizedBox(height: 11),
          FilledButton.icon(
            icon: const Icon(Icons.check_rounded),
            label: const Text('Save schedule'),
            onPressed: !canEdit
                ? null
                : () async {
                    final saved = await saveAutomation(
                      context,
                      state.home
                          .settingsFor(HomeDevice.lighting)
                          .copyWith(schedule: _schedule),
                    );
                    if (saved && context.mounted) Navigator.pop(context);
                  },
          ),
        ],
      ),
    );
  }
}

class _TimeCard extends StatelessWidget {
  const _TimeCard(this.title, this.icon, this.minutes, this.onTap);
  final String title;
  final IconData icon;
  final int minutes;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    onTap: onTap,
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17),
            const SizedBox(width: 5),
            Flexible(
              child: Text(title, style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          clockLabel(minutes),
          style: Theme.of(context).textTheme.displaySmall,
        ),
        const SizedBox(height: 4),
        Text(
          MaterialLocalizations.of(context).formatTimeOfDay(
            TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );
}

class _ScheduleTimeline extends StatelessWidget {
  const _ScheduleTimeline(this.schedule);
  final LightingSchedule schedule;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final duration = (schedule.off - schedule.on) % 1440;
    final segments = schedule.on < schedule.off
        ? [(schedule.on, schedule.off)]
        : [(0, schedule.off), (schedule.on, 1440)];
    return SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 20,
              child: LayoutBuilder(
                builder: (context, area) => Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(color: colors.surfaceContainer),
                    ),
                    if (schedule.on != schedule.off)
                      for (final (begin, end) in segments)
                        Positioned(
                          left: area.maxWidth * begin / 1440,
                          width: area.maxWidth * (end - begin) / 1440,
                          top: 0,
                          bottom: 0,
                          child: ColoredBox(
                            color: AppTheme.brass(
                              context,
                            ).withValues(alpha: schedule.enabled ? 1 : .50),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 5),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 4,
            children: [
              for (final time in ['00:00', '06:00', '12:00', '18:00', '24:00'])
                Text(
                  time,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(fontSize: 10),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${schedule.enabled ? 'Light on' : 'Preview'} · ${_number(duration / 60, 2)} hours daily',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

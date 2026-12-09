import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';
import '../devices/device_screen.dart';

enum _AlertView { all, security, devices }

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  _AlertView _view = _AlertView.all;
  EventCategory? _category;
  bool _unreadOnly = false;

  void _filter() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Filter alerts',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final category in <EventCategory?>[
                      null,
                      ...EventCategory.values,
                    ])
                      ChoiceChip(
                        label: Text(category?.label ?? 'All categories'),
                        selected: _category == category,
                        onSelected: (_) {
                          setState(() {
                            _category = category;
                            _view = _AlertView.all;
                          });
                          update(() {});
                        },
                      ),
                  ],
                ),
                SwitchListTile(
                  title: const Text('Unread only'),
                  value: _unreadOnly,
                  onChanged: (value) {
                    setState(() => _unreadOnly = value);
                    update(() {});
                  },
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(sheet),
                    child: const Text('Show alerts'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final groups = <DateTime, List<HomeEvent>>{};
    for (final event in state.home.events) {
      final matches = _category != null
          ? event.category == _category
          : switch (_view) {
              _AlertView.all => true,
              _AlertView.security => event.category == EventCategory.security,
              _AlertView.devices =>
                event.category == EventCategory.devices ||
                    event.category == EventCategory.activity,
            };
      if (!matches || (_unreadOnly && state.read(event))) continue;
      (groups[DateUtils.dateOnly(event.time.toLocal())] ??= []).add(event);
    }
    final today = DateUtils.dateOnly(state.clock().toLocal());
    return Scaffold(
      appBar: pageBar(
        context,
        'Alerts',
        back: false,
        action: RoundAction(
          icon: Icons.tune,
          tooltip: 'Filter alerts',
          onPressed: _filter,
        ),
      ),
      body: AtriumPage(
        storageKey: 'alerts',
        children: [
          const Intro(
            'Stay in the know.',
            'Events from your connected home.',
            kicker: 'HOME ACTIVITY',
          ),
          SegmentRow(
            options: const {
              _AlertView.all: 'All',
              _AlertView.security: 'Security',
              _AlertView.devices: 'Devices',
            },
            selected: _view,
            onChanged: (value) => setState(() {
              _view = value;
              _category = null;
            }),
          ),
          if (_category != null || _unreadOnly)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                [
                  if (_category != null) _category!.label,
                  if (_unreadOnly) 'Unread only',
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (groups.isEmpty) ...[
            const SizedBox(height: 12),
            const FeedbackPanel(
              icon: Icons.notifications_none,
              title: 'You’re all caught up',
              detail: 'No events match these filters.',
            ),
          ],
          for (final (i, group) in groups.entries.indexed) ...[
            SectionHeading(
              group.key == today
                  ? 'Today'
                  : group.key ==
                        DateTime(today.year, today.month, today.day - 1)
                  ? 'Yesterday'
                  : MaterialLocalizations.of(
                      context,
                    ).formatShortDate(group.key),
              action: i == 0 && state.unread > 0 ? 'Mark all read' : null,
              onTap: state.markAllRead,
            ),
            TileGroup([
              for (final event in group.value) EventRow(event: event),
            ]),
          ],
          const SizedBox(height: 10),
          FeedbackPanel(
            icon: Icons.info_outline,
            title: state.usesFirebase ? 'In-app alerts' : 'Local demo events',
            detail: state.usesFirebase
                ? 'The latest 100 events are loaded from Firebase. Read status is kept for this session.'
                : 'Push notification delivery is unavailable.',
          ),
        ],
      ),
    );
  }
}

class EventRow extends StatelessWidget {
  const EventRow({super.key, required this.event, this.compact = false});
  final HomeEvent event;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final read = state.read(event);
    return DetailTile(
      icon: _eventIcon(event),
      title: event.title,
      subtitle: compact
          ? null
          : '${event.category.label} · ${_time(context, event.time)}',
      tone: event.urgent ? Mood.danger : Mood.warning,
      trailing: !read
          ? Icon(
              Icons.circle,
              size: 7,
              semanticLabel: 'Unread',
              color: Theme.of(context).colorScheme.primary,
            )
          : compact
          ? Text(
              _time(context, event.time),
              style: Theme.of(context).textTheme.bodySmall,
            )
          : StatusPill(
              event.category == EventCategory.access
                  ? 'Access'
                  : event.category.label,
            ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AlertDetailScreen(event: event),
        ),
      ),
    );
  }
}

IconData _eventIcon(HomeEvent event) {
  if (event.title.toLowerCase().contains('motion')) {
    return Icons.directions_walk_rounded;
  }
  if (event.category == EventCategory.devices) return Icons.wifi_rounded;
  if (event.category == EventCategory.access) return Icons.lock_outline;
  return event.device.icon;
}

String _time(BuildContext context, DateTime instant) =>
    MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(instant.toLocal()));

class AlertDetailScreen extends StatelessWidget {
  const AlertDetailScreen({super.key, required this.event});
  final HomeEvent event;

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final read = state.read(event);
    final motion = event.title.toLowerCase().contains('motion');
    return Scaffold(
      appBar: pageBar(context, 'Alert details'),
      body: AtriumPage(
        children: [
          Intro(
            event.title,
            '${formattedTime(context, event.time)} · ${state.usesFirebase ? 'Firebase' : 'local demo'}',
            kicker: '${event.category.label.toUpperCase()} / EVENT',
          ),
          SurfacePanel(
            child: Column(
              children: [
                const SizedBox(height: 14),
                IconTile(
                  _eventIcon(event),
                  size: 80,
                  tone: event.urgent ? Mood.danger : Mood.warning,
                ),
                const SizedBox(height: 12),
                Text(
                  motion ? 'Motion event' : event.category.label,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 4),
                StatusPill(
                  event.urgent ? 'Requires attention' : 'Demo event',
                  tone: event.urgent ? Mood.danger : Mood.warning,
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
          const SectionHeading('Event details'),
          TileGroup([
            DetailTile(
              icon: event.device.icon,
              title: 'Source',
              subtitle: event.device.label,
              trailing: const StatusPill('Demo', tone: Mood.warning),
            ),
            if (motion)
              DetailTile(
                icon: Icons.directions_walk_outlined,
                title: 'Motion detected',
                subtitle: event.title.contains('cleared') ? 'No' : 'Yes',
              ),
            if (event.title == 'Motion while armed')
              const DetailTile(
                icon: Icons.shield_outlined,
                title: 'Security mode',
                subtitle: 'Armed at time of event',
              ),
            DetailTile(
              icon: Icons.schedule_outlined,
              title: 'Recorded at',
              subtitle: formattedTime(context, event.time),
            ),
          ]),
          const SizedBox(height: 9),
          FeedbackPanel(
            icon: Icons.info_outline,
            title: 'Simulated event',
            detail: event.details,
          ),
          const SizedBox(height: 9),
          FilledButton.icon(
            onPressed: read ? null : () => state.markRead(event),
            icon: const Icon(Icons.check_rounded),
            label: Text(read ? 'Read' : 'Mark as read'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => openDevice(context, event.device),
            icon: Icon(event.device.icon),
            label: Text('Open ${event.device.label}'),
          ),
        ],
      ),
    );
  }
}

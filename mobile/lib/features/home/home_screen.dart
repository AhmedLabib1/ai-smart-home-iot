import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/home_models.dart';
import '../devices/device_screen.dart';
import '../devices/monitor_screen.dart';
import 'alerts_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.name,
    required this.onDevices,
    required this.onAlerts,
    required this.onProfile,
  });
  final String name;
  final VoidCallback onDevices;
  final VoidCallback onAlerts;
  final VoidCallback onProfile;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final theme = Theme.of(context);
    final climate = state.device(HomeDevice.climate);
    final security = state.device(HomeDevice.security);
    final lightsOn =
        state.device(HomeDevice.lighting)?.reported['led_on'] == true;
    final armed = security?.reported['armed'] == true;
    final alarm = security?.reported['alarm_on'] == true;
    final securityStatus = !state.online(HomeDevice.security)
        ? 'Security offline'
        : alarm
        ? 'Alarm active'
        : armed
        ? 'Armed'
        : 'Disarmed';
    final greeting = switch (state.clock().toLocal().hour) {
      < 12 => 'Good morning',
      < 18 => 'Good afternoon',
      _ => 'Good evening',
    };
    final firstName = name.trim().split(RegExp(r'\s+')).first;
    return SafeArea(
      bottom: false,
      child: TelemetryGate(
        child: AtriumPage(
          storageKey: 'home',
          top: 18,
          children: [
            Row(
              children: [
                Expanded(
                  child: Intro(
                    '$greeting, $firstName.',
                    'Your home, at a glance.',
                    kicker: state.usesFirebase
                        ? (state.isConnected
                              ? 'FIREBASE CONNECTED'
                              : 'FIREBASE OFFLINE')
                        : 'YOUR HOME / DEMO',
                  ),
                ),
                IconButton(
                  onPressed: onProfile,
                  tooltip: 'Open profile',
                  icon: AvatarBadge(name),
                ),
              ],
            ),
            PhotoHero(
              photo: 'living_room',
              height: 180,
              header: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 5,
                children: [
                  const StatusPill('Atrium Home', onPhoto: true),
                  StatusPill(
                    '${state.onlineCount} online',
                    onPhoto: true,
                    dot: true,
                    tone: Mood.good,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Eyebrow(
                    state.online(HomeDevice.climate)
                        ? 'HOME CLIMATE'
                        : 'LAST HOME CLIMATE',
                    onPhoto: true,
                  ),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 13,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      PhotoTitle(
                        climate == null
                            ? '—'
                            : '${climate.sensors['temperature_c']}°',
                        size: 47,
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _PhotoReading(
                            Icons.water_drop_outlined,
                            climate == null
                                ? '—'
                                : '${climate.sensors['humidity_pct']}%',
                          ),
                          _PhotoReading(Icons.shield_outlined, securityStatus),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SectionHeading('Quick actions'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _QuickAction(
                    Icons.lightbulb_outline,
                    state.pending(HomeDevice.lighting)
                        ? 'Living pending'
                        : lightsOn
                        ? 'Living off'
                        : 'Living on',
                    !state.home.settingsFor(HomeDevice.lighting).automatic &&
                            state.canSend(
                              HomeDevice.lighting,
                              lightsOn ? 'turn_off' : 'turn_on',
                            )
                        ? () => state.send(
                            HomeDevice.lighting,
                            lightsOn ? 'turn_off' : 'turn_on',
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickAction(
                    Icons.lock_outline,
                    'Front door',
                    () => openDevice(context, HomeDevice.door),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _QuickAction(
                    Icons.shield_outlined,
                    'Security',
                    () => openDevice(context, HomeDevice.security),
                  ),
                ),
              ],
            ),
            if (state.command(HomeDevice.lighting) case final command?) ...[
              const SizedBox(height: 8),
              CommandPanel(command),
            ],
            SectionHeading(
              'Your devices',
              action: 'View all ›',
              onTap: onDevices,
            ),
            const HomeDeviceGrid(),
            SectionHeading(
              'Recent activity',
              action: 'View alerts',
              onTap: onAlerts,
            ),
            if (state.home.events.isEmpty)
              Text('No activity yet', style: theme.textTheme.bodySmall)
            else
              TileGroup([
                for (final event in state.home.events.take(2))
                  EventRow(event: event, compact: true),
              ]),
          ],
        ),
      ),
    );
  }
}

class _PhotoReading extends StatelessWidget {
  const _PhotoReading(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: const Color(0xFFFFF8EB)),
      const SizedBox(width: 5),
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: Color(0xFFFFF8EB)),
      ),
    ],
  );
}

class _QuickAction extends StatelessWidget {
  const _QuickAction(this.icon, this.label, this.onTap);
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => SurfacePanel(
    radius: 15,
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
    onTap: onTap,
    child: SizedBox(
      width: double.infinity,
      child: Column(
        children: [
          Icon(
            icon,
            size: 20,
            color: onTap == null
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : Theme.of(context).colorScheme.onPrimaryContainer,
          ),
          const SizedBox(height: 5),
          Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    ),
  );
}

class HomeDeviceGrid extends StatelessWidget {
  const HomeDeviceGrid({
    super.key,
    this.devices = HomeDevice.values,
    this.directory = false,
  });
  final List<HomeDevice> devices;
  final bool directory;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    return LayoutBuilder(
      builder: (context, size) {
        final scale = MediaQuery.textScalerOf(context).scale(14);
        final columns = size.maxWidth >= 310 && scale <= 20 ? 2 : 1;
        const gap = 8.0;
        final width = (size.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final id in devices)
              SizedBox(
                width: id == HomeDevice.security ? size.maxWidth : width,
                child: _DeviceCard(
                  id: id,
                  sample: state.device(id),
                  online: state.online(id),
                  directory: directory,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.id,
    required this.sample,
    required this.online,
    required this.directory,
  });
  final HomeDevice id;
  final DeviceTelemetry? sample;
  final bool online;
  final bool directory;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = switch (id) {
      HomeDevice.door => id.label,
      HomeDevice.security => directory ? id.label : id.shortName,
      _ => id.shortName,
    };
    final reading = deviceReading(id, sample);
    final height = directory ? 148.0 : 94.0;
    if (id == HomeDevice.security) {
      return TileGroup([
        DetailTile(
          icon: id.icon,
          title: title,
          subtitle: online ? reading : 'Offline · $reading',
          trailing: const Icon(Icons.arrow_outward, size: 16),
          onTap: () => openDevice(context, id),
        ),
      ]);
    }
    if (id.photo case final photo?) {
      return Semantics(
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: () => openDevice(context, id),
            child: PhotoHero(
              photo: photo,
              height: height,
              radius: 17,
              offline: !online,
              header: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEE2D0),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: SizedBox.square(
                      dimension: 31,
                      child: Icon(
                        id.icon,
                        size: 18,
                        color: const Color(0xFF704315),
                      ),
                    ),
                  ),
                  Icon(
                    Icons.circle,
                    size: 7,
                    color: online
                        ? const Color(0xFFCBD6B8)
                        : const Color(0xFFE49A8F),
                    semanticLabel: online ? 'Online' : 'Offline',
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: const Color(0xFFFFF9ED),
                    ),
                  ),
                  Text(
                    online ? reading : 'Offline · $reading',
                    style: const TextStyle(
                      color: Color(0xFFF5E7D6),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return SurfacePanel(
      onTap: () => openDevice(context, id),
      radius: 17,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: height - 24),
        child: IntrinsicHeight(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconTile(id.icon, size: 32),
                  const Spacer(),
                  const Icon(Icons.arrow_outward, size: 15),
                ],
              ),
              const Spacer(),
              Text(title, style: theme.textTheme.titleSmall),
              Text(
                online ? reading : 'Offline · $reading',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String deviceReading(HomeDevice id, DeviceTelemetry? device) {
  if (device == null) return 'Reading unavailable';
  final sensor = device.sensors;
  final report = device.reported;
  return switch (id) {
    HomeDevice.door => switch (report['lock_position']) {
      'locked' => 'Closed · locked (servo)',
      'unlocked' => 'Opened · unlocked (servo)',
      _ => 'Position unknown · servo',
    },
    HomeDevice.garage => sensor['sensor_ok'] == false
        ? 'Ultrasonic unavailable · occupancy unknown'
        : '${sensor['occupied'] == true ? 'Occupied' : 'Available'} · ${sensor['distance_cm']} cm',
    HomeDevice.lighting =>
      'Living ${report['led_on'] == true ? 'on' : 'off'} · '
      'Outdoor ${report['outdoor_led_on'] is bool ? (report['outdoor_led_on'] == true ? 'on' : 'off') : '—'}',
    HomeDevice.climate =>
      '${sensor['temperature_c']}°C · ${sensor['humidity_pct']}%',
    HomeDevice.security =>
      report['alarm_on'] == true
          ? 'Alarm active'
          : report['armed'] == true
          ? 'Armed · ${sensor['motion_detected'] == true ? 'motion' : 'no motion'}'
          : 'Disarmed',
  };
}

enum _ConnectionFilter { all, online, offline }

class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});
  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  _ConnectionFilter _filter = _ConnectionFilter.all;
  bool _searching = false;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final devices = HomeDevice.values
        .where(
          (id) =>
              (_filter == _ConnectionFilter.all ||
                  (_filter == _ConnectionFilter.online) == state.online(id)) &&
              '${id.label} ${id.shortName} ${id.location}'
                  .toLowerCase()
                  .contains(_search.trim().toLowerCase()),
        )
        .toList();
    return Scaffold(
      appBar: pageBar(
        context,
        'Devices',
        subtitle: '5 devices',
        back: false,
        action: RoundAction(
          icon: _searching ? Icons.close_rounded : Icons.search_rounded,
          tooltip: _searching ? 'Close device search' : 'Search devices',
          onPressed: () => setState(() {
            _searching = !_searching;
            _search = '';
          }),
        ),
      ),
      body: TelemetryGate(
        child: AtriumPage(
          storageKey: 'devices',
          children: [
            const Intro(
              'Your devices',
              'All five smart home subsystems.',
              kicker: 'CONNECTED HOME',
            ),
            if (_searching) ...[
              TextField(
                autofocus: true,
                onChanged: (value) => setState(() => _search = value),
                decoration: const InputDecoration(labelText: 'Search devices'),
              ),
              const SizedBox(height: 10),
            ],
            TwoUp(
              MetricTile(
                'Connected',
                '${state.onlineCount}',
                icon: Icons.wifi,
                muted: true,
              ),
              MetricTile(
                'Offline',
                '${HomeDevice.values.length - state.onlineCount}',
                icon: Icons.monitor_heart_outlined,
                muted: true,
              ),
            ),
            const SizedBox(height: 11),
            SegmentRow(
              options: const {
                _ConnectionFilter.all: 'All',
                _ConnectionFilter.online: 'Online',
                _ConnectionFilter.offline: 'Offline',
              },
              selected: _filter,
              onChanged: (value) => setState(() => _filter = value),
            ),
            const SizedBox(height: 10),
            if (devices.isEmpty)
              const FeedbackPanel(
                icon: Icons.search_off,
                title: 'No matching devices',
              )
            else
              HomeDeviceGrid(devices: devices, directory: true),
            const SizedBox(height: 12),
            TileGroup([
              DetailTile(
                icon: Icons.monitor_heart_outlined,
                title: 'Device monitoring',
                subtitle: 'Heartbeats, status and errors',
                onTap: () => openMonitor(context),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/mock_repositories/mock_device_repository.dart';
import '../../data/mock_repositories/mock_scenario.dart';
import '../../data/models/home_models.dart';
import 'settings_screen.dart' show confirmReset;

class DemoControlsScreen extends StatefulWidget {
  const DemoControlsScreen({
    super.key,
    required this.simulator,
    required this.onReset,
  });
  final MockDeviceRepository simulator;
  final VoidCallback onReset;
  @override
  State<DemoControlsScreen> createState() => _DemoControlsScreenState();
}

class _DemoControlsScreenState extends State<DemoControlsScreen> {
  static const outcomes = {
    MockScenario.completed: 'Success',
    MockScenario.failed: 'Failed',
    MockScenario.rejected: 'Rejected',
    MockScenario.noAck: 'Timeout',
  };

  Future<void> _connections() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: AtriumPage(
        children: [
          const Intro(
            'Device connection',
            'Pause or resume simulated heartbeats.',
          ),
          TileGroup([
            for (final device in HomeDevice.values)
              _ConnectionTile(device, widget.simulator),
          ]),
        ],
      ),
    ),
  );

  Future<void> _presets() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (sheet) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Room temperature',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              for (final (label, value) in [
                ('Cool to 26°C', 26.0),
                ('Set to 29°C', 29.0),
                ('Heat to 32°C', 32.0),
              ])
                TextButton(
                  onPressed: () {
                    widget.simulator.simulateTemperature(value);
                    Navigator.pop(sheet);
                  },
                  child: Text(label),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<void> _chooseOutcome() async {
    final next = await showModalBottomSheet<MockScenario>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Intro(
                  'Next command outcome',
                  'Applies to subsequent manual commands.',
                ),
                TileGroup([
                  for (final outcome in outcomes.entries)
                    DetailTile(
                      icon: Icons.adjust_rounded,
                      title: outcome.value,
                      subtitle: outcome.key == MockScenario.noAck
                          ? 'No acknowledgment within 10 seconds'
                          : null,
                      onTap: () => Navigator.pop(sheet, outcome.key),
                    ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
    if (mounted && next != null) {
      setState(() => widget.simulator.scenario = next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final demo = widget.simulator;
    final occupied =
        state.device(HomeDevice.garage)?.sensors['occupied'] == true;
    final temperature =
        (state.device(HomeDevice.climate)?.sensors['temperature_c'] as num?)
            ?.toDouble();
    final raw = state.device(HomeDevice.lighting)?.sensors['light_raw'] as int?;
    final dark =
        raw != null &&
        raw < state.home.settingsFor(HomeDevice.lighting).threshold;
    final motion =
        state.device(HomeDevice.security)?.sensors['motion_detected'] == true;
    final closed =
        state.device(HomeDevice.door)?.sensors['door_closed'] == true;
    return Scaffold(
      appBar: pageBar(context, 'Demo controls'),
      body: AtriumPage(
        children: [
          const Intro(
            'Try a scenario.',
            'Changes update the entire demo in real time.',
            kicker: 'SIMULATION LAB',
          ),
          const SectionHeading('Simulated sensors'),
          TileGroup([
            DetailTile(
              icon: HomeDevice.garage.icon,
              title: 'Garage occupancy',
              subtitle: occupied
                  ? 'Vehicle is present'
                  : 'Parking bay is clear',
              trailing: _ScenarioAction(
                occupied ? 'Leave' : 'Arrive',
                occupied ? 'Car leaves' : 'Car arrives',
                state.online(HomeDevice.garage)
                    ? () => demo.simulateGarageDistance(occupied ? 65 : 15.4)
                    : null,
              ),
            ),
            DetailTile(
              icon: HomeDevice.climate.icon,
              title: 'Room temperature',
              subtitle: temperature == null
                  ? 'Unavailable'
                  : '${temperature.toStringAsFixed(1)}°C',
              onTap: state.online(HomeDevice.climate) ? _presets : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (change, icon, label) in [
                    (-1, Icons.remove, 'Lower temperature'),
                    (1, Icons.add, 'Raise temperature'),
                  ])
                    IconButton(
                      icon: Icon(icon, size: 17),
                      tooltip: label,
                      onPressed:
                          temperature == null ||
                              !state.online(HomeDevice.climate)
                          ? null
                          : () => demo.simulateTemperature(
                              (temperature + change).clamp(-10.0, 80.0),
                            ),
                    ),
                ],
              ),
            ),
            DetailTile(
              icon: HomeDevice.lighting.icon,
              title: 'Ambient light',
              subtitle: raw == null
                  ? 'Unavailable'
                  : '$raw raw · ${dark ? 'dark' : 'bright'}',
              trailing: _ScenarioAction(
                dark ? 'Bright' : 'Dark',
                dark ? 'Room bright' : 'Room dark',
                state.online(HomeDevice.lighting)
                    ? () => demo.simulateLight(dark ? 1100 : 180)
                    : null,
              ),
            ),
            DetailTile(
              icon: Icons.directions_walk,
              title: 'Motion detection',
              subtitle: motion ? 'Motion present' : 'No motion',
              trailing: _ScenarioAction(
                motion ? 'Clear' : 'Trigger',
                motion ? 'Clear motion' : 'Detect motion',
                state.online(HomeDevice.security)
                    ? () => demo.simulateMotion(!motion)
                    : null,
              ),
            ),
            DetailTile(
              icon: HomeDevice.door.icon,
              title: 'Door sensor',
              subtitle: closed ? 'Closed' : 'Open',
              trailing: _ScenarioAction(
                closed ? 'Open' : 'Close',
                closed ? 'Door opens' : 'Door closes',
                state.online(HomeDevice.door)
                    ? () => demo.simulateDoor(!closed)
                    : null,
              ),
            ),
          ]),
          const SectionHeading('Connections & commands'),
          TileGroup([
            DetailTile(
              icon: Icons.wifi,
              title: 'Device connection',
              subtitle: 'Choose a device to disconnect',
              onTap: _connections,
            ),
            DetailTile(
              icon: Icons.check_rounded,
              title: 'Next command outcome',
              subtitle: outcomes[demo.scenario],
              onTap: _chooseOutcome,
            ),
          ]),
          const SizedBox(height: 9),
          SegmentRow(
            options: outcomes,
            selected: demo.scenario,
            onChanged: (value) => setState(() => demo.scenario = value),
          ),
          const SizedBox(height: 9),
          const FeedbackPanel(
            icon: Icons.info_outline,
            title: 'Local simulation only',
            detail: 'The controls affect the shared demo state on this phone.',
          ),
          const SizedBox(height: 9),
          OutlinedButton.icon(
            onPressed: () async {
              await confirmReset(context, widget.onReset);
              if (mounted) setState(() {});
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Reset demo data'),
          ),
        ],
      ),
    );
  }
}

class _ConnectionTile extends StatelessWidget {
  const _ConnectionTile(this.device, this.simulator);
  final HomeDevice device;
  final MockDeviceRepository simulator;
  @override
  Widget build(BuildContext context) {
    final online = HomeScope.of(context).online(device);
    return DetailTile(
      icon: device.icon,
      title: device.label,
      subtitle: online ? 'Publishing heartbeats' : 'Heartbeat missed',
      trailing: Semantics(
        label: '${device.shortName} connection',
        child: Switch(
          value: online,
          onChanged: (value) => simulator.setConnected(device, value),
        ),
      ),
    );
  }
}

class _ScenarioAction extends StatelessWidget {
  const _ScenarioAction(this.label, this.tooltip, this.onTap);
  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        padding: const EdgeInsets.symmetric(horizontal: 9),
      ),
      child: Text(label),
    ),
  );
}

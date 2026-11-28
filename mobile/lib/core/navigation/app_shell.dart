import 'package:flutter/material.dart';

import '../../data/mock_repositories/garage_demo_controls.dart';
import '../../data/mock_repositories/mock_scenario.dart';
import '../../data/models/device_command.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/services/command_repository.dart';
import '../../data/services/device_repository.dart';
import '../../features/assistant/assistant_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/garage/garage_screen.dart';
import '../widgets/device_card.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.repository,
    required this.onThemeChanged,
    required this.onExitDemo,
    this.commands,
    this.garageDemo,
    this.onScenarioChanged,
  });

  final DeviceRepository repository;
  final ValueChanged<bool> onThemeChanged;
  final VoidCallback onExitDemo;
  final CommandRepository? commands;
  final GarageDemoControls? garageDemo;
  final ValueChanged<MockScenario>? onScenarioChanged;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selected = 0;
  late Stream<List<DeviceTelemetry>> _devices;
  int _sequence = 0;
  bool _pending = false;
  DeviceCommand? _command;
  DeviceAck? _ack;
  String? _problem;
  MockScenario _scenario = MockScenario.completed;

  @override
  void initState() {
    super.initState();
    _devices = widget.repository.watchDevices();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _devices = widget.repository.watchDevices();
    }
  }

  void _select(int index) => setState(() => _selected = index);

  // This path is wired only to the in-memory demo service by main.dart.
  Future<void> _sendIndicator(bool on) async {
    final commands = widget.commands;
    if (commands == null ||
        _pending ||
        widget.garageDemo?.garageSettings.autoEnabled != false) {
      return;
    }
    final now = DateTime.now();
    final command = DeviceCommand(
      commandId: 'demo_${now.microsecondsSinceEpoch}_${++_sequence}',
      deviceId: 'garage',
      action: on ? 'turn_on' : 'turn_off',
      requestedBy: 'demo-user',
      createdAtMs: now.millisecondsSinceEpoch,
      // Proposed 10-second window, used only in this mock implementation.
      expiresAtMs: now.add(const Duration(seconds: 10)).millisecondsSinceEpoch,
    );
    setState(() {
      _pending = true;
      _command = command;
      _ack = null;
      _problem = null;
    });
    DeviceAck? ack;
    String? problem;
    try {
      final result = await commands
          .submit(command)
          .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (result == null) {
        problem = 'Timeout — no simulated ACK received.';
      } else if (!result.matches(command)) {
        problem = 'No confirmation — ACK did not match the command.';
      } else {
        ack = result;
      }
    } catch (_) {
      problem = 'Command service error — no confirmation.';
    }
    if (!mounted) return;
    setState(() {
      _pending = false;
      _ack = ack;
      _problem = problem;
    });
  }

  void _changeGarageMode(bool enabled) {
    final demo = widget.garageDemo;
    if (demo == null ||
        _pending ||
        demo.garageSettings.autoEnabled == enabled) {
      return;
    }
    demo.setGarageAutoEnabled(enabled);
    setState(() {
      // A previous manual ACK is not evidence of an automatic transition.
      _command = null;
      _ack = null;
      _problem = null;
    });
  }

  void _simulateGarageDistance(double distanceCm) {
    if (_pending) return;
    widget.garageDemo?.simulateGarageDistance(distanceCm);
  }

  void _openDevice(DeviceTelemetry device) {
    if (device.deviceId == 'garage') {
      _select(1);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(deviceTitle(device.deviceId))),
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Sample: ${deviceSummary(device)}. The device owner will integrate this screen.',
            ),
          ),
        ),
      ),
    );
  }

  Widget _devicePage(AsyncSnapshot<List<DeviceTelemetry>> snapshot) {
    if (snapshot.hasError) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Unable to load device data.'),
            TextButton(
              onPressed: () =>
                  setState(() => _devices = widget.repository.watchDevices()),
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    if (!snapshot.hasData &&
        snapshot.connectionState == ConnectionState.waiting) {
      return const Center(child: CircularProgressIndicator());
    }
    final devices = snapshot.data ?? const <DeviceTelemetry>[];
    if (_selected == 0) {
      return DashboardScreen(devices: devices, onDeviceSelected: _openDevice);
    }
    DeviceTelemetry? garage;
    for (final device in devices) {
      if (device.deviceId == 'garage') garage = device;
    }
    return GarageScreen(
      device: garage,
      pending: _pending,
      command: _command,
      ack: _ack,
      problem: _problem,
      scenario: _scenario,
      settings: widget.garageDemo?.garageSettings,
      onModeChanged: widget.garageDemo == null ? null : _changeGarageMode,
      onSimulateDistance: widget.garageDemo == null
          ? null
          : _simulateGarageDistance,
      onIndicatorChanged: widget.commands == null ? null : _sendIndicator,
      onScenarioChanged: widget.onScenarioChanged == null
          ? null
          : (value) {
              widget.onScenarioChanged!(value);
              setState(() => _scenario = value);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final page = StreamBuilder<List<DeviceTelemetry>>(
      stream: _devices,
      builder: (context, snapshot) =>
          _selected == 2 ? const AssistantScreen() : _devicePage(snapshot),
    );
    final content = Column(
      children: [
        Material(
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: Row(
              children: [
                Icon(
                  Icons.science_outlined,
                  size: 18,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Mock mode — no live device connection',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(child: page),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Smart Home'),
        actions: [
          IconButton(
            tooltip: dark ? 'Switch to light mode' : 'Switch to dark mode',
            onPressed: () => widget.onThemeChanged(!dark),
            icon: Icon(
              dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
          ),
          IconButton(
            tooltip: 'Exit demo',
            onPressed: _pending ? null : widget.onExitDemo,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _selected,
                  onDestinationSelected: _select,
                  labelType: NavigationRailLabelType.all,
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.dashboard_outlined),
                      label: Text('Dashboard'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.directions_car_outlined),
                      label: Text('Garage'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.smart_toy_outlined),
                      label: Text('Assistant'),
                    ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: content),
              ],
            )
          : content,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _selected,
              onDestinationSelected: _select,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: 'Dashboard',
                ),
                NavigationDestination(
                  icon: Icon(Icons.directions_car_outlined),
                  selectedIcon: Icon(Icons.directions_car),
                  label: 'Garage',
                ),
                NavigationDestination(
                  icon: Icon(Icons.smart_toy_outlined),
                  selectedIcon: Icon(Icons.smart_toy),
                  label: 'Assistant',
                ),
              ],
            ),
    );
  }
}

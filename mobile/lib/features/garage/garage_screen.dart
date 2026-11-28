import 'package:flutter/material.dart';

import '../../core/widgets/device_card.dart';
import '../../data/mock_repositories/mock_scenario.dart';
import '../../data/models/device_command.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/garage_settings.dart';

class GarageScreen extends StatelessWidget {
  const GarageScreen({
    super.key,
    required this.device,
    this.pending = false,
    this.command,
    this.ack,
    this.problem,
    this.scenario = MockScenario.completed,
    this.settings,
    this.onModeChanged,
    this.onSimulateDistance,
    this.onIndicatorChanged,
    this.onScenarioChanged,
  });

  final DeviceTelemetry? device;
  final bool pending;
  final DeviceCommand? command;
  final DeviceAck? ack;
  final String? problem;
  final MockScenario scenario;
  final GarageSettings? settings;
  final ValueChanged<bool>? onModeChanged;
  final ValueChanged<double>? onSimulateDistance;
  final ValueChanged<bool>? onIndicatorChanged;
  final ValueChanged<MockScenario>? onScenarioChanged;

  String? _feedback(Object? reported) {
    if (pending) return 'Sending command...';
    if (problem != null) {
      return problem!.startsWith('Timeout')
          ? 'No response. LED change not confirmed.'
          : 'Could not confirm the LED change.';
    }
    final result = ack;
    final requested = command;
    if (result == null || requested == null) return null;
    if (result.status == AckStatus.failed) return 'Could not change the LED.';
    if (result.status == AckStatus.rejected) return 'Command was rejected.';
    if (!result.matches(requested) ||
        reported != (requested.action == 'turn_on')) {
      return 'Waiting for updated LED state.';
    }
    return 'LED updated.';
  }

  String _scenarioLabel(MockScenario value) => switch (value) {
    MockScenario.completed => 'Successful ACK',
    MockScenario.failed => 'Failed ACK',
    MockScenario.rejected => 'Rejected ACK',
    MockScenario.noAck => 'No ACK / timeout',
  };

  @override
  Widget build(BuildContext context) {
    final garage = device;
    if (garage == null) {
      return const Center(child: Text('No garage data available.'));
    }
    final theme = Theme.of(context);
    final indicator = garage.reported['indicator_on'];
    final occupied = garage.sensors['occupied'];
    final config = settings;
    final manual = config?.autoEnabled == false;
    final enabled =
        manual && !pending && indicator is bool && onIndicatorChanged != null;
    final feedback = _feedback(indicator);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Smart Garage', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  Icons.directions_car_outlined,
                  color: theme.colorScheme.primary,
                ),
                title: const Text('Parking status'),
                subtitle: Text(
                  sampleState(occupied, 'Occupied', 'Available'),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.straighten),
                title: const Text('Distance'),
                trailing: Text(
                  sampleNumber(garage.sensors['distance_cm'], 'cm'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              if (config != null) ...[
                SwitchListTile(
                  key: const Key('garage-mode'),
                  title: const Text('Auto Mode'),
                  subtitle: Text(
                    config.autoEnabled
                        ? 'LED follows the sensor'
                        : 'Manual control',
                  ),
                  value: config.autoEnabled,
                  onChanged: pending ? null : onModeChanged,
                ),
                const Divider(height: 1),
              ],
              if (indicator is bool)
                SwitchListTile(
                  key: const Key('led-switch'),
                  title: const Text('Parking LED'),
                  subtitle: Text(
                    sampleState(indicator, 'On', 'Off'),
                    key: const Key('reported-led'),
                  ),
                  value: indicator,
                  onChanged: enabled ? onIndicatorChanged : null,
                )
              else
                const ListTile(
                  title: Text('Parking LED'),
                  subtitle: Text('Unavailable', key: Key('reported-led')),
                ),
            ],
          ),
        ),
        if (config == null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Controls unavailable.'),
          ),
        if (feedback != null) ...[
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Semantics(
              liveRegion: true,
              child: Text(feedback, key: const Key('command-status')),
            ),
          ),
        ],
        if (onSimulateDistance != null || onScenarioChanged != null) ...[
          const SizedBox(height: 24),
          ExpansionTile(
            key: const PageStorageKey<String>('garage-demo-tools'),
            leading: const Icon(Icons.science_outlined),
            title: const Text('Demo tools'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            children: [
              const Text('Testing only. No real devices.'),
              if (config != null)
                Text(
                  'Sensor threshold: ${config.distanceThresholdCm.toStringAsFixed(0)} cm',
                ),
              if (onSimulateDistance != null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      key: const Key('simulate-arrival'),
                      onPressed: pending
                          ? null
                          : () => onSimulateDistance!(15.4),
                      child: const Text('Car arrives'),
                    ),
                    OutlinedButton(
                      key: const Key('simulate-departure'),
                      onPressed: pending
                          ? null
                          : () => onSimulateDistance!(65.0),
                      child: const Text('Car leaves'),
                    ),
                  ],
                ),
              ],
              if (onScenarioChanged != null) ...[
                const SizedBox(height: 12),
                const Text('Next manual command response'),
                DropdownButton<MockScenario>(
                  key: const Key('mock-scenario'),
                  isExpanded: true,
                  value: scenario,
                  onChanged: pending || !manual
                      ? null
                      : (value) {
                          if (value != null) onScenarioChanged!(value);
                        },
                  items: [
                    for (final value in MockScenario.values)
                      DropdownMenuItem(
                        value: value,
                        child: Text(_scenarioLabel(value)),
                      ),
                  ],
                ),
                if (ack?.errorCode != null)
                  Text('Test error: ${ack!.errorCode}'),
                if (problem != null) Text('Test detail: $problem'),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

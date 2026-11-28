import 'package:flutter/material.dart';

import '../../data/models/device_telemetry.dart';

String deviceTitle(String id) => switch (id) {
  'door' => 'Smart Door',
  'garage' => 'Smart Garage',
  'lighting' => 'Smart Lighting',
  'climate' => 'Smart Climate',
  'security' => 'Smart Security',
  _ => id,
};

IconData deviceIcon(String id) => switch (id) {
  'door' => Icons.door_front_door_outlined,
  'garage' => Icons.directions_car_outlined,
  'lighting' => Icons.lightbulb_outline,
  'climate' => Icons.thermostat_outlined,
  'security' => Icons.security_outlined,
  _ => Icons.devices_other,
};

String sampleNumber(Object? value, String unit) =>
    value is num ? '$value $unit' : 'Unavailable';

String sampleState(Object? value, String yes, String no) =>
    value == true ? yes : (value == false ? no : 'Unavailable');

String deviceSummary(DeviceTelemetry device) => switch (device.deviceId) {
  'door' => sampleState(device.sensors['door_closed'], 'Closed', 'Open'),
  'garage' => sampleState(device.sensors['occupied'], 'Occupied', 'Available'),
  'lighting' => sampleState(device.reported['led_on'], 'LED on', 'LED off'),
  'climate' => sampleNumber(device.sensors['temperature_c'], '°C'),
  'security' => sampleState(device.reported['armed'], 'Armed', 'Disarmed'),
  _ => 'Unavailable',
};

String deviceDetail(DeviceTelemetry device) => switch (device.deviceId) {
  'door' => switch (device.reported['lock_position']) {
    'locked' => 'Lock target: locked',
    'unlocked' => 'Lock target: unlocked',
    _ => 'Lock target unavailable',
  },
  'garage' =>
    'LED ${sampleState(device.reported['indicator_on'], 'on', 'off')}',
  'lighting' => 'ADC ${device.sensors['light_raw'] ?? 'unavailable'}',
  'climate' => 'Humidity ${sampleNumber(device.sensors['humidity_pct'], '%')}',
  'security' => sampleState(
    device.reported['alarm_on'],
    'Alarm on',
    'Alarm off',
  ),
  _ => 'Sample data',
};

/// Shared device card. The dashboard uses the larger tile layout; the
/// original horizontal layout remains available to other feature owners.
class DeviceCard extends StatelessWidget {
  const DeviceCard({
    super.key,
    required this.device,
    required this.onTap,
    this.dashboardTile = false,
    this.horizontal = false,
  });

  final DeviceTelemetry device;
  final VoidCallback onTap;
  final bool dashboardTile;
  final bool horizontal;

  // Only useful secondary readings; avoid displaying raw ADC values or
  // suggesting that a requested lock position proves physical locking.
  String? get _secondary => switch (device.deviceId) {
    'door' => switch (device.reported['lock_position']) {
      'locked' => 'Lock set to locked',
      'unlocked' => 'Lock set to unlocked',
      _ => null,
    },
    'garage' =>
      device.sensors['distance_cm'] is num
          ? sampleNumber(device.sensors['distance_cm'], 'cm')
          : null,
    'climate' =>
      device.sensors['humidity_pct'] is num
          ? 'Humidity ${sampleNumber(device.sensors['humidity_pct'], '%')}'
          : null,
    'security' => sampleState(
      device.reported['alarm_on'],
      'Alarm on',
      'Alarm off',
    ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (!dashboardTile) {
      return Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: Icon(deviceIcon(device.deviceId), color: colors.primary),
          title: Text(deviceTitle(device.deviceId)),
          subtitle: Text(deviceSummary(device)),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
    }

    final icon = Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        deviceIcon(device.deviceId),
        color: colors.onSecondaryContainer,
      ),
    );
    final arrow = Icon(
      Icons.chevron_right,
      size: 20,
      color: colors.onSurfaceVariant,
    );
    final secondary = _secondary;
    final readings = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(deviceTitle(device.deviceId), style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          deviceSummary(device),
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (secondary != null) ...[
          const SizedBox(height: 4),
          Text(
            secondary,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return Card(
      margin: EdgeInsets.zero,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: horizontal
              ? Row(
                  children: [
                    icon,
                    const SizedBox(width: 14),
                    Expanded(child: readings),
                    arrow,
                  ],
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 126),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: [icon, const Spacer(), arrow]),
                      const SizedBox(height: 12),
                      readings,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

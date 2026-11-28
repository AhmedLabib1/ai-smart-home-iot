import 'package:flutter/material.dart';

import '../../core/widgets/device_card.dart';
import '../../data/models/device_telemetry.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({
    super.key,
    required this.devices,
    required this.onDeviceSelected,
  });

  final List<DeviceTelemetry> devices;
  final ValueChanged<DeviceTelemetry> onDeviceSelected;

  Widget _card(DeviceTelemetry device, {bool horizontal = false}) => DeviceCard(
    device: device,
    onTap: () => onDeviceSelected(device),
    dashboardTile: true,
    horizontal: horizontal,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        // Allow the cards to grow with accessibility text scaling. Narrow
        // displays and large type use a single column rather than clipping.
        final twoColumns =
            constraints.maxWidth >= 350 &&
            MediaQuery.textScalerOf(context).scale(16) <= 21;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Your home',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: colors.onPrimaryContainer,
                                      ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${devices.length} ${devices.length == 1 ? 'device' : 'devices'}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Icon(
                            Icons.home_outlined,
                            size: 38,
                            color: colors.onPrimaryContainer,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Your devices',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (devices.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 16),
                        child: Text('No devices available.'),
                      )
                    else if (!twoColumns)
                      for (final device in devices) ...[
                        _card(device, horizontal: true),
                        const SizedBox(height: 10),
                      ]
                    else
                      for (var i = 0; i < devices.length; i += 2) ...[
                        if (i + 1 == devices.length)
                          _card(devices[i], horizontal: true)
                        else
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(child: _card(devices[i])),
                                const SizedBox(width: 10),
                                Expanded(child: _card(devices[i + 1])),
                              ],
                            ),
                          ),
                        if (i + 2 < devices.length) const SizedBox(height: 10),
                      ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

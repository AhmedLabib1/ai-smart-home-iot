import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/home_models.dart';
import '../home/home_screen.dart';
import 'device_screen.dart';

void openMonitor(BuildContext context) => Navigator.of(
  context,
).push(MaterialPageRoute<void>(builder: (_) => const MonitorScreen()));

class MonitorScreen extends StatelessWidget {
  const MonitorScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final online = state.onlineCount;
    final total = HomeDevice.values.length;
    final pending = HomeDevice.values.where(state.pending).length;
    final successful = online == total;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: pageBar(context, 'Device monitoring'),
      body: TelemetryGate(
        child: AtriumPage(
          storageKey: 'monitor',
          children: [
            Intro(
              successful
                  ? 'All systems online.'
                  : 'Connection needs attention.',
              state.usesFirebase
                  ? 'Connection status from device heartbeats.'
                  : 'Connection status from demo heartbeats.',
              kicker: 'SYSTEM HEALTH',
            ),
            SurfacePanel(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  SizedBox.square(
                    dimension: 110,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: CircularProgressIndicator(
                            value: online / total,
                            strokeWidth: 7,
                            color: moodColor(context, Mood.good),
                            backgroundColor: theme.colorScheme.outlineVariant,
                            strokeCap: StrokeCap.round,
                            semanticsLabel: '$online of $total devices online',
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$online/$total',
                                style: theme.textTheme.headlineMedium,
                              ),
                              Text(
                                'Devices online',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StatusPill(
                          '$online online',
                          dot: true,
                          tone: Mood.good,
                        ),
                        StatusPill(
                          '${total - online} offline',
                          dot: true,
                          tone: Mood.danger,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeading('Connected devices'),
            TileGroup([
              for (final id in HomeDevice.values)
                DetailTile(
                  icon: id.icon,
                  title: id.shortName,
                  subtitle: _deviceDetail(state, id),
                  trailing: StatusPill(
                    state.online(id) ? 'Online' : 'Offline',
                    dot: true,
                    tone: state.online(id) ? Mood.good : Mood.danger,
                  ),
                  onTap: () => openDevice(context, id),
                ),
            ]),
            const SectionHeading('Command queue'),
            if (pending == 0)
              FeedbackPanel(
                icon: Icons.check_rounded,
                title: 'No pending commands',
                tone: Mood.good,
                detail:
                    HomeDevice.values.any((id) => state.errors(id).isNotEmpty)
                    ? 'Recent device errors are listed below.'
                    : 'No recent device errors.',
              ),
            for (final id in HomeDevice.values)
              if (state.command(id) case final command?) ...[
                const SizedBox(height: 7),
                CommandPanel(command),
                for (final error
                    in state
                        .errors(id)
                        .where((error) => error != command)
                        .take(2)) ...[
                  const SizedBox(height: 7),
                  FeedbackPanel(
                    icon: Icons.error_outline,
                    title: '${id.shortName} · ${error.title}',
                    detail: error.detail,
                    tone: Mood.danger,
                  ),
                ],
              ] else
                for (final error in state.errors(id).take(2)) ...[
                  const SizedBox(height: 7),
                  FeedbackPanel(
                    icon: Icons.error_outline,
                    title: '${id.shortName} · ${error.title}',
                    detail: error.detail,
                    tone: Mood.danger,
                  ),
                ],
            const SizedBox(height: 9),
            FeedbackPanel(
              icon: Icons.info_outline,
              title: 'Offline after 12 seconds',
              detail: state.usesFirebase
                  ? 'A device is online while Firebase is connected and its heartbeat is current.'
                  : 'Connection is derived from the last simulated heartbeat.',
            ),
          ],
        ),
      ),
    );
  }
}

String _deviceDetail(HomeController state, HomeDevice id) {
  final device = state.device(id);
  return device == null
      ? 'Waiting for first reading'
      : 'Last seen ${_lastSeen(state.clock(), device.lastSeenMs)} · ${deviceReading(id, device)}';
}

String _lastSeen(DateTime now, int seen) {
  final age = now.difference(DateTime.fromMillisecondsSinceEpoch(seen));
  if (age.inSeconds <= 2) return 'just now';
  if (age.inMinutes == 0) return '${age.inSeconds}s ago';
  if (age.inHours == 0) return '${age.inMinutes}m ago';
  return '${age.inHours}h ago';
}

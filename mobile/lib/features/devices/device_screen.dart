import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/models/device_telemetry.dart';
import '../../data/models/home_models.dart';
import '../account/people_screen.dart';
import '../face/face_door_unlock.dart';
import '../face/mobile_face_screen.dart';
import '../home/alerts_screen.dart';
import 'automation_screens.dart';
import 'climate_history.dart';

void openDevice(BuildContext context, HomeDevice device) {
  Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => DeviceScreen(device: device)));
}

class DeviceScreen extends StatelessWidget {
  const DeviceScreen({super.key, required this.device});
  final HomeDevice device;
  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final sample = state.device(device);
    final online = state.online(device);
    final settings = state.home.settingsFor(device);
    final canSave = state.canSave(device);
    final children = sample == null
        ? <Widget>[
            const FeedbackPanel(
              icon: Icons.sensors_off,
              title: 'No readings for this device',
            ),
          ]
        : switch (device) {
            HomeDevice.door => _door(
              context,
              state,
              sample,
              settings,
              canSave,
              online,
            ),
            HomeDevice.garage => _garage(
              context,
              state,
              sample,
              settings,
              canSave,
              online,
            ),
            HomeDevice.lighting => _lighting(
              context,
              state,
              sample,
              settings,
              canSave,
              online,
            ),
            HomeDevice.climate => _climate(
              context,
              state,
              sample,
              settings,
              canSave,
              online,
            ),
            HomeDevice.security => _security(context, state, sample, online),
          };
    return Scaffold(
      appBar: pageBar(
        context,
        device.shortName,
        subtitle: device.label,
        action: StatusPill(
          online ? 'Online' : 'Offline',
          dot: true,
          tone: online ? Mood.good : Mood.danger,
        ),
      ),
      body: TelemetryGate(
        child: AtriumPage(
          children: [
            if (state.sampleReading(device))
              const FeedbackPanel(
                icon: Icons.science_outlined,
                title: 'Sample reading',
                detail: 'Connect the ESP32 to enable device control.',
              ),
            if (sample != null &&
                !state.hasSettings(device) &&
                device != HomeDevice.security)
              FeedbackPanel(
                icon: Icons.settings_outlined,
                title: 'Device settings have not been received',
                detail: 'The controls show the initial settings.',
                action: canSave
                    ? TextButton(
                        onPressed: () => saveAutomation(context, settings),
                        child: const Text('Save initial settings'),
                      )
                    : null,
              ),
            ...children,
            if (state.command(device) case final command?) ...[
              const SectionHeading('Last command'),
              CommandPanel(command),
            ],
            if (!online && sample != null) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  await state.refresh();
                  if (context.mounted) {
                    showMessage(
                      context,
                      state.online(device)
                          ? 'Device is online.'
                          : 'Still offline. Showing the last reported state.',
                    );
                  }
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Refresh status'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget _offline(BuildContext context, DeviceTelemetry sample) => Padding(
  padding: const EdgeInsets.only(top: 10),
  child: FeedbackPanel(
    icon: Icons.wifi_off_rounded,
    title: 'Device offline',
    tone: Mood.danger,
    detail:
        'Last seen ${formattedTime(context, DateTime.fromMillisecondsSinceEpoch(sample.lastSeenMs))}. Controls are unavailable.',
  ),
);

String _word(bool value, [String active = 'On', String inactive = 'Off']) =>
    value ? active : inactive;

Widget _connection(bool online) => StatusPill(
  online ? 'Online' : 'Offline',
  onPhoto: true,
  dot: true,
  tone: online ? Mood.good : Mood.danger,
);

Future<void> _sensitive(
  BuildContext context,
  HomeController state,
  HomeDevice id,
  String action,
  String label,
) async {
  final door = id == HomeDevice.door;
  if (door && action == 'unlock' && state.usesFirebase) {
    await unlockDoorFromDeviceScreen(context, state);
    return;
  }
  final detail = state.usesFirebase
      ? switch (action) {
          'unlock' => 'This sends an unlock request to the front door.',
          'lock' => 'This sends a lock request to the front door.',
          'arm' => 'This sends an arm request to the security device.',
          'disarm' => 'This sends a disarm request to the security device.',
          _ => 'This asks the security device to silence the alarm.',
        }
      : door
      ? 'This changes the simulated servo lock state.'
      : switch (action) {
          'arm' => 'New motion will activate the demo buzzer.',
          'disarm' =>
            'Disarming stops armed-motion alerts and turns off the buzzer.',
          _ => 'This stops the buzzer and keeps motion monitoring armed.',
        };
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    builder: (sheet) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: IconTile(
                door ? Icons.lock_open_rounded : Icons.shield_outlined,
                size: 55,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              door && action == 'unlock' ? 'Unlock front door?' : '$label?',
              style: Theme.of(sheet).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              detail,
              style: TextStyle(
                color: Theme.of(sheet).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            FeedbackPanel(
              icon: Icons.shield_outlined,
              title: state.usesFirebase
                  ? 'Connected device'
                  : 'Demo action only',
              detail: state.usesFirebase
                  ? 'Atrium will wait for confirmation from the device.'
                  : 'This request applies to the local device simulator.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheet, true),
              icon: const Icon(Icons.check_rounded),
              label: Text(
                door && action == 'unlock' ? 'Confirm unlock' : label,
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.pop(sheet, false),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
  if (confirmed == true && context.mounted) await state.send(id, action);
}

List<Widget> _door(
  BuildContext context,
  HomeController state,
  DeviceTelemetry sample,
  AutomationSettings settings,
  bool canSave,
  bool online,
) {
  const id = HomeDevice.door;
  final position = sample.reported['lock_position'];
  final locked = position == 'locked';
  final unlocked = position == 'unlocked';
  final doorState = locked ? 'Closed' : (unlocked ? 'Opened' : 'Unknown');
  final lockState = locked ? 'Locked' : (unlocked ? 'Unlocked' : 'Unknown');
  final targetAngle = locked ? '90°' : (unlocked ? '0°' : 'Unknown');
  return [
    PhotoHero(
      photo: 'entryway',
      height: 194,
      alignment: const Alignment(0, -.1),
      offline: !online,
      header: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          StatusPill(doorState, onPhoto: true),
          _connection(online),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PhotoTitle('Front door'),
          Text('Servo-controlled lock'),
        ],
      ),
    ),
    if (!online) _offline(context, sample),
    const SizedBox(height: 9),
    TwoUp(
      MetricTile('Door state', doorState, icon: id.icon),
      MetricTile('Lock state', lockState, icon: Icons.lock_outline),
    ),
    const SizedBox(height: 9),
    FeedbackPanel(
      icon: Icons.info_outline,
      title: 'Servo target: $targetAngle',
      detail: 'State follows the last completed servo command; no physical position sensor.',
    ),
    const SectionHeading('Door control'),
    TwoUp(
      FilledButton.icon(
        icon: const Icon(Icons.lock_outline, size: 17),
        label: const Text('Lock'),
        onPressed: state.canSend(id, 'lock')
            ? () => _sensitive(context, state, id, 'lock', 'Lock door')
            : null,
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.lock_open_outlined, size: 17),
        label: const Text('Unlock'),
        onPressed: state.canSend(id, 'unlock')
            ? () => _sensitive(context, state, id, 'unlock', 'Unlock door')
            : null,
      ),
      gap: 12,
    ),
    if (state.usesFirebase && mobileFaceSupported && localFaceScope(state) != null) ...[
      const SizedBox(height: 12),
      FilledButton.icon(
        icon: const Icon(Icons.face),
        label: const Text('Face recognition'),
        onPressed: () => openMobileFace(context, state),
      ),
    ],
    const SectionHeading('Auto-lock'),
    _mode(context, state, settings),
    const SizedBox(height: 8),
    ThresholdSlider(
      icon: Icons.timer_outlined,
      title: 'Auto-lock delay',
      detail: 'Seconds after Unlock movement completes',
      value: settings.threshold,
      min: 5,
      max: 300,
      suffix: ' sec',
      decimals: 0,
      onSave: canSave
          ? (value) => saveAutomation(context, settings.copyWith(threshold: value))
          : null,
    ),
    const SizedBox(height: 8),
    FeedbackPanel(
      icon: Icons.info_outline,
      title: settings.automatic ? 'Auto-lock enabled' : 'Auto-lock disabled',
      detail: settings.automatic
          ? 'Lock and Unlock still work manually. The ESP32 automatically '
            'locks ${settings.threshold.toInt()} seconds after Unlock completes, '
            'even if the phone disconnects.'
          : 'The door stays unlocked until you press Lock. '
            'Switch to Automatic to enable the local timer.',
    ),
    const SectionHeading('Access settings'),
    TileGroup([
      DetailTile(
        icon: Icons.group_outlined,
        title: 'Authorized people',
        subtitle: state.usesFirebase
            ? 'Access management'
            : 'Fictional profiles and consent',
        onTap: () => openPeople(context),
      ),
    ]),
    const SectionHeading('Recent access'),
    _deviceEvents(state, id, EventCategory.access),
  ];
}

List<Widget> _garage(
  BuildContext context,
  HomeController state,
  DeviceTelemetry sample,
  AutomationSettings settings,
  bool canEdit,
  bool online,
) {
  const id = HomeDevice.garage;
  final sensorAvailable = sample.sensors['sensor_ok'] != false;
  final occupied = sample.sensors['occupied'] == true;
  final indicator = sample.reported['indicator_on'] == true;
  return [
    PhotoHero(
      photo: 'garage',
      height: 209,
      alignment: const Alignment(.13, .12),
      offline: !online,
      header: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _connection(online),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(
            !online
                ? 'LAST REPORTED STATE'
                : sensorAvailable
                ? 'PARKING STATUS'
                : 'ULTRASONIC SENSOR',
            onPhoto: true,
          ),
          const SizedBox(height: 5),
          PhotoTitle(sensorAvailable
              ? _word(occupied, 'Occupied', 'Available')
              : 'Sensor unavailable'),
          Text(
            !online
                ? 'Last reported parking reading'
                : !sensorAvailable
                ? 'No valid echo · occupancy unknown'
                : occupied
                ? 'Vehicle detected'
                : 'Bay clear · illustrative photo',
          ),
        ],
      ),
    ),
    if (!online) _offline(context, sample),
    if (online && !sensorAvailable)
      FeedbackPanel(
        icon: Icons.warning_amber_rounded,
        title: 'Ultrasonic sensor unavailable',
        detail: 'The ESP32 is online, but it cannot measure distance. '
            'The automatic indicator holds its last confirmed state.',
      ),
    const SizedBox(height: 9),
    TwoUp(
      MetricTile(
        !online ? 'Last distance' : 'Distance',
        sensorAvailable ? '${sample.sensors['distance_cm']} cm' : '—',
        icon: id.icon,
      ),
      MetricTile(
        online ? 'Parking indicator' : 'Last LED state',
        _word(indicator),
        icon: Icons.lightbulb_outline,
      ),
    ),
    const SectionHeading('Operating mode'),
    _mode(context, state, settings),
    const SizedBox(height: 8),
    _output(
      context,
      state,
      id,
      'Parking LED',
      !online
          ? 'Offline · cannot send command'
          : settings.automatic
          ? 'Follows occupancy in auto mode'
          : 'Manual indicator control',
      indicator,
      !settings.automatic,
    ),
    if (online) ...[
      const SectionHeading('Detection settings'),
      ThresholdSlider(
        icon: Icons.tune_rounded,
        title: 'Occupancy threshold',
        detail: 'Distance at or below threshold is occupied',
        value: settings.threshold,
        min: .1,
        max: 400,
        suffix: ' cm',
        decimals: 1,
        onSave: canEdit
            ? (value) =>
                  saveAutomation(context, settings.copyWith(threshold: value))
            : null,
      ),
      const SizedBox(height: 9),
      FeedbackPanel(
        icon: Icons.info_outline,
        title: settings.automatic ? 'Automatic mode' : 'Manual mode',
        detail: settings.automatic
            ? 'Switch to Manual to control the indicator directly.'
            : 'The parking sensor continues to report occupancy.',
      ),
    ],
  ];
}

List<Widget> _lighting(
  BuildContext context,
  HomeController state,
  DeviceTelemetry sample,
  AutomationSettings settings,
  bool canEdit,
  bool online,
) {
  final livingOn = sample.reported['led_on'] == true;
  final outdoorReported = sample.reported['outdoor_led_on'];
  final outdoorAvailable = outdoorReported is bool &&
      sample.sensors['outdoor_light_raw'] is int;
  final outdoorOn = outdoorReported == true;

  return [
    PhotoHero(
      photo: 'lighting',
      height: 194,
      alignment: const Alignment(0, -.28),
      offline: !online,
      header: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _connection(online),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Eyebrow(online ? 'DUAL-ZONE LIGHTING' : 'LAST REPORTED STATE',
              onPhoto: true),
          const SizedBox(height: 4),
          const PhotoTitle('Living + outdoor'),
          Text('Living: ${livingOn ? 'on' : 'off'}  ·  '
              'Outdoor: ${outdoorAvailable ? (outdoorOn ? 'on' : 'off') : 'not reported'}'),
        ],
      ),
    ),
    if (!online) _offline(context, sample),
    const SectionHeading('Operating mode · both LEDs'),
    _lightingSharedMode(context, state, settings),
    const SectionHeading('Living room'),
    _lightingSwitch(
      state: state,
      keyName: 'lighting-living-output',
      label: 'Living room LED',
      on: livingOn,
      actionOn: 'turn_on',
      actionOff: 'turn_off',
      automatic: settings.automatic,
      available: true,
    ),
    const SizedBox(height: 8),
    TwoUp(
      MetricTile('Indoor LDR raw ADC', '${sample.sensors['light_raw']}',
          icon: Icons.light_mode_outlined),
      MetricTile('Living LED', _word(livingOn), icon: Icons.lightbulb_outline),
    ),
    const SizedBox(height: 8),
    ThresholdSlider(
      icon: Icons.tune_rounded,
      title: 'Living threshold',
      detail: 'Indoor LDR raw ADC',
      value: settings.threshold,
      min: 0,
      max: 4095,
      onSave: canEdit
          ? (value) => saveAutomation(context, settings.copyWith(threshold: value))
          : null,
    ),
    const SectionHeading('Outdoor'),
    _lightingSwitch(
      state: state,
      keyName: 'lighting-outdoor-output',
      label: 'Outdoor LED',
      on: outdoorOn,
      actionOn: 'turn_on_outdoor',
      actionOff: 'turn_off_outdoor',
      automatic: settings.outdoorAutomatic,
      available: outdoorAvailable,
    ),
    const SizedBox(height: 8),
    TwoUp(
      MetricTile(
        'Outdoor LDR raw ADC',
        outdoorAvailable ? '${sample.sensors['outdoor_light_raw']}' : '—',
        icon: Icons.wb_twilight_outlined,
      ),
      MetricTile(
        'Outdoor LED',
        outdoorAvailable ? _word(outdoorOn) : 'Not reported',
        icon: Icons.lightbulb_outline,
      ),
    ),
    const SizedBox(height: 8),
    ThresholdSlider(
      icon: Icons.tune_rounded,
      title: 'Outdoor threshold',
      detail: 'Outdoor LDR raw ADC',
      value: settings.outdoorThreshold,
      min: 0,
      max: 4095,
      onSave: canEdit
          ? (value) => saveAutomation(
              context, settings.copyWith(outdoorThreshold: value))
          : null,
    ),
    const SectionHeading('Schedule · Living only'),
    TileGroup([
      DetailTile(
        icon: Icons.calendar_today_outlined,
        title: 'Living room schedule (prototype)',
        subtitle: 'Not yet enforced by the ESP32 cloud firmware',
        trailing: Semantics(
          label: 'Daily schedule',
          child: Switch(
            value: settings.schedule.enabled,
            onChanged: null,
          ),
        ),
      ),
      DetailTile(
        icon: Icons.schedule,
        title: 'View saved schedule',
        subtitle:
            '${clockLabel(settings.schedule.on)} – ${clockLabel(settings.schedule.off)} · Cairo',
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => LightingScheduleScreen(initial: settings),
          ),
        ),
      ),
    ]),
    const SizedBox(height: 9),
    const FeedbackPanel(
      icon: Icons.info_outline,
      title: 'One mode, independent light switches',
      detail: 'Manual enables individual LED switches. Automatic lets each LDR '
          'control its own LED. The mode changes for both zones together.',
    ),
  ];
}

Widget _lightingSwitch({
  required HomeController state,
  required String keyName,
  required String label,
  required bool on,
  required String actionOn,
  required String actionOff,
  required bool automatic,
  required bool available,
}) {
  const id = HomeDevice.lighting;
  return TileGroup([
    DetailTile(
      icon: Icons.lightbulb_outline,
      title: label,
      subtitle: !available
          ? 'Requires dual-zone ESP32 telemetry'
          : automatic
              ? 'Switch to Manual mode to control this LED'
              : 'Manual control · ${on ? 'On' : 'Off'}',
      trailing: Semantics(
        label: '$label power',
        child: Switch(
          key: Key(keyName),
          value: on,
          onChanged: available && !automatic &&
                  state.canSend(id, on ? actionOff : actionOn)
              ? (value) => state.send(id, value ? actionOn : actionOff)
              : null,
        ),
      ),
    ),
  ]);
}

Widget _lightingSharedMode(
  BuildContext context,
  HomeController state,
  AutomationSettings settings,
) {
  final mixed = settings.automatic != settings.outdoorAutomatic;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SegmentRow<bool>(
        key: const Key('lighting-shared-mode'),
        options: const {true: 'Automatic', false: 'Manual'},
        selected: settings.automatic,
        onChanged: state.canSave(HomeDevice.lighting)
            ? (value) {
                if (settings.automatic != value ||
                    settings.outdoorAutomatic != value) {
                  saveAutomation(
                    context,
                    settings.copyWith(
                      automatic: value,
                      outdoorAutomatic: value,
                    ),
                  );
                }
              }
            : null,
      ),
      if (mixed) ...[
        const SizedBox(height: 8),
        const FeedbackPanel(
          icon: Icons.sync_problem_outlined,
          title: 'The two zones have different modes',
          detail: 'Choose Manual or Automatic to synchronize both LEDs.',
        ),
      ],
    ],
  );
}

List<Widget> _climate(
  BuildContext context,
  HomeController state,
  DeviceTelemetry sample,
  AutomationSettings settings,
  bool canEdit,
  bool online,
) {
  const id = HomeDevice.climate;
  final temperature = (sample.sensors['temperature_c'] as num).toDouble();
  final fan = sample.reported['fan_on'] == true;
  return [
    SurfacePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Eyebrow(online ? 'LIVING ROOM' : 'LAST REPORTED STATE'),
              ),
              StatusPill(
                settings.automatic ? 'Auto mode' : 'Manual mode',
                tone: Mood.warning,
              ),
            ],
          ),
          TemperatureGauge(
            temperature: temperature,
            simulated: !state.usesFirebase,
          ),
          TwoUp(
            _InlineMetric(
              'Humidity',
              '${sample.sensors['humidity_pct']}%',
              Icons.water_drop_outlined,
            ),
            _InlineMetric('Fan state', _word(fan), Icons.mode_fan_off_outlined),
          ),
        ],
      ),
    ),
    if (!online) _offline(context, sample),
    const SectionHeading('Fan control'),
    _mode(context, state, settings),
    const SizedBox(height: 7),
    _output(
      context,
      state,
      id,
      'Fan power',
      settings.automatic ? 'Switch to Manual to change' : 'Manual fan control',
      fan,
      !settings.automatic,
    ),
    const SectionHeading('Temperature thresholds'),
    TwoUp(
      ClimateThreshold(
        title: 'Turn ON at',
        value: settings.threshold,
        min: 5,
        max: 50,
        onSave: canEdit
            ? (value) =>
                  saveAutomation(context, settings.copyWith(threshold: value))
            : null,
      ),
      ClimateThreshold(
        title: 'Turn OFF at',
        value: settings.offThreshold,
        min: 0,
        max: 49,
        onSave: canEdit
            ? (value) => saveAutomation(
                context,
                settings.copyWith(offThreshold: value),
              )
            : null,
      ),
    ),
    SectionHeading(
      'Temperature history',
      action: 'View history ›',
      onTap: () => Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const ClimateHistory())),
    ),
    const ClimateSparkline(),
  ];
}

class _InlineMetric extends StatelessWidget {
  const _InlineMetric(this.title, this.value, this.icon);
  final String title;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 15, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(title, style: Theme.of(context).textTheme.bodySmall),
            ),
          ],
        ),
        Text(value, style: Theme.of(context).textTheme.titleLarge),
      ],
    ),
  );
}

List<Widget> _security(
  BuildContext context,
  HomeController state,
  DeviceTelemetry sample,
  bool online,
) {
  const id = HomeDevice.security;
  final armed = sample.reported['armed'] == true;
  final alarm = sample.reported['alarm_on'] == true;
  final motion = sample.sensors['motion_detected'] == true;
  final pirReady = sample.sensors['sensor_ready'] != false;
  return [
    SurfacePanel(
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(child: Eyebrow('HOME PROTECTION')),
              StatusPill(
                online ? 'Online' : 'Offline',
                dot: true,
                tone: online ? Mood.good : Mood.danger,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Center(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(9),
                child: CircleAvatar(
                  radius: 47,
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.primaryContainer,
                  foregroundColor: moodColor(
                    context,
                    alarm ? Mood.danger : Mood.warning,
                  ),
                  child: Icon(
                    alarm
                        ? Icons.warning_amber_rounded
                        : armed
                        ? Icons.verified_user_outlined
                        : Icons.shield_outlined,
                    size: 50,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            alarm
                ? 'Alarm active'
                : armed
                ? 'Home is armed.'
                : 'Home is disarmed.',
            style: Theme.of(context).textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 4),
          Text(
            alarm
                ? 'Motion triggered the alarm.'
                : armed
                ? 'Motion monitoring is active.'
                : 'Motion events are still recorded.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 7),
          StatusPill(
            alarm ? 'Active alarm' : 'No active alarm',
            tone: alarm ? Mood.danger : Mood.good,
          ),
        ],
      ),
    ),
    if (!online) _offline(context, sample),
    const SizedBox(height: 9),
    TwoUp(
      MetricTile(
        'Motion sensor',
        pirReady ? _word(motion, 'Detected', 'Clear') : 'Warming up',
        icon: Icons.directions_walk_rounded,
      ),
      MetricTile(
        'Alarm / buzzer',
        _word(alarm),
        icon: Icons.notifications_none,
      ),
    ),
    if (!pirReady) ...[
      const SizedBox(height: 8),
      const FeedbackPanel(
        icon: Icons.hourglass_top_rounded,
        title: 'PIR sensor warming up',
        detail: 'Wait for sensor calibration before arming. '
            'Disarm and Silence remain safe actions.',
      ),
    ],
    const SectionHeading('Security control'),
    TwoUp(
      FilledButton.icon(
        icon: const Icon(Icons.shield_outlined, size: 17),
        label: const Text('Arm'),
        onPressed: pirReady && !armed && state.canSend(id, 'arm')
            ? () => _sensitive(context, state, id, 'arm', 'Arm')
            : null,
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.lock_open_outlined, size: 17),
        label: const Text('Disarm'),
        onPressed: armed && state.canSend(id, 'disarm')
            ? () => _sensitive(context, state, id, 'disarm', 'Disarm')
            : null,
      ),
    ),
    const SizedBox(height: 8),
    TileGroup([
      DetailTile(
        icon: Icons.notifications_off_outlined,
        title: 'Silence alarm',
        subtitle: alarm ? 'Keep motion monitoring armed' : 'No active alarm',
        trailing: alarm ? null : const StatusPill('Unavailable'),
        onTap: alarm && state.canSend(id, 'silence_alarm')
            ? () => _sensitive(
                context,
                state,
                id,
                'silence_alarm',
                'Silence alarm',
              )
            : null,
      ),
    ]),
    const SectionHeading('Recent events'),
    _deviceEvents(state, id, EventCategory.security),
  ];
}

Widget _deviceEvents(
  HomeController state,
  HomeDevice id,
  EventCategory category,
) {
  final events = state.home.events
      .where((event) => event.device == id && event.category == category)
      .take(3)
      .toList();
  return events.isEmpty
      ? const FeedbackPanel(icon: Icons.history, title: 'No recent events')
      : TileGroup([for (final event in events) EventRow(event: event)]);
}

Widget _mode(
  BuildContext context,
  HomeController state,
  AutomationSettings settings,
) => SegmentRow<bool>(
  options: const {true: 'Automatic', false: 'Manual'},
  selected: settings.automatic,
  onChanged: state.canSave(settings.device)
      ? (value) {
          if (settings.automatic != value) {
            saveAutomation(context, settings.copyWith(automatic: value));
          }
        }
      : null,
);

Widget _output(
  BuildContext context,
  HomeController state,
  HomeDevice id,
  String title,
  String hint,
  bool value,
  bool manual,
) => TileGroup([
  DetailTile(
    icon: id == HomeDevice.garage ? Icons.lightbulb_outline : Icons.air,
    title: title,
    subtitle: hint,
    trailing: Semantics(
      label: title,
      child: Switch(
        key: Key('${id.name}-output'),
        value: value,
        onChanged: manual && state.canSend(id, value ? 'turn_off' : 'turn_on')
            ? (value) => state.send(id, value ? 'turn_on' : 'turn_off')
            : null,
      ),
    ),
  ),
]);

class CommandPanel extends StatelessWidget {
  const CommandPanel(this.command, {super.key});
  final CommandUpdate command;
  @override
  Widget build(BuildContext context) {
    final delivery = command.delivery;
    return FeedbackPanel(
      icon: switch (delivery) {
        Delivery.pending => Icons.hourglass_top_rounded,
        Delivery.acknowledged => Icons.task_alt_rounded,
        Delivery.failed || Delivery.rejected => Icons.error_outline,
        _ => Icons.timer_off_outlined,
      },
      tone: switch (delivery) {
        Delivery.pending => Mood.warning,
        Delivery.acknowledged => Mood.good,
        Delivery.failed || Delivery.rejected || Delivery.timeout => Mood.danger,
        _ => Mood.warning,
      },
      title: delivery == Delivery.timeout
          ? 'No confirmation received'
          : command.title,
      detail: delivery == Delivery.timeout
          ? 'Timed out after 10 seconds. Showing the last reported state.'
          : command.detail,
    );
  }
}

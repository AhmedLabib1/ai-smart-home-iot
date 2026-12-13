import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/state/home_controller.dart';
import '../../core/state/local_preferences.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/home_widgets.dart';
import '../../data/mock_repositories/mock_device_repository.dart';
import '../devices/monitor_screen.dart';
import '../face/face_lab_screen.dart';
import 'demo_controls_screen.dart';
import 'people_screen.dart';

Future<void> openProfile(
  BuildContext context,
  LocalPreferences preferences,
  String email,
  VoidCallback onLogout,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => ProfileScreen(
      preferences: preferences,
      email: email,
      onLogout: onLogout,
    ),
  ),
);

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.email,
    required this.preferences,
    required this.onLogout,
    required this.onReset,
    required this.onAssistant,
    required this.onClearChat,
    this.simulator,
  });
  final String email;
  final LocalPreferences preferences;
  final VoidCallback onLogout;
  final VoidCallback onReset;
  final VoidCallback onAssistant;
  final VoidCallback onClearChat;
  final MockDeviceRepository? simulator;

  void _open(BuildContext context, Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final home = HomeScope.of(context);
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: preferences,
        builder: (context, _) => AtriumPage(
          storageKey: 'settings',
          maxWidth: 600,
          top: 18,
          children: [
            const Intro('Settings', '', kicker: 'MAKE IT YOURS'),
            SurfacePanel(
              onTap: () => openProfile(context, preferences, email, onLogout),
              child: Row(
                children: [
                  AvatarBadge(preferences.displayName, size: 52),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          preferences.displayName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          _accountLabel(home),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          'Edit profile',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: Theme.of(context).colorScheme.primary,
                              ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, size: 19),
                ],
              ),
            ),
            const SectionHeading('Preferences'),
            TileGroup([
              DetailTile(
                icon: Icons.light_mode_outlined,
                title: 'Appearance',
                subtitle: 'Light, dark or system',
                onTap: () =>
                    _open(context, AppearanceScreen(preferences: preferences)),
              ),
              DetailTile(
                icon: Icons.notifications_none,
                title: 'Notifications',
                subtitle: 'Manage in-app alert preferences',
                onTap: () => _open(
                  context,
                  NotificationPreferencesScreen(preferences: preferences),
                ),
              ),
              DetailTile(
                icon: Icons.auto_awesome_outlined,
                title: 'Assistant',
                subtitle: home.usesFirebase
                    ? 'Home status · text only'
                    : 'Local demo · voice unavailable',
                onTap: () => _open(
                  context,
                  AssistantSettingsScreen(
                    onAssistant: onAssistant,
                    onClearChat: onClearChat,
                  ),
                ),
              ),
            ]),
            const SectionHeading('Home & access'),
            TileGroup([
              DetailTile(
                icon: Icons.monitor_heart_outlined,
                title: 'Device monitoring',
                subtitle: 'Online status and device health',
                onTap: () => openMonitor(context),
              ),
              DetailTile(
                icon: Icons.group_outlined,
                title: 'Authorized people',
                subtitle: home.usesFirebase
                    ? 'Door enrollment'
                    : 'Manage local access profiles',
                onTap: () => openPeople(context),
              ),
              if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
                DetailTile(
                  icon: Icons.face_outlined,
                  title: 'Face Recognition Lab',
                  subtitle: 'On-device CPU model benchmark',
                  onTap: () => _open(context, const FaceLabScreen()),
                ),
              if (simulator case final demo?)
                DetailTile(
                  icon: Icons.tune_rounded,
                  title: 'Demo controls',
                  subtitle: 'Simulate sensors and command outcomes',
                  onTap: () => _open(
                    context,
                    DemoControlsScreen(simulator: demo, onReset: onReset),
                  ),
                ),
            ]),
            const SectionHeading('Application'),
            TileGroup([
              DetailTile(
                icon: Icons.info_outline,
                title: 'About Atrium',
                subtitle: home.usesFirebase
                    ? 'Version 1.0.0 · Firebase'
                    : 'Version 1.0.0 · local demo',
                onTap: () => _open(context, const AboutScreen()),
              ),
              if (!home.usesFirebase)
                DetailTile(
                  icon: Icons.restart_alt,
                  title: 'Reset demo data',
                  subtitle: 'Restore initial simulated state',
                  onTap: () => confirmReset(context, onReset),
                ),
              DetailTile(
                icon: Icons.logout_rounded,
                title: 'Sign out',
                tone: Mood.danger,
                onTap: () => _signOut(context, onLogout),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

String _accountLabel(HomeController home) => switch (home.connectedHome) {
  null => 'Demo home',
  _ => 'Firebase homeowner',
};

Future<void> _signOut(BuildContext context, VoidCallback onLogout) async {
  if (await confirm(
        context,
        title: 'Sign out?',
        detail: 'This ends your session and clears the conversation.',
        action: 'Sign out',
      ) &&
      context.mounted) {
    onLogout();
  }
}

Future<void> confirmReset(BuildContext context, VoidCallback onReset) async {
  if (await confirm(
        context,
        title: 'Reset demo data?',
        detail:
            'Restore the starting device states, event history, access profiles and chat.',
        action: 'Reset demo',
      ) &&
      context.mounted) {
    onReset();
  }
}

Future<void> _persist(BuildContext context, Future<void> task) async {
  try {
    await task;
  } catch (_) {
    if (context.mounted) {
      showMessage(context, 'Could not save this preference on the device.');
    }
  }
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.preferences,
    required this.email,
    required this.onLogout,
  });
  final LocalPreferences preferences;
  final String email;
  final VoidCallback onLogout;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final _name = TextEditingController(
    text: widget.preferences.displayName,
  );
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, 'Profile'),
    body: AtriumPage(
      children: [
        const Intro(
          'Personal details',
          'Customize your profile on this phone.',
          kicker: 'YOUR ACCOUNT',
        ),
        SurfacePanel(
          muted: true,
          child: Column(
            children: [
              AvatarBadge(widget.preferences.displayName, size: 70),
              const SizedBox(height: 5),
              Text('Demo avatar', style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const FieldLabel('Display name'),
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: const InputDecoration(
            hintText: 'Display name',
            counterText: '',
            prefixIcon: Icon(Icons.person_outline, size: 19),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 10),
        const FieldLabel('Email address'),
        InputDecorator(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.mail_outline, size: 19),
          ),
          child: Text(widget.email),
        ),
        const SizedBox(height: 10),
        TileGroup([
          DetailTile(
            icon: Icons.shield_outlined,
            title: 'Role',
            subtitle: _accountLabel(HomeScope.of(context)),
            trailing: const StatusPill('Read only'),
          ),
        ]),
        const SizedBox(height: 10),
        FeedbackPanel(
          icon: Icons.info_outline,
          title: HomeScope.of(context).usesFirebase
              ? 'Local preferences'
              : 'Demo account',
          detail: 'Changes are saved locally on this device.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _name.text.trim().isEmpty
              ? null
              : () async {
                  await _persist(
                    context,
                    widget.preferences.setName(_name.text.trim()),
                  );
                  if (context.mounted) Navigator.pop(context);
                },
          icon: const Icon(Icons.check_rounded),
          label: const Text('Save changes'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _signOut(context, widget.onLogout),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Sign out'),
        ),
      ],
    ),
  );
}

class FieldLabel extends StatelessWidget {
  const FieldLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(
      text,
      style: Theme.of(
        context,
      ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class NotificationPreferencesScreen extends StatelessWidget {
  const NotificationPreferencesScreen({super.key, required this.preferences});
  final LocalPreferences preferences;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, 'Notifications'),
    body: ListenableBuilder(
      listenable: preferences,
      builder: (context, _) => AtriumPage(
        children: [
          const Intro(
            'Only what matters.',
            'Choose which in-app alerts are highlighted.',
            kicker: 'PREFERENCES',
          ),
          const SectionHeading('Categories'),
          TileGroup([
            for (final (preference, icon, title, subtitle) in [
              (
                NoticePreference.security,
                Icons.shield_outlined,
                'Security alerts',
                'Motion and security changes',
              ),
              (
                NoticePreference.access,
                Icons.door_front_door_outlined,
                'Door access',
                'Lock, unlock and access events',
              ),
              (
                NoticePreference.devices,
                Icons.wifi_outlined,
                'Device connection',
                'Offline and reconnection events',
              ),
              (
                NoticePreference.general,
                Icons.notifications_none,
                'General activity',
                'Garage, lighting and climate activity',
              ),
            ])
              DetailTile(
                icon: icon,
                title: title,
                subtitle: subtitle,
                trailing: Semantics(
                  label: title,
                  child: Switch(
                    value: preferences.enabled(preference),
                    onChanged: (value) => _persist(
                      context,
                      preferences.setNotice(preference, value),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          const FeedbackPanel(
            icon: Icons.info_outline,
            title: 'In-app history stays available',
            detail:
                'Preferences affect banners. Activity records stay in Alerts.',
          ),
          const SectionHeading('Push delivery'),
          const TileGroup([
            DetailTile(
              icon: Icons.notifications_off_outlined,
              title: 'Push notifications',
              subtitle: 'In-app alerts are available',
              trailing: StatusPill('Unavailable'),
            ),
          ]),
        ],
      ),
    ),
  );
}

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key, required this.preferences});
  final LocalPreferences preferences;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, 'Appearance'),
    body: ListenableBuilder(
      listenable: preferences,
      builder: (context, _) => AtriumPage(
        children: [
          const Intro(
            'Set your mood.',
            'Choose the theme that feels like home.',
            kicker: 'PERSONALIZE',
          ),
          TwoUp(
            _AppearanceCard(
              false,
              () => _persist(context, preferences.setTheme(ThemeMode.light)),
            ),
            _AppearanceCard(
              true,
              () => _persist(context, preferences.setTheme(ThemeMode.dark)),
            ),
          ),
          const SizedBox(height: 12),
          TileGroup([
            for (final (mode, icon, label, detail) in [
              (
                ThemeMode.light,
                Icons.light_mode_outlined,
                'Light',
                'Warm ivory and soft amber',
              ),
              (
                ThemeMode.dark,
                Icons.dark_mode_outlined,
                'Dark',
                'Charcoal and soft gold',
              ),
              (
                ThemeMode.system,
                Icons.settings_outlined,
                'System',
                'Follow device appearance',
              ),
            ])
              Semantics(
                selected: preferences.theme == mode,
                child: DetailTile(
                  icon: icon,
                  title: label,
                  subtitle: detail,
                  trailing: Icon(
                    preferences.theme == mode
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    size: 20,
                    color: preferences.theme == mode
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onTap: () => _persist(context, preferences.setTheme(mode)),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          const FeedbackPanel(
            icon: Icons.info_outline,
            title: 'Saved on this device',
            detail: 'Theme preferences apply to every screen.',
          ),
        ],
      ),
    ),
  );
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard(this.dark, this.onTap);
  final bool dark;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final palette = (dark ? AppTheme.dark : AppTheme.light).colorScheme;
    return SurfacePanel(
      onTap: onTap,
      padding: const EdgeInsets.all(9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: palette.outlineVariant),
              ),
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Column(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: Image.asset(
                        'assets/living_room.jpg',
                        height: 44,
                        width: double.infinity,
                        fit: BoxFit.cover,
                      ),
                    ),
                    for (int i = 0; i < 3; i++) ...[
                      const SizedBox(height: 6),
                      Container(
                        height: 13,
                        decoration: BoxDecoration(
                          color: palette.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: palette.outlineVariant),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            dark ? 'Dark preview' : 'Light preview',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          Text(
            dark ? 'Warm charcoal' : 'Warm ivory',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class AssistantSettingsScreen extends StatelessWidget {
  const AssistantSettingsScreen({
    super.key,
    required this.onAssistant,
    required this.onClearChat,
  });
  final VoidCallback onAssistant;
  final VoidCallback onClearChat;

  Future<void> _clear(BuildContext context) async {
    if (await confirm(
          context,
          title: 'Clear conversation?',
          detail: 'Clear the local assistant messages.',
          action: 'Clear conversation',
        ) &&
        context.mounted) {
      onClearChat();
      showMessage(context, 'Conversation cleared.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: pageBar(context, 'Assistant settings'),
    body: AtriumPage(
      children: [
        const Intro(
          'Assistant preferences',
          'Manage your assistant preferences.',
          kicker: 'AI ASSISTANT',
        ),
        TileGroup([
          const DetailTile(
            icon: Icons.auto_awesome_outlined,
            title: 'Text assistant',
            subtitle: 'Mock responses · no AI inference',
            trailing: StatusPill('Demo', tone: Mood.warning),
          ),
          const DetailTile(
            icon: Icons.mic_off_outlined,
            title: 'Voice processing',
            subtitle: 'Microphone and STT unavailable',
            trailing: StatusPill('Unavailable'),
          ),
          DetailTile(
            icon: Icons.history_rounded,
            title: 'Conversation',
            subtitle: 'Clear the local message history',
            onTap: () => _clear(context),
          ),
        ]),
        const SizedBox(height: 10),
        const FeedbackPanel(
          icon: Icons.info_outline,
          title: 'Local assistant preview',
          detail:
              'A future FastAPI service can handle live requests. Manual device controls work independently.',
        ),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: onAssistant,
          icon: const Icon(Icons.auto_awesome_outlined),
          label: const Text('Open assistant'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _clear(context),
          icon: const Icon(Icons.restart_alt),
          label: const Text('Clear conversation'),
        ),
      ],
    ),
  );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final live = HomeScope.of(context).usesFirebase;
    return Scaffold(
      appBar: pageBar(context, 'About Atrium'),
      body: AtriumPage(
        children: [
          const BrandRow(),
          const SizedBox(height: 10),
          const PhotoHero(
            photo: 'living_room',
            height: 210,
            child: PhotoTitle('Made for home.'),
          ),
          const SizedBox(height: 12),
          const Intro('Atrium', 'AI Smart Home IoT · university project'),
          TileGroup([
            DetailTile(
              icon: Icons.info_outline,
              title: 'Version',
              subtitle: '1.0.0',
              trailing: StatusPill(
                live ? 'Firebase' : 'Local demo',
                tone: live ? Mood.good : Mood.warning,
              ),
            ),
            DetailTile(
              icon: Icons.grid_view_rounded,
              title: 'Device modules',
              subtitle: 'Door, garage, lighting, climate, security',
            ),
            DetailTile(
              icon: Icons.monitor_heart_outlined,
              title: 'Data sources',
              subtitle: live
                  ? 'Firebase telemetry and local preferences'
                  : 'Simulated telemetry and local preferences',
            ),
          ]),
          const SizedBox(height: 10),
          FeedbackPanel(
            icon: Icons.info_outline,
            title: 'About this session',
            detail: live
                ? 'Atrium uses Firebase to display device readings and send manual commands.'
                : 'Demo mode uses simulated readings, device actions and events.',
          ),
        ],
      ),
    );
  }
}

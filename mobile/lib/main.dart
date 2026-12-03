import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/auth/demo_login_screen.dart';
import 'core/navigation/app_shell.dart';
import 'core/state/home_controller.dart';
import 'core/state/local_preferences.dart';
import 'core/theme/app_theme.dart';
import 'data/mock_repositories/demo_auth_service.dart';
import 'data/mock_repositories/mock_device_repository.dart';
import 'data/mock_repositories/mock_people_repository.dart';
import 'data/services/device_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences? storage;
  try {
    storage = await SharedPreferences.getInstance();
  } catch (error) {
    debugPrint('Local preferences unavailable: $error');
  }
  runApp(SmartHomeApp(storage: storage));
}

class SmartHomeApp extends StatefulWidget {
  const SmartHomeApp({
    super.key,
    this.repository,
    this.storage,
    this.runHeartbeat = true,
  });
  final DeviceRepository? repository;
  final SharedPreferences? storage;
  final bool runHeartbeat;

  @override
  State<SmartHomeApp> createState() => _SmartHomeAppState();
}

class _SmartHomeAppState extends State<SmartHomeApp> {
  final _simulator = MockDeviceRepository();
  final _people = MockPeopleRepository();
  late final _preferences = LocalPreferences(widget.storage);
  late final _home = HomeController(
    widget.repository ?? _simulator,
    widget.repository == null ? _simulator : null,
    _simulator,
    _people,
  );
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  String? _email;

  @override
  void initState() {
    super.initState();
    if (widget.runHeartbeat && widget.repository == null) _simulator.start();
  }

  void _reset() {
    _simulator.reset();
    _people.reset();
    _home.clearActivity();
  }

  void _logout() {
    _messenger.currentState?.clearSnackBars();
    setState(() => _email = null);
  }

  @override
  void dispose() {
    _home.dispose();
    _simulator.dispose();
    _preferences.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HomeScope(
    controller: _home,
    child: ListenableBuilder(
      listenable: _preferences,
      builder: (context, _) => MaterialApp(
        title: 'Atrium',
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: _preferences.theme,
        home: _email == null
            ? DemoLoginScreen(
                auth: const DemoAuthService(),
                onEnter: (email) => setState(() => _email = email),
              )
            : AppShell(
                controller: _home,
                preferences: _preferences,
                email: _email!,
                onLogout: _logout,
                onReset: _reset,
                simulator: widget.repository == null ? _simulator : null,
              ),
      ),
    ),
  );
}

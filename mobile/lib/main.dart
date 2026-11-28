import 'package:flutter/material.dart';

import 'core/auth/demo_login_screen.dart';
import 'core/navigation/app_shell.dart';
import 'core/theme/app_theme.dart';
import 'data/mock_repositories/mock_device_repository.dart';
import 'data/mock_repositories/mock_scenario.dart';
import 'data/services/device_repository.dart';

void main() => runApp(const SmartHomeApp());

class SmartHomeApp extends StatefulWidget {
  const SmartHomeApp({super.key, this.repository});

  /// Optional read-only test seam. It never receives simulated writes.
  final DeviceRepository? repository;

  @override
  State<SmartHomeApp> createState() => _SmartHomeAppState();
}

class _SmartHomeAppState extends State<SmartHomeApp> {
  ThemeMode _mode = ThemeMode.system;
  bool _inDemo = false;
  final _mock = MockDeviceRepository();

  @override
  void dispose() {
    _mock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Smart Home',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: _mode,
      home: _inDemo
          ? AppShell(
              repository: widget.repository ?? _mock,
              commands: widget.repository == null ? _mock : null,
              garageDemo: widget.repository == null ? _mock : null,
              onScenarioChanged: widget.repository == null
                  ? (scenario) => _mock.scenario = scenario
                  : null,
              onExitDemo: () {
                _mock.scenario = MockScenario.completed;
                setState(() => _inDemo = false);
              },
              onThemeChanged: (dark) {
                setState(() => _mode = dark ? ThemeMode.dark : ThemeMode.light);
              },
            )
          : DemoLoginScreen(onEnter: () => setState(() => _inDemo = true)),
    );
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/auth/demo_login_screen.dart';
import 'core/navigation/app_shell.dart';
import 'core/state/home_controller.dart';
import 'core/state/local_preferences.dart';
import 'core/theme/app_theme.dart';
import 'data/firebase/firebase_client.dart';
import 'data/firebase/firebase_cloud_config.dart';
import 'data/mock_repositories/demo_auth_service.dart';
import 'data/mock_repositories/mock_device_repository.dart';
import 'data/mock_repositories/mock_people_repository.dart';
import 'data/services/device_repository.dart';
import 'data/services/firebase_session.dart';
import 'data/services/home_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SharedPreferences? storage;
  try {
    storage = await SharedPreferences.getInstance();
  } catch (error) {
    debugPrint('Local preferences unavailable: $error');
  }
  FirebaseSession? firebase;
  FirebaseEnvironment? environment;
  String? startupIssue;
  const cloud = bool.fromEnvironment('FIREBASE_CLOUD');
  const emulator = bool.fromEnvironment('FIREBASE_EMULATOR');
  final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  if (cloud && emulator) {
    startupIssue =
        'Select one Firebase environment in the build configuration.';
  } else if (cloud) {
    if (android) {
      try {
        firebase = await FirebaseClient.connectToCloud(
          const FirebaseCloudConfig.fromEnvironment(),
        );
        environment = FirebaseEnvironment.cloud;
      } catch (_) {
        startupIssue =
            'Firebase Cloud is unavailable. Check the Android build configuration.';
      }
    } else {
      startupIssue = 'Firebase Cloud mode requires an Android build.';
    }
  } else if (emulator) {
    if (kDebugMode && android) {
      try {
        firebase = await FirebaseClient.connectToEmulator();
        environment = FirebaseEnvironment.emulator;
      } catch (error) {
        debugPrint('Firebase Emulator initialization failed: $error');
        startupIssue =
            'Firebase Emulator initialization failed. The offline demo is available.';
      }
    } else {
      startupIssue = 'Firebase Emulator mode requires an Android debug build.';
    }
  }
  runApp(
    SmartHomeApp(
      storage: storage,
      firebase: firebase,
      firebaseEnvironment: environment ?? FirebaseEnvironment.emulator,
      startupIssue: startupIssue,
    ),
  );
}

class SmartHomeApp extends StatefulWidget {
  const SmartHomeApp({
    super.key,
    this.repository,
    this.storage,
    this.runHeartbeat = true,
    this.firebase,
    this.firebaseEnvironment = FirebaseEnvironment.emulator,
    this.startupIssue,
  });
  final DeviceRepository? repository;
  final SharedPreferences? storage;
  final bool runHeartbeat;
  final FirebaseSession? firebase;
  final FirebaseEnvironment firebaseEnvironment;
  final String? startupIssue;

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
  String? _firebaseEmail;
  ConnectedHome? _connectedHome;
  HomeController? _firebaseHome;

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

  void _openFirebaseHome(String email, FirebaseSession firebase) {
    final repository = firebase.openHome();
    setState(() {
      _connectedHome = repository;
      _firebaseHome = HomeController(
        repository,
        repository,
        repository,
        null,
        connectedHome: repository,
      );
      _firebaseEmail = email;
    });
  }

  Future<void> _logoutFirebase(FirebaseSession firebase) async {
    try {
      await firebase.signOut();
      if (!mounted) return;
      _firebaseHome?.dispose();
      _connectedHome?.dispose();
      _messenger.currentState?.clearSnackBars();
      setState(() {
        _firebaseHome = null;
        _connectedHome = null;
        _firebaseEmail = null;
      });
    } catch (_) {
      _messenger.currentState?.showSnackBar(
        const SnackBar(content: Text('Could not sign out. Try again.')),
      );
    }
  }

  @override
  void dispose() {
    _firebaseHome?.dispose();
    _connectedHome?.dispose();
    _home.dispose();
    _simulator.dispose();
    _preferences.dispose();
    super.dispose();
  }

  Widget _screen() {
    final firebase = widget.firebase;
    final firebaseEmail = _firebaseEmail;
    final firebaseHome = _firebaseHome;
    if (firebase != null && firebaseEmail != null && firebaseHome != null) {
      return AppShell(
        controller: firebaseHome,
        preferences: _preferences,
        email: firebaseEmail,
        onLogout: () => unawaited(_logoutFirebase(firebase)),
        firebaseIdTokenProvider:
            firebase is FirebaseClient ? firebase.currentIdToken : null,
      );
    }
    if (_email case final email?) {
      return AppShell(
        controller: _home,
        preferences: _preferences,
        email: email,
        onLogout: _logout,
        onReset: _reset,
        simulator: widget.repository == null ? _simulator : null,
      );
    }
    return DemoLoginScreen(
      auth: firebase ?? const DemoAuthService(),
      firebaseEnvironment: firebase == null ? null : widget.firebaseEnvironment,
      startupIssue: widget.startupIssue,
      onEnterDemo: () => setState(() => _email = DemoAuthService.email),
      onEnter: (email) {
        if (firebase == null) {
          setState(() => _email = email);
        } else {
          _openFirebaseHome(email, firebase);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => HomeScope(
    controller: _firebaseHome ?? _home,
    child: ListenableBuilder(
      listenable: _preferences,
      builder: (context, _) => MaterialApp(
        title: 'Atrium',
        scaffoldMessengerKey: _messenger,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: _preferences.theme,
        home: _screen(),
      ),
    ),
  );
}

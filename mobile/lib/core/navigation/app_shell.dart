import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/mock_repositories/assistant_demo_session.dart';
import '../../data/mock_repositories/mock_device_repository.dart';
import '../../data/models/home_models.dart';
import '../../data/services/hosted_qwen_assistant_service.dart';
import '../../features/account/settings_screen.dart';
import '../../features/assistant/assistant_screen.dart';
import '../../features/home/alerts_screen.dart';
import '../../features/home/home_screen.dart';
import '../state/home_controller.dart';
import '../state/local_preferences.dart';
import '../widgets/home_widgets.dart';

enum _Tab {
  home('Home', Icons.home_outlined),
  devices('Devices', Icons.grid_view_rounded),
  assistant('Assistant', Icons.auto_awesome_outlined),
  alerts('Alerts', Icons.notifications_none_rounded),
  settings('Settings', Icons.settings_outlined);

  const _Tab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.controller,
    required this.preferences,
    required this.email,
    required this.onLogout,
    this.firebaseIdTokenProvider,
    this.onReset,
    this.simulator,
  });
  final HomeController controller;
  final LocalPreferences preferences;
  final String email;
  final VoidCallback onLogout;
  final FirebaseIdTokenProvider? firebaseIdTokenProvider;
  final VoidCallback? onReset;
  final MockDeviceRepository? simulator;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  final _tab = ValueNotifier(_Tab.home);
  final _chat = ValueNotifier(AssistantDemoSession());
  final _navigator = GlobalKey<NavigatorState>();
  final _seen = <String>{};

  @override
  void initState() {
    super.initState();
    _rememberEvents();
    widget.controller.addListener(_notify);
  }

  void _rememberEvents() {
    _seen.addAll(widget.controller.home.events.map((event) => event.id));
  }

  void _notify() {
    final events = widget.controller.home.events;
    final fresh = events
        .where(
          (event) =>
              !_seen.contains(event.id) &&
              widget.preferences.showsBanner(event.category),
        )
        .firstOrNull;
    _rememberEvents();
    if (fresh == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          widget.controller.home.events.any((event) => event.id == fresh.id)) {
        showMessage(context, fresh.title);
      }
    });
  }

  void _select(_Tab tab) {
    FocusManager.instance.primaryFocus?.unfocus();
    _navigator.currentState?.popUntil((route) => route.isFirst);
    _tab.value = tab;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_notify);
    _tab.dispose();
    _chat.dispose();
    super.dispose();
  }

  void _clearChat() {
    _chat.value.reset();
    _chat.value = AssistantDemoSession();
  }

  void _reset() {
    widget.onReset?.call();
    _rememberEvents();
    _clearChat();
    showMessage(context, 'Demo data restored.');
  }

  Widget _tabs(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_tab, _chat, widget.preferences]),
    builder: (context, _) {
      final state = HomeScope.of(context);
      final preferences = widget.preferences;
      const backendUrl = String.fromEnvironment('ATRIUM_ASSISTANT_BASE_URL');
      final useQwen = state.usesFirebase &&
          widget.firebaseIdTokenProvider != null &&
          backendUrl.trim().isNotEmpty;
      const enableExecution = bool.fromEnvironment('ATRIUM_ASSISTANT_EXECUTION');
      final useExecution = useQwen && enableExecution &&
          Uri.tryParse(backendUrl)?.scheme == 'https';
      return PopScope(
        canPop: _tab.value == _Tab.home,
        onPopInvokedWithResult: (popped, _) {
          if (!popped && _tab.value != _Tab.home) _select(_Tab.home);
        },
        child: IndexedStack(
          index: _tab.value.index,
          sizing: StackFit.expand,
          children: [
            HomeScreen(
              name: preferences.displayName,
              onDevices: () => _select(_Tab.devices),
              onAlerts: () => _select(_Tab.alerts),
              onProfile: () => openProfile(
                context,
                preferences,
                widget.email,
                widget.onLogout,
              ),
            ),
            const DevicesScreen(),
            AssistantScreen(
              session: _chat.value,
              service: useQwen
                  ? HostedQwenAssistantService(
                      baseUrl: backendUrl,
                      idTokenProvider: widget.firebaseIdTokenProvider!,
                    )
                  : MockAssistantService(live: state.usesFirebase),
              aiPreview: useQwen,
              commandController: useExecution ? state : null,
              active: _tab.value == _Tab.assistant,
              live: state.usesFirebase,
              devices: state.loadError
                  ? null
                  : state.telemetry?.where((sample) {
                      final id = HomeDevice.values.asNameMap()[sample.deviceId];
                      return id != null && state.online(id);
                    }).toList(),
            ),
            const AlertsScreen(),
            SettingsScreen(
              email: widget.email,
              preferences: preferences,
              onLogout: widget.onLogout,
              onReset: _reset,
              simulator: widget.simulator,
              onAssistant: () => _select(_Tab.assistant),
              onClearChat: _clearChat,
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final state = HomeScope.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final theme = Theme.of(context);
    final baseStyle = theme.appBarTheme.systemOverlayStyle!;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: baseStyle,
      child: Scaffold(
        body: NavigatorPopHandler<Object?>(
          onPopWithResult: (result) {
            final navigator = _navigator.currentState;
            if (navigator != null) unawaited(navigator.maybePop(result));
          },
          child: Navigator(
            key: _navigator,
            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: _tabs),
          ),
        ),
        bottomNavigationBar: keyboard
            ? null
            : ValueListenableBuilder(
                valueListenable: _tab,
                builder: (context, tab, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: theme.colorScheme.outlineVariant),
                    ),
                  ),
                  child: NavigationBar(
                    selectedIndex: tab.index,
                    onDestinationSelected: (index) =>
                        _select(_Tab.values[index]),
                    destinations: [
                      for (final destination in _Tab.values)
                        NavigationDestination(
                          icon: destination == _Tab.alerts && state.unread > 0
                              ? Badge(
                                  backgroundColor: theme.colorScheme.primary,
                                  child: Icon(destination.icon),
                                )
                              : Icon(destination.icon),
                          label: destination.label,
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

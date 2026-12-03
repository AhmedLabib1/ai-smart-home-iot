import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/home_models.dart';

enum NoticePreference { security, access, devices, general }

class LocalPreferences extends ChangeNotifier {
  LocalPreferences([this._storage])
    : theme = _readTheme(_storage),
      displayName = _storage?.getString('display_name') ?? 'Alex',
      _notices = {
        for (final preference in NoticePreference.values)
          preference:
              _storage?.getBool('notice_${preference.name}') ??
              (preference == NoticePreference.access
                  ? _storage?.getBool('notice_general')
                  : null) ??
              (preference != NoticePreference.general),
      };

  final SharedPreferences? _storage;
  ThemeMode theme;
  String displayName;
  final Map<NoticePreference, bool> _notices;

  static ThemeMode _readTheme(SharedPreferences? storage) =>
      ThemeMode.values.asNameMap()[storage?.getString('theme_mode')] ??
      ThemeMode.light;

  bool enabled(NoticePreference preference) => _notices[preference]!;
  bool showsBanner(EventCategory category) => enabled(switch (category) {
    EventCategory.security => NoticePreference.security,
    EventCategory.devices => NoticePreference.devices,
    EventCategory.access => NoticePreference.access,
    EventCategory.activity => NoticePreference.general,
  });

  Future<void> setTheme(ThemeMode mode) async {
    theme = mode;
    notifyListeners();
    await _storage?.setString('theme_mode', mode.name);
  }

  Future<void> setName(String name) async {
    displayName = name;
    notifyListeners();
    await _storage?.setString('display_name', name);
  }

  Future<void> setNotice(NoticePreference preference, bool value) async {
    _notices[preference] = value;
    notifyListeners();
    await _storage?.setBool('notice_${preference.name}', value);
  }
}

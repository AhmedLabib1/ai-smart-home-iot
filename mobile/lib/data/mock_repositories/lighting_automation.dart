import '../models/home_models.dart';

/// Mirrors the proposed M3 firmware behavior. Keep policy changes here.
class LightingAutomation {
  bool? _previousDecision;

  void settingsChanged() => _previousDecision = null;

  bool step(AutomationSettings settings, int raw, bool ledOn, DateTime at) {
    final bool decision;
    if (settings.schedule.enabled) {
      if (at.toUtc().year < 2024) return ledOn;
      final local = cairoWallTime(at);
      decision = settings.schedule.contains(local.hour * 60 + local.minute);
    } else if (settings.automatic) {
      decision =
          raw < settings.threshold ||
          (raw < settings.threshold + 50 && (_previousDecision ?? false));
    } else {
      return ledOn;
    }
    if (decision == _previousDecision) return ledOn;
    _previousDecision = decision;
    return decision;
  }
}

/// Egypt's modern DST rule from docs/lighting-scheduling.md.
/// The UTC DateTime returned here represents wall-clock fields for display only.
DateTime cairoWallTime(DateTime timestamp) {
  final utc = timestamp.toUtc();
  DateTime lastFriday(int month) {
    final last = DateTime.utc(utc.year, month + 1, 0);
    return last.subtract(Duration(days: (last.weekday - DateTime.friday) % 7));
  }

  final start = lastFriday(4).subtract(const Duration(hours: 2));
  final end = lastFriday(10).subtract(const Duration(hours: 3));
  final dst = utc.year >= 2023 && !utc.isBefore(start) && utc.isBefore(end);
  return utc.add(Duration(hours: dst ? 3 : 2));
}

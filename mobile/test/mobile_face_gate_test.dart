import 'package:ai_smart_home/features/face/mobile_face_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const matched = <String, dynamic>{
    'status': 'matched', 'id': 'local-id', 'similarity': .73,
  };
  bool maySend({
    bool enabled = true,
    bool sameSession = true,
    bool foreground = true,
    bool canSend = true,
    bool explicitUnlock = true,
    Duration age = const Duration(milliseconds: 100),
    Map<String, dynamic> result = matched,
  }) => faceDemoMaySend(
    enabled: enabled,
    sameSession: sameSession,
    foreground: foreground,
    canSend: canSend,
    explicitUnlock: explicitUnlock,
    age: age,
    result: result,
  );
  test('matching, authorized fresh debug-demo request without liveness', () {
    expect(maySend(), isTrue);
  });
  test('default builds do not enable face-to-door demo', () {
    expect(faceDemoUnlockEnabled, isFalse);
    expect(maySend(enabled: false), isFalse);
  });
  test('rejects changed account, background, missing permission and verify-only', () {
    expect(maySend(sameSession: false), isFalse);
    expect(maySend(foreground: false), isFalse);
    expect(maySend(canSend: false), isFalse);
    expect(maySend(explicitUnlock: false), isFalse);
  });
  test('rejects expired, invalid and denied results', () {
    expect(maySend(age: const Duration(seconds: 5)), isFalse);
    expect(maySend(age: const Duration(seconds: -1)), isFalse);
    expect(maySend(result: {...matched, 'status': 'denied'}), isFalse);
    expect(maySend(result: {...matched, 'id': ''}), isFalse);
    expect(maySend(result: {...matched, 'similarity': double.nan}), isFalse);
    expect(maySend(result: {...matched, 'similarity': null}), isFalse);
    expect(maySend(result: {...matched, 'similarity': .49}), isFalse);
    expect(maySend(result: {...matched, 'similarity': 1.01}), isFalse);
    expect(maySend(result: const {}), isFalse);
  });
}

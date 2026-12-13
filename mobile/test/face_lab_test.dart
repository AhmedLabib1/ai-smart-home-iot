import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ai_smart_home/features/face/face_lab_screen.dart';

void main() {
  const channel = MethodChannel('atrium/face_lab');
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('shows the measured model result from Android', (tester) async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'benchmark');
      return <String, Object>{
        'device': 'Test Android',
        'runtime': '1.22.0',
        'abi': 'arm64-v8a',
        'providers': 'CPU',
        'rows': [
          {
            'model': 'YuNet',
            'provider': 'CPU',
            'medianMs': 12.5,
            'p95Ms': 15.0,
            'loadMs': 40.0,
            'pssMb': 100.0,
            'input': '[1, 3, 640, 640]',
          },
        ],
      };
    });
    await tester.pumpWidget(const MaterialApp(home: FaceLabScreen()));
    await tester.tap(find.text('Run CPU benchmark'));
    await tester.pumpAndSettle();
    // Select the outer ListView's Scrollable, not the nested SelectableText.
    await tester.scrollUntilVisible(
      find.text('Median: 12.50 ms'),
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('Median: 12.50 ms'), findsOneWidget);
    expect(find.text('YuNet · CPU'), findsOneWidget);
  });

  testWidgets('shows native failure rather than fake benchmark numbers', (tester) async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'runtime', message: 'Runtime unavailable');
    });
    await tester.pumpWidget(const MaterialApp(home: FaceLabScreen()));
    await tester.tap(find.text('Run CPU benchmark'));
    await tester.pumpAndSettle();
    expect(find.text('Runtime unavailable'), findsOneWidget);
    expect(find.text('Run CPU benchmark'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/core/widgets/keep_screen_on.dart';

void main() {
  testWidgets('switching between kept-on pages keeps the screen on', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const KeepScreenOn(child: Text('擺放')),
      ),
    );
    expect(KeepScreenOn.activeCount, 1);

    nav.currentState!.pushReplacement(
      MaterialPageRoute(builder: (_) => const KeepScreenOn(child: Text('讀書中'))),
    );
    await tester.pumpAndSettle();
    expect(find.text('讀書中'), findsOneWidget);
    expect(KeepScreenOn.activeCount, 1); // 舊頁關掉不影響新頁

    nav.currentState!.pushReplacement(
      MaterialPageRoute(builder: (_) => const Text('首頁')),
    );
    await tester.pumpAndSettle();
    expect(KeepScreenOn.activeCount, 0); // 離開後恢復自動鎖定
  });
}

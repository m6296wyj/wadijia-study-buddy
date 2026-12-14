import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/study/calm_timer.dart';

void main() {
  test('minutes round up and never show seconds', () {
    expect(minutesLeft(const Duration(minutes: 25)), 25);
    expect(minutesLeft(const Duration(minutes: 17, seconds: 1)), 18);
    expect(minutesLeft(const Duration(seconds: 30)), 1);
    expect(minutesLeft(Duration.zero), 0);
  });

  test('ring shrinks with the time left', () {
    const total = Duration(minutes: 20);
    expect(remainingFraction(total, total), 1);
    expect(remainingFraction(total, const Duration(minutes: 5)), 0.25);
    expect(remainingFraction(total, Duration.zero), 0);
  });

  testWidgets('shows only minutes', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: CalmTimer(
          total: Duration(minutes: 25),
          left: Duration(minutes: 12, seconds: 34),
        ),
      ),
    );
    expect(find.textContaining('13'), findsOneWidget);
    expect(find.textContaining('34'), findsNothing);
    expect(find.textContaining(':'), findsNothing);
  });
}

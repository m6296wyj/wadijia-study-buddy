import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/study/time_blocks.dart';

void main() {
  test('25 minutes is 5 full blocks at the start', () {
    expect(
      blockFills(const Duration(minutes: 25), const Duration(minutes: 25)),
      [1, 1, 1, 1, 1],
    );
  });

  test('blocks drain one at a time', () {
    final fills = blockFills(
      const Duration(minutes: 25),
      const Duration(minutes: 17, seconds: 30),
    );
    expect(fills, [0, 0.5, 1, 1, 1]);
  });

  test('40 minutes is 8 blocks, all gone at the end', () {
    expect(
      blockFills(const Duration(minutes: 40), Duration.zero),
      List.filled(8, 0.0),
    );
  });
}

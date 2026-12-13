import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/services/ai/mock_ai_service.dart';

void main() {
  test('mock quiz returns requested count with valid answers', () async {
    final quiz = await MockAiService().generateQuiz('綜合', count: 2);
    expect(quiz, hasLength(2));
    for (final q in quiz) {
      expect(q.answerIndex, inInclusiveRange(0, q.options.length - 1));
    }
  });
}

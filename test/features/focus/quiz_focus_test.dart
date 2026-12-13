import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/quiz/quiz_page.dart';
import 'package:kids_ai_learn/services/ai/mock_ai_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'idle on a question offers help, and hint removes a wrong option',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(MaterialApp(home: QuizPage(ai: MockAiService())));
      await tester.pump(const Duration(milliseconds: 500)); // 載入題目
      expect(find.text('1 + 2 等於多少？'), findsOneWidget);
      expect(find.byType(FilledButton), findsNWidgets(3));

      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.text('需要幫忙嗎？'), findsOneWidget);

      await tester.tap(find.text('給我提示'));
      await tester.pumpAndSettle();
      expect(find.text('需要幫忙嗎？'), findsNothing);
      expect(find.text('2'), findsNothing); // 錯誤選項被拿掉
      expect(find.text('3'), findsOneWidget); // 正確答案還在
    },
  );
}

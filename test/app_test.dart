import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/app/app.dart';

void main() {
  testWidgets('home shows both learning entries', (tester) async {
    await tester.pumpWidget(const KidsAiLearnApp());
    expect(find.text('問問AI老師'), findsOneWidget);
    expect(find.text('趣味小測驗'), findsOneWidget);
  });
}

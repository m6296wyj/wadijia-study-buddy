import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/app/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home shows both learning entries', (tester) async {
    SharedPreferences.setMockInitialValues({'parent.cameraEnabled': false});
    await tester.pumpWidget(const KidsAiLearnApp());
    await tester.pumpAndSettle();
    expect(find.text('問問AI老師'), findsOneWidget);
    expect(find.text('趣味小測驗'), findsOneWidget);
  });
}

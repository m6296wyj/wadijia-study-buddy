import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/app/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('home shows only the study helper', (tester) async {
    SharedPreferences.setMockInitialValues({'parent.cameraEnabled': false});
    await tester.pumpWidget(const KidsAiLearnApp());
    await tester.pumpAndSettle();
    expect(find.text('讀書小幫手'), findsOneWidget);
    expect(find.text('英文小對話'), findsNothing);
    expect(find.text('問問AI老師'), findsNothing);
    expect(find.text('趣味小測驗'), findsNothing);
  });
}

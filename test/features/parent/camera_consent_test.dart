import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/app/app.dart';
import 'package:kids_ai_learn/features/parent/parent_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('first launch asks parent; declining is remembered', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const KidsAiLearnApp());
    await tester.pumpAndSettle();
    expect(find.text('家長請看：鏡頭小幫手'), findsOneWidget);

    await tester.tap(find.text('先不要'));
    await tester.pumpAndSettle();
    expect(await ParentSettings.cameraEnabled(), isFalse);
  });

  testWidgets('enabling requires passing the parent gate', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const KidsAiLearnApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    expect(find.text('請家長回答'), findsOneWidget);

    final question = tester.widget<Text>(find.textContaining('+ ')).data!;
    final nums = RegExp(
      r'\d+',
    ).allMatches(question).map((m) => int.parse(m[0]!)).toList();
    await tester.enterText(
      find.byKey(const Key('parentGateAnswer')),
      '${nums[0] + nums[1]}',
    );
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(await ParentSettings.cameraEnabled(), isTrue);
  });

  testWidgets('wrong answer does not enable the camera', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const KidsAiLearnApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('開啟'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('parentGateAnswer')), '0');
    await tester.tap(find.text('確定'));
    await tester.pumpAndSettle();
    expect(await ParentSettings.cameraEnabled(), isNull);
  });
}

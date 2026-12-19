import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/history/history_page.dart';
import 'package:kids_ai_learn/features/history/study_record.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<Moment> secs(Moment m, int n) => List.filled(n, m);

StudyRecord rec(
  String tl, {
  bool cam = true,
  int la = 0,
  int ls = 0,
  int sl = 0,
  int cb = 0,
}) => StudyRecord(
  startedAt: DateTime(2026, 12, 18, 16, 5),
  plannedMinutes: 25,
  timeline: tl.split('').map(Moment.of).toList(),
  cameraOk: cam,
  endedEarly: false,
  lookingAround: la,
  leftSeat: ls,
  sleepy: sl,
  comebacks: cb,
);

void main() {
  group('SessionLog.toMinutes', () {
    test('每 60 秒一格，取最多的狀態', () {
      final s = [
        ...secs(Moment.focused, 50),
        ...secs(Moment.drifting, 10),
        ...secs(Moment.drifting, 40),
        ...secs(Moment.focused, 20),
      ];
      expect(SessionLog.toMinutes(s), [Moment.focused, Moment.drifting]);
    });

    test('一樣多時分心優先', () {
      final s = [...secs(Moment.focused, 30), ...secs(Moment.drifting, 30)];
      expect(SessionLog.toMinutes(s), [Moment.drifting]);
    });

    test('最後不到 10 秒的零頭不算', () {
      final s = [...secs(Moment.focused, 60), ...secs(Moment.drifting, 5)];
      expect(SessionLog.toMinutes(s), [Moment.focused]);
    });
  });

  group('RecordSummary', () {
    test('鏡頭沒開只記時間', () {
      expect(RecordSummary.of(rec('uuu', cam: false)).trend, contains('鏡頭沒有開'));
    });

    test('後半段變分心，建議休息', () {
      final s = RecordSummary.of(rec('ffffffffdddddddd'));
      expect(s.trend, contains('後半段開始容易分心'));
      expect(s.tip, contains('休息'));
    });

    test('越來越專心', () {
      expect(RecordSummary.of(rec('ddddddffffffff')).trend, contains('越來越專心'));
    });

    test('整段穩定，最常東張西望給對應建議，並稱讚自己回來', () {
      final s = RecordSummary.of(rec('ffffffffff', la: 2, ls: 1, cb: 2));
      expect(s.trend, contains('很穩定'));
      expect(s.tip, contains('東張西望'));
      expect(s.tip, contains('2 次自己回來'));
    });

    test('都看不到孩子', () {
      expect(RecordSummary.of(rec('uuuu')).trend, contains('看不到孩子'));
    });
  });

  group('StudyHistory', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('存取、新的在前、不到一分鐘不記、可以刪除', () async {
      await StudyHistory.add(rec(''));
      await StudyHistory.add(rec('ff'));
      await StudyHistory.add(rec('fffd', la: 1));
      final all = await StudyHistory.all();
      expect(all.length, 2);
      expect(all.first.minutes, 4);
      expect(all.first.lookingAround, 1);
      expect(all.first.timeline.last, Moment.drifting);
      await StudyHistory.clear();
      expect(await StudyHistory.all(), isEmpty);
    });

    test('最多保留 maxRecords 筆', () async {
      for (var i = 0; i < StudyHistory.maxRecords + 5; i++) {
        await StudyHistory.add(rec('f'));
      }
      expect((await StudyHistory.all()).length, StudyHistory.maxRecords);
    });
  });

  testWidgets('紀錄頁列出每一次，點進去看大概方向', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await StudyHistory.add(rec('ffffffffdddddddd', la: 3));
    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.pumpAndSettle();
    expect(find.text('讀了 16 分鐘'), findsOneWidget);
    expect(find.textContaining('後半段開始容易分心'), findsOneWidget);

    await tester.tap(find.text('讀了 16 分鐘'));
    await tester.pumpAndSettle();
    expect(find.text('這次的大概方向'), findsOneWidget);
    expect(find.text('3 次'), findsOneWidget);
  });

  testWidgets('沒有紀錄時顯示說明', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HistoryPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('還沒有紀錄'), findsOneWidget);
  });

  test('formatWhen', () {
    expect(formatWhen(DateTime(2026, 12, 18, 16, 5)), '12/18（五）下午 4:05');
  });
}

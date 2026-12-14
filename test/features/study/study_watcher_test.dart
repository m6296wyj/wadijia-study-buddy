import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/focus/camera/face_reading.dart';
import 'package:kids_ai_learn/features/study/study_watcher.dart';

const writing = FaceSample(
  facePresent: true,
  yaw: 5,
  pitch: -45,
  leftEyeOpen: 0.6,
  rightEyeOpen: 0.6,
);
const turned = FaceSample(
  facePresent: true,
  yaw: 60,
  leftEyeOpen: 0.9,
  rightEyeOpen: 0.9,
);
const closed = FaceSample(
  facePresent: true,
  yaw: 0,
  leftEyeOpen: 0.05,
  rightEyeOpen: 0.05,
);
const gone = FaceSample.none();

void main() {
  late List<StudyAlert> alerts;
  setUp(() => alerts = []);

  StudyWatcher build(FakeAsync async) {
    final start = DateTime(2026);
    return StudyWatcher(
      onAlert: alerts.add,
      now: () => start.add(async.elapsed),
    );
  }

  void feed(FakeAsync async, StudyWatcher w, FaceSample s, Duration total) {
    const frame = Duration(milliseconds: 333);
    for (var t = Duration.zero; t < total; t += frame) {
      w.addSample(s);
      async.elapse(frame);
    }
    w.addSample(s);
  }

  test('head down writing is not a distraction', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, writing, const Duration(minutes: 5));
      expect(alerts, isEmpty);
      expect(w.focusedTime.inSeconds, closeTo(300, 2));
    });
  });

  test('looking sideways 15 seconds triggers a reminder', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, writing, const Duration(seconds: 6)); // 記下坐好的方向
      feed(async, w, turned, const Duration(seconds: 13));
      expect(alerts, isEmpty);
      feed(async, w, turned, const Duration(seconds: 3));
      expect(alerts, [StudyAlert.lookingAround]);
    });
  });

  test(
    'face missing briefly (writing) is tolerated, 30 seconds means left seat',
    () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, gone, const Duration(seconds: 20));
        feed(async, w, writing, const Duration(seconds: 5));
        feed(async, w, gone, const Duration(seconds: 20));
        expect(alerts, isEmpty);
        feed(async, w, gone, const Duration(seconds: 12));
        expect(alerts, [StudyAlert.leftSeat]);
      });
    },
  );

  test('eyes closed 10 seconds suggests stretching', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, closed, const Duration(seconds: 11));
      expect(alerts, [StudyAlert.sleepy]);
    });
  });

  test('repeats at most twice, then waits quietly', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, gone, const Duration(minutes: 5));
      expect(alerts, [
        StudyAlert.leftSeat,
        StudyAlert.stillAway,
        StudyAlert.stillAway,
      ]);
    });
  });

  test('coming back after a reminder gets praise', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, writing, const Duration(seconds: 6));
      feed(async, w, turned, const Duration(seconds: 16));
      feed(async, w, writing, const Duration(seconds: 1));
      expect(alerts, [StudyAlert.lookingAround]);
      feed(async, w, writing, const Duration(seconds: 3));
      expect(alerts, [StudyAlert.lookingAround, StudyAlert.welcomeBack]);
    });
  });

  test('no reminders during a break', () {
    fakeAsync((async) {
      final w = build(async)..pause();
      feed(async, w, gone, const Duration(minutes: 2));
      expect(alerts, isEmpty);
    });
  });

  test('tablet placed to the side: facing the homework is focus', () {
    fakeAsync((async) {
      final w = build(async);
      // 平板放左邊，孩子看前方作業：從鏡頭看頭轉了 50 度。
      const forward = FaceSample(
        facePresent: true,
        yaw: 50,
        pitch: -30,
        leftEyeOpen: 0.7,
        rightEyeOpen: 0.7,
      );
      feed(async, w, forward, const Duration(minutes: 2));
      expect(alerts, isEmpty);
      expect(w.baseYaw, 50);

      // 轉頭看另一邊（相對坐好的方向偏了 50 度）才算東張西望。
      const other = FaceSample(
        facePresent: true,
        yaw: 0,
        leftEyeOpen: 0.9,
        rightEyeOpen: 0.9,
      );
      feed(async, w, other, const Duration(seconds: 16));
      expect(alerts, [StudyAlert.lookingAround]);
    });
  });

  test('no looking-around judgement before the direction is learned', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, turned, const Duration(seconds: 30));
      expect(alerts, isEmpty);
    });
  });
}

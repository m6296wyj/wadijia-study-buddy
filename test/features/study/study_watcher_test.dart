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
  pitch: -10,
  yaw: 60,
  leftEyeOpen: 0.9,
  rightEyeOpen: 0.9,
);
const closed = FaceSample(
  facePresent: true,
  pitch: -10,
  yaw: 0,
  leftEyeOpen: 0.05,
  rightEyeOpen: 0.05,
);
const gone = FaceSample.none();
// 坐著、頭沒有低下（臉消失時不會被當成低頭寫字）。
const facing = FaceSample(
  facePresent: true,
  yaw: 5,
  pitch: 5,
  leftEyeOpen: 0.8,
  rightEyeOpen: 0.8,
);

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

  // 真的畫面頭會一直小幅晃動（實測寫字時約 ±2 度）。MediaPipe 的樣本加上
  // 0、+2、-2 輪流的晃動：1.5 秒中位數不變，但不會被計分池當成「完全不動」。
  var tick = 0;
  FaceSample jitter(FaceSample s) {
    if (!s.facePresent || s.lookDown == null || s.yaw == null) return s;
    final d = const [0.0, 2.0, -2.0][tick++ % 3];
    return FaceSample(
      facePresent: true,
      yaw: s.yaw! + d,
      pitch: s.pitch == null ? null : s.pitch! - d,
      leftEyeOpen: s.leftEyeOpen,
      rightEyeOpen: s.rightEyeOpen,
      lookDown: s.lookDown,
      lookSide: s.lookSide,
      jawOpen: s.jawOpen,
      box: s.box,
    );
  }

  void feed(
    FakeAsync async,
    StudyWatcher w,
    FaceSample s,
    Duration total, {
    bool steady = false,
  }) {
    const frame = Duration(milliseconds: 333);
    for (var t = Duration.zero; t < total; t += frame) {
      w.addSample(steady ? s : jitter(s));
      async.elapse(frame);
    }
    w.addSample(steady ? s : jitter(s));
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
      feed(async, w, writing, const Duration(seconds: 25)); // 學到看作業的方向
      feed(async, w, turned, const Duration(seconds: 13));
      expect(alerts, isEmpty);
      feed(async, w, turned, const Duration(seconds: 3));
      expect(alerts, [StudyAlert.lookingAround]);
    });
  });

  test('face flickering in and out is tolerated', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, writing, const Duration(seconds: 2));
      for (var i = 0; i < 12; i++) {
        feed(async, w, gone, const Duration(seconds: 3));
        feed(async, w, writing, const Duration(seconds: 5));
      }
      expect(alerts, isEmpty);
    });
  });

  test('30 seconds without a face means left seat', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, facing, const Duration(seconds: 2));
      feed(async, w, gone, const Duration(seconds: 28));
      expect(alerts, isEmpty);
      feed(async, w, gone, const Duration(seconds: 3));
      expect(alerts, [StudyAlert.leftSeat]);
    });
  });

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
      feed(async, w, facing, const Duration(seconds: 2));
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
      feed(async, w, writing, const Duration(seconds: 25));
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
        pitch: -10,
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

  test('child does not need to sit still at the start', () {
    fakeAsync((async) {
      final w = build(async);
      // 一開始先東看西看 10 秒，之後才開始寫作業（平板在側邊，看作業時 yaw=50）。
      const forward = FaceSample(
        facePresent: true,
        pitch: -10,
        yaw: 50,
        leftEyeOpen: 0.7,
        rightEyeOpen: 0.7,
      );
      feed(async, w, turned, const Duration(seconds: 10));
      feed(async, w, forward, const Duration(minutes: 3));
      expect(alerts, isEmpty);
      expect(w.baseYaw, 50);
    });
  });

  test('moving the tablet: direction follows within the window', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, writing, const Duration(minutes: 3)); // yaw 5
      const moved = FaceSample(
        facePresent: true,
        pitch: -10,
        yaw: -45,
        leftEyeOpen: 0.7,
        rightEyeOpen: 0.7,
      );
      // 平板移到另一邊：一開始會被提醒，之後方向跟上就不再提醒。
      feed(async, w, moved, const Duration(minutes: 4));
      expect(w.baseYaw, -45);
      final before = alerts.length;
      feed(async, w, moved, const Duration(minutes: 2));
      expect(alerts.length, before);
    });
  });

  const ahead = FaceSample(
    facePresent: true,
    yaw: 20,
    pitch: 10,
    leftEyeOpen: 0.8,
    rightEyeOpen: 0.8,
  );
  FaceSample yawAt(double yaw) => FaceSample(
    facePresent: true,
    yaw: yaw,
    pitch: 10,
    leftEyeOpen: 0.8,
    rightEyeOpen: 0.8,
  );

  test(
    'jittery readings while looking away still count (real device data)',
    () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, ahead, const Duration(seconds: 30));
        // 實機數據：坐好約 20 度，轉頭時在 22～52 度之間跳動。
        for (final y in [
          52,
          35,
          22,
          40,
          24,
          45,
          38,
          48,
          25,
          47,
          36,
          45,
          39,
          52,
          26,
          44,
          41,
          50,
          23,
          46,
        ]) {
          feed(async, w, yawAt(y.toDouble()), const Duration(seconds: 1));
        }
        expect(alerts, [StudyAlert.lookingAround]);
      });
    },
  );

  test('head turned so far the face disappears counts as looking around', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, ahead, const Duration(seconds: 30));
      feed(async, w, yawAt(55), const Duration(seconds: 1));
      feed(async, w, gone, const Duration(seconds: 16));
      expect(alerts, [StudyAlert.lookingAround]);
    });
  });

  test('head down so far the face disappears is still writing', () {
    fakeAsync((async) {
      final w = build(async);
      const down = FaceSample(
        facePresent: true,
        yaw: 20,
        pitch: -30,
        leftEyeOpen: 0.5,
        rightEyeOpen: 0.5,
      );
      feed(async, w, ahead, const Duration(seconds: 30));
      feed(async, w, down, const Duration(seconds: 2));
      feed(async, w, gone, const Duration(minutes: 2));
      expect(alerts, isEmpty);
      expect(w.focusedTime.inSeconds, greaterThan(140));
      // 太久（超過 3 分鐘）就當作離座。
      feed(async, w, gone, const Duration(minutes: 2));
      expect(alerts.first, StudyAlert.leftSeat);
    });
  });

  test('eyelids lowered while looking down at paper is not sleepy', () {
    fakeAsync((async) {
      final w = build(async);
      const reading = FaceSample(
        facePresent: true,
        yaw: 20,
        pitch: -25,
        leftEyeOpen: 0.05,
        rightEyeOpen: 0.1,
      );
      feed(async, w, reading, const Duration(minutes: 1));
      expect(alerts, isEmpty);
    });
  });

  test('face never seen: says it cannot see, not that the child left', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, gone, const Duration(minutes: 2));
      expect(alerts, [StudyAlert.cantSee]);
      expect(w.focusedTime, Duration.zero);
    });
  });

  test('many short look-aways add up (30 s within 60 s)', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, ahead, const Duration(seconds: 30));
      // 每次轉開 6 秒、回來 4 秒：每次都不到 15 秒門檻。
      for (var i = 0; i < 6; i++) {
        feed(async, w, yawAt(60), const Duration(seconds: 6));
        feed(async, w, ahead, const Duration(seconds: 4));
      }
      expect(alerts.first, StudyAlert.lookingAround);
    });
  });

  test('frequent long blinks over a minute means sleepy (PERCLOS)', () {
    fakeAsync((async) {
      final w = build(async);
      const shut = FaceSample(
        facePresent: true,
        yaw: 20,
        pitch: 10,
        leftEyeOpen: 0.05,
        rightEyeOpen: 0.05,
      );
      // 每 5 秒裡閉眼 2 秒：每次都不到 10 秒，但一分鐘裡閉眼 40%。
      for (var i = 0; i < 14; i++) {
        feed(async, w, shut, const Duration(seconds: 2));
        feed(async, w, ahead, const Duration(seconds: 3));
      }
      expect(alerts, contains(StudyAlert.sleepy));
    });
  });

  test('normal blinking is not sleepy', () {
    fakeAsync((async) {
      final w = build(async);
      const blink = FaceSample(
        facePresent: true,
        yaw: 20,
        pitch: 10,
        leftEyeOpen: 0.05,
        rightEyeOpen: 0.05,
      );
      for (var i = 0; i < 30; i++) {
        feed(async, w, blink, const Duration(milliseconds: 300));
        feed(async, w, ahead, const Duration(seconds: 4));
      }
      expect(alerts, isEmpty);
    });
  });

  test('looking away does not drag the learned direction (device data)', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, yawAt(42), const Duration(seconds: 25));
      expect(w.baseYaw, 42);
      for (final y in [61, 22, 27, 29, 20, 24, 33, 11, 19, 25]) {
        feed(async, w, yawAt(y.toDouble()), const Duration(seconds: 3));
      }
      expect(w.baseYaw, 42);
    });
  });

  // 實機數據：平板在側邊，低頭寫字約 左右 24°、上下 -12°；抬頭看前方約 +11～+18°。
  FaceSample pose(double yaw, double pitch) => FaceSample(
    facePresent: true,
    yaw: yaw,
    pitch: pitch,
    leftEyeOpen: 0.7,
    rightEyeOpen: 0.7,
  );

  test('head down writing (device data) is focus', () {
    fakeAsync((async) {
      final w = build(async);
      for (var i = 0; i < 40; i++) {
        feed(async, w, pose(24, -12), const Duration(seconds: 2));
        feed(async, w, pose(26, -7), const Duration(seconds: 1));
        feed(async, w, pose(23, -15), const Duration(seconds: 1));
      }
      expect(alerts, isEmpty);
      expect(w.basePitch, closeTo(-12, 3));
    });
  });

  test('head up for a long time (device data) is a reminder', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, pose(24, -12), const Duration(seconds: 30));
      feed(async, w, pose(23, 15), const Duration(seconds: 18));
      expect(alerts, isEmpty);
      feed(async, w, pose(21, 17), const Duration(seconds: 4));
      expect(alerts, [StudyAlert.lookingAround]);
      feed(async, w, pose(24, -12), const Duration(seconds: 4));
      expect(alerts.last, StudyAlert.welcomeBack);
    });
  });

  test('looking up briefly to think is fine', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, pose(24, -12), const Duration(seconds: 30));
      for (var i = 0; i < 10; i++) {
        feed(async, w, pose(23, 15), const Duration(seconds: 4));
        feed(async, w, pose(24, -12), const Duration(seconds: 20));
      }
      expect(alerts, isEmpty);
    });
  });

  test('starting with head up, then writing: head-up is still caught', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, pose(24, 11), const Duration(seconds: 15));
      feed(async, w, pose(24, -12), const Duration(seconds: 30));
      expect(w.basePitch, lessThan(0));
      feed(async, w, pose(23, 16), const Duration(seconds: 22));
      expect(alerts, contains(StudyAlert.lookingAround));
    });
  });

  test('tablet far to the side (Xiaomi data): looking up is still caught', () {
    fakeAsync((async) {
      final w = build(async);
      for (var i = 0; i < 10; i++) {
        feed(async, w, pose(-54, 1), const Duration(seconds: 2));
        feed(async, w, pose(-52, 4), const Duration(seconds: 1));
      }
      expect(alerts, isEmpty);
      for (final p in [15, 14, 17, 16, 14, 15, 16, 17, 15, 14, 16, 15]) {
        feed(async, w, pose(-47, p.toDouble()), const Duration(seconds: 2));
      }
      expect(alerts, [StudyAlert.lookingAround]);
    });
  });

  test('status label follows what the helper sees', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, pose(24, -12), const Duration(seconds: 5));
      expect(w.status.label, '準備中');
      feed(async, w, pose(24, -12), const Duration(seconds: 25));
      expect(w.status, const StudyStatus('寫作業中', StatusTone.good));
      feed(async, w, pose(23, 16), const Duration(seconds: 3));
      expect(w.status.tone, StatusTone.neutral); // 抬頭可能在想題目
      feed(async, w, pose(60, -12), const Duration(seconds: 3));
      expect(w.status, const StudyStatus('回來寫吧', StatusTone.warm));
      w.pause();
      expect(w.status.label, '休息中');
      for (final bad in ['不專心', '分心']) {
        expect(w.status.label, isNot(contains(bad)));
      }
    });
  });

  group('平板放正前方', () {
    // 正前方時低頭寫字只有約 -10 度，眼皮垂下時常被讀成閉眼。
    const frontWriting = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: -10,
      leftEyeOpen: 0.7,
      rightEyeOpen: 0.7,
    );
    const frontWritingLidsDown = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: -11,
      leftEyeOpen: 0.1,
      rightEyeOpen: 0.1,
    );
    // 抬頭看題目或課本（比寫字高約 15 度）。
    const lookUpAtBook = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: 5,
      leftEyeOpen: 0.8,
      rightEyeOpen: 0.8,
    );

    test('低頭寫字眼皮垂下，不會被說想睡', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, frontWriting, const Duration(seconds: 30));
        for (var i = 0; i < 20; i++) {
          feed(async, w, frontWritingLidsDown, const Duration(seconds: 4));
          feed(async, w, frontWriting, const Duration(seconds: 2));
        }
        expect(alerts, isEmpty);
      });
    });

    test('寫一下、抬頭看一下課本交替，不會被提醒', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, frontWriting, const Duration(seconds: 30));
        for (var i = 0; i < 20; i++) {
          feed(async, w, lookUpAtBook, const Duration(seconds: 8));
          feed(async, w, frontWriting, const Duration(seconds: 6));
        }
        expect(alerts, isEmpty);
      });
    });

    test('頭沒低下卻閉眼，仍然算想睡', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, frontWriting, const Duration(seconds: 30));
        const dozing = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: 2,
          leftEyeOpen: 0.05,
          rightEyeOpen: 0.05,
        );
        feed(async, w, dozing, const Duration(seconds: 12));
        expect(alerts, contains(StudyAlert.sleepy));
      });
    });

    test('一直抬頭還是會提醒', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, frontWriting, const Duration(seconds: 30));
        feed(async, w, lookUpAtBook, const Duration(seconds: 25));
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });

    test('低頭寫字低到看不到臉，不會一直叫他回來', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, frontWriting, const Duration(seconds: 30));
        // 寫一陣子頭低到臉不見，抬一下又看得到，反覆好幾次。
        for (var i = 0; i < 6; i++) {
          feed(async, w, gone, const Duration(seconds: 50));
          feed(async, w, frontWriting, const Duration(seconds: 5));
        }
        expect(alerts, isEmpty);
      });
    });
  });

  group('MediaPipe 的「眼睛往下看」', () {
    // 頭幾乎沒低（平板很低或孩子坐很直），只有眼睛往下看紙。
    const eyesOnPaper = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: 3,
      leftEyeOpen: 0.15,
      rightEyeOpen: 0.15,
      lookDown: 0.5,
    );
    const eyesShut = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: 3,
      leftEyeOpen: 0.05,
      rightEyeOpen: 0.05,
      lookDown: 0.05,
    );

    test('頭沒低、眼睛往下看紙，不算想睡', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, facing, const Duration(seconds: 30));
        feed(async, w, eyesOnPaper, const Duration(seconds: 60));
        expect(alerts, isNot(contains(StudyAlert.sleepy)));
      });
    });

    test('眼睛真的閉著（沒往下看），還是算想睡', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, facing, const Duration(seconds: 30));
        feed(async, w, eyesShut, const Duration(seconds: 12));
        expect(alerts, contains(StudyAlert.sleepy));
      });
    });

    // MediaPipe 寫字中的樣子（有 lookDown 這個數字）。
    const mpWriting = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: -8,
      leftEyeOpen: 0.5,
      rightEyeOpen: 0.5,
      lookDown: 0.5,
    );

    test('鏡頭轉去照天花板（臉不見），不會一直說在讀書', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWriting, const Duration(seconds: 30));
        feed(async, w, gone, const Duration(seconds: 70));
        expect(w.status.label, isNot('寫作業中'));
        expect(alerts, contains(StudyAlert.leftSeat));
      });
    });

    test('頭低到門檻以下才不見，先當成低頭寫字一小段時間', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWriting, const Duration(seconds: 30));
        const veryLow = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: -30,
          leftEyeOpen: 0.5,
          rightEyeOpen: 0.5,
          lookDown: 0.5,
        );
        feed(async, w, veryLow, const Duration(seconds: 2));
        feed(async, w, gone, const Duration(seconds: 10));
        expect(w.status.label, '寫作業中');
        expect(alerts, isEmpty);
      });
    });
  });

  group('會遇到的狀況（實測後補）', () {
    // 實測：手機平放、離得近，寫字時頭約 -40 度、眼睛往下 0.3～0.5、眼皮垂下。
    const write = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: -40,
      leftEyeOpen: 0.4,
      rightEyeOpen: 0.4,
      lookDown: 0.4,
      box: (x: 0.3, y: 0.62, w: 0.3, h: 0.25),
    );

    test('低頭寫字、臉從畫面下緣滑出去 30 秒：還是寫作業中，計時不暫停', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, write, const Duration(seconds: 40));
        feed(async, w, gone, const Duration(seconds: 30));
        expect(w.status.label, '寫作業中');
        expect(w.awayFor, Duration.zero);
        expect(alerts, isEmpty);
      });
    });

    test('臉從畫面下緣出去超過 1 分多鐘：算離開', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, write, const Duration(seconds: 40));
        feed(async, w, gone, const Duration(seconds: 90));
        expect(alerts, contains(StudyAlert.leftSeat));
        expect(w.awayFor, greaterThan(Duration.zero));
      });
    });

    test('眼睛數字讀不到的孩子（一直是 0）：寫字不會被一直提醒', () {
      fakeAsync((async) {
        final w = build(async);
        const noEyes = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: -40,
          leftEyeOpen: 0.4,
          rightEyeOpen: 0.4,
          lookDown: 0,
        );
        feed(async, w, noEyes, const Duration(minutes: 5));
        expect(alerts, isEmpty);
        expect(w.status.label, '寫作業中');
        expect(w.eyeMode, contains('頭的角度'));
      });
    });

    test('寫字時眼皮垂得很低（0.18）不算想睡', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, write, const Duration(seconds: 30));
        const lowLids = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: -10,
          leftEyeOpen: 0.18,
          rightEyeOpen: 0.18,
          lookDown: 0.2,
        );
        feed(async, w, lowLids, const Duration(seconds: 60));
        expect(alerts, isNot(contains(StudyAlert.sleepy)));
      });
    });

    test('寫字中瞄幾次鏡頭（每次 2 秒）不提醒', () {
      fakeAsync((async) {
        final w = build(async);
        const peek = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: -40,
          leftEyeOpen: 1,
          rightEyeOpen: 1,
          lookDown: 0.01,
        );
        for (var i = 0; i < 10; i++) {
          feed(async, w, write, const Duration(seconds: 20));
          feed(async, w, peek, const Duration(seconds: 2));
        }
        expect(alerts, isEmpty);
      });
    });

    test('頭低著、眼睛往上盯著鏡頭（頭的角度跟寫字一樣）：在看平板，會提醒', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, write, const Duration(seconds: 40));
        const stare = FaceSample(
          facePresent: true,
          yaw: -4,
          pitch: -40,
          leftEyeOpen: 1,
          rightEyeOpen: 1,
          lookDown: 0.01,
        );
        feed(async, w, stare, const Duration(seconds: 20));
        expect(w.status.label, '在看平板');
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });
  });

  group('離開座位時計時暫停', () {
    test('看不到人 20 秒以上才算離開；回來就恢復', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, facing, const Duration(seconds: 40));
        feed(async, w, const FaceSample.none(), const Duration(seconds: 10));
        expect(w.awayFor, Duration.zero);
        feed(async, w, const FaceSample.none(), const Duration(seconds: 20));
        expect(w.awayFor, greaterThanOrEqualTo(const Duration(seconds: 20)));
        feed(async, w, writing, const Duration(seconds: 3));
        expect(w.awayFor, Duration.zero);
      });
    });

    test('擦橡皮擦、翻頁（臉不見幾秒）不暫停', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, writing, const Duration(seconds: 40));
        feed(async, w, const FaceSample.none(), const Duration(seconds: 5));
        expect(w.awayFor, Duration.zero);
      });
    });
  });

  group('一直看著平板', () {
    // MediaPipe：寫字時頭比「對著鏡頭」低、眼睛往下看。
    const mpWrite = FaceSample(
      facePresent: true,
      yaw: 2,
      pitch: -18,
      leftEyeOpen: 0.6,
      rightEyeOpen: 0.6,
      lookDown: 0.5,
    );
    // 正對鏡頭、眼睛沒往下看。
    const stare = FaceSample(
      facePresent: true,
      yaw: 1,
      pitch: 0,
      leftEyeOpen: 0.9,
      rightEyeOpen: 0.9,
      lookDown: 0.05,
    );

    test('盯著平板 15 秒會提醒，狀態是「在看平板」', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWrite, const Duration(seconds: 40));
        feed(async, w, stare, const Duration(seconds: 15));
        expect(w.status.label, '在看平板');
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });

    test('瞄一下倒數（幾秒）不提醒', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWrite, const Duration(seconds: 40));
        for (var i = 0; i < 6; i++) {
          feed(async, w, stare, const Duration(seconds: 2));
          feed(async, w, mpWrite, const Duration(seconds: 25));
        }
        expect(alerts, isEmpty);
      });
    });

    test('一開始就盯著平板（還沒學到寫字姿勢）也會提醒', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, stare, const Duration(seconds: 20));
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });

    test('一開始就沒在寫、看著鏡頭眼睛飄來飄去：不會顯示寫作業中，久了會提醒', () {
      fakeAsync((async) {
        final w = build(async);
        // 平板放得比臉低：頭擺正、只用眼睛往下看鏡頭，頭相對鏡頭是抬高的。
        // 眼睛左右飄，沒往下看紙。
        for (var i = 0; i < 12; i++) {
          feed(
            async,
            w,
            FaceSample(
              facePresent: true,
              yaw: i.isEven ? 8 : -6,
              pitch: 20,
              leftEyeOpen: 0.9,
              rightEyeOpen: 0.9,
              lookDown: 0.08,
            ),
            const Duration(seconds: 2),
          );
          expect(w.status.label, isNot('寫作業中'));
        }
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });

    test('頭不動、只有眼睛從紙上飄開發呆：不是寫作業中', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWrite, const Duration(seconds: 40));
        // 頭的角度跟寫字時一樣，只有眼睛沒在看紙。
        const drift = FaceSample(
          facePresent: true,
          yaw: 2,
          pitch: -18,
          leftEyeOpen: 0.9,
          rightEyeOpen: 0.9,
          lookDown: 0.1,
        );
        feed(async, w, drift, const Duration(seconds: 25));
        expect(w.status.label, isNot('寫作業中'));
        expect(alerts, contains(StudyAlert.lookingAround));
      });
    });

    test('只用眼睛往下看紙寫字（頭沒低）一直是寫作業中', () {
      fakeAsync((async) {
        final w = build(async);
        const eyesOnly = FaceSample(
          facePresent: true,
          yaw: 3,
          pitch: -6,
          leftEyeOpen: 0.5,
          rightEyeOpen: 0.5,
          lookDown: 0.55,
        );
        feed(async, w, eyesOnly, const Duration(seconds: 90));
        expect(w.status.label, '寫作業中');
        expect(alerts, isEmpty);
      });
    });

    test('抬頭提醒後還沒回來，不再顯示「想一想」', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, mpWrite, const Duration(seconds: 40));
        // 抬頭看遠處（不是看平板：眼睛往上、頭比鏡頭高很多）。
        const lookUp = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: 25,
          leftEyeOpen: 0.9,
          rightEyeOpen: 0.9,
          lookDown: 0.02,
        );
        feed(async, w, lookUp, const Duration(seconds: 25));
        expect(alerts, contains(StudyAlert.lookingAround));
        expect(w.status.label, '回來寫吧');
      });
    });
  });

  test('回來之後 90 秒內不再提醒，不會一直循環', () {
    fakeAsync((async) {
      final w = build(async);
      feed(async, w, facing, const Duration(seconds: 30));
      for (var i = 0; i < 4; i++) {
        feed(async, w, gone, const Duration(seconds: 35));
        feed(async, w, facing, const Duration(seconds: 5));
      }
      final calls = alerts.where((a) => a == StudyAlert.leftSeat).length;
      expect(calls, lessThanOrEqualTo(2));
      expect(alerts.first, StudyAlert.leftSeat);
    });
  });

  group('計分池（看起來在寫、但可能在發呆）', () {
    const paper = FaceSample(
      facePresent: true,
      yaw: 0,
      pitch: -40,
      leftEyeOpen: 0.4,
      rightEyeOpen: 0.4,
      lookDown: 0.4,
      lookSide: 0,
      jawOpen: 0.05,
      box: (x: 0.3, y: 0.4, w: 0.3, h: 0.25),
    );

    StudyWatcher started(FakeAsync async) {
      final w = build(async);
      feed(async, w, paper, const Duration(seconds: 30)); // 學姿勢、確認眼睛
      return w;
    }

    test('正常寫字（頭會小動）10 分鐘：不問', () {
      fakeAsync((async) {
        final w = started(async);
        feed(async, w, paper, const Duration(minutes: 10));
        expect(alerts, isEmpty);
        expect(w.drift.score, 0);
      });
    });

    test('盯著橡皮擦不動超過 1 分鐘：問「想到了嗎」，狀態仍是寫作業中', () {
      fakeAsync((async) {
        final w = started(async);
        feed(async, w, paper, const Duration(seconds: 50), steady: true);
        expect(alerts, isEmpty);
        expect(w.drift.active, contains('still'));
        feed(async, w, paper, const Duration(seconds: 25), steady: true);
        expect(alerts, [StudyAlert.drifting]);
        expect(w.status.label, '寫作業中');
        expect(w.drift.score, lessThan(15)); // 問完重新累積
      });
    });

    test('問過之後不算分心：回來寫也不會說「繼續加油」', () {
      fakeAsync((async) {
        final w = started(async);
        feed(async, w, paper, const Duration(seconds: 75), steady: true);
        expect(alerts, [StudyAlert.drifting]);
        feed(async, w, paper, const Duration(seconds: 30));
        expect(alerts, [StudyAlert.drifting]);
      });
    });

    test('不動 40 秒後又開始寫：分數降回 0，不問', () {
      fakeAsync((async) {
        final w = started(async);
        feed(async, w, paper, const Duration(seconds: 40), steady: true);
        expect(w.drift.score, greaterThan(20));
        feed(async, w, paper, const Duration(seconds: 20));
        expect(w.drift.score, 0);
        feed(async, w, paper, const Duration(seconds: 30), steady: true);
        expect(alerts, isEmpty);
      });
    });

    test('讀書：頭不動但眼睛一行一行掃，不問', () {
      fakeAsync((async) {
        final w = started(async);
        const frame = Duration(milliseconds: 333);
        for (var i = 0; i < 3 * 60 * 3; i++) {
          // 每 1 秒左右掃一次：-0.15 → 0 → 0.15。
          final side = const [-0.15, 0.0, 0.15][i % 3];
          w.addSample(
            FaceSample(
              facePresent: true,
              yaw: 0,
              pitch: -40,
              leftEyeOpen: 0.4,
              rightEyeOpen: 0.4,
              lookDown: 0.4,
              lookSide: side,
              jawOpen: 0.05,
            ),
          );
          async.elapse(frame);
        }
        expect(alerts, isEmpty);
        expect(w.drift.score, 0);
      });
    });

    test('不動又一直張嘴（打哈欠）：累積比較快', () {
      fakeAsync((async) {
        final w = started(async);
        const yawn = FaceSample(
          facePresent: true,
          yaw: 0,
          pitch: -40,
          leftEyeOpen: 0.4,
          rightEyeOpen: 0.4,
          lookDown: 0.4,
          lookSide: 0,
          jawOpen: 0.6,
        );
        feed(async, w, yawn, const Duration(seconds: 45), steady: true);
        expect(alerts, [StudyAlert.drifting]);
      });
    });

    test('問過一次，3 分鐘內不再問；之後還在發呆才再問', () {
      fakeAsync((async) {
        final w = started(async);
        feed(async, w, paper, const Duration(seconds: 75), steady: true);
        expect(alerts, [StudyAlert.drifting]);
        feed(async, w, paper, const Duration(seconds: 150), steady: true);
        expect(alerts, [StudyAlert.drifting]);
        feed(async, w, paper, const Duration(seconds: 40), steady: true);
        expect(alerts, [StudyAlert.drifting, StudyAlert.drifting]);
      });
    });

    test('沒有眼睛數字（ML Kit）：計分池不運作', () {
      fakeAsync((async) {
        final w = build(async);
        feed(async, w, writing, const Duration(minutes: 5), steady: true);
        expect(alerts, isEmpty);
        expect(w.drift.score, 0);
      });
    });
  });
}

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/focus/focus_monitor.dart';

void main() {
  late List<FocusNudge> nudges;

  FocusMonitor build(FakeAsync async) {
    final start = DateTime(2026);
    return FocusMonitor(
      onNudge: nudges.add,
      now: () => start.add(async.elapsed),
    );
  }

  setUp(() => nudges = []);

  test('idle nudge only after 30 seconds without interaction', () {
    fakeAsync((async) {
      build(async).startTask();
      async.elapse(const Duration(seconds: 29));
      expect(nudges, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(nudges, [FocusNudge.idle]);
    });
  });

  test('touching the screen resets the idle timer', () {
    fakeAsync((async) {
      final m = build(async)..startTask();
      async.elapse(const Duration(seconds: 20));
      m.recordInteraction();
      async.elapse(const Duration(seconds: 20));
      expect(nudges, isEmpty);
    });
  });

  test('slow children get a longer wait (3x their average)', () {
    fakeAsync((async) {
      final m = build(async)..startTask();
      async.elapse(const Duration(seconds: 25));
      m.recordAnswer(correct: true); // 平均 25 秒 → 等 75 秒
      expect(m.idleLimit, const Duration(seconds: 75));
      m.startTask();
      async.elapse(const Duration(seconds: 60));
      expect(nudges, isEmpty);
    });
  });

  test('"still thinking" doubles the wait', () {
    fakeAsync((async) {
      final m = build(async)..startTask();
      m.stillThinking();
      async.elapse(const Duration(seconds: 59));
      expect(nudges, isEmpty);
      async.elapse(const Duration(seconds: 2));
      expect(nudges, [FocusNudge.idle]);
    });
  });

  test('three fast wrong answers count as rushing', () {
    fakeAsync((async) {
      final m = build(async);
      for (var i = 0; i < 3; i++) {
        m.startTask();
        async.elapse(const Duration(milliseconds: 500));
        m.recordAnswer(correct: false);
      }
      expect(nudges, [FocusNudge.rushing]);
    });
  });

  test('three slow wrong answers count as struggling', () {
    fakeAsync((async) {
      final m = build(async);
      for (var i = 0; i < 3; i++) {
        m.startTask();
        async.elapse(const Duration(seconds: 5));
        m.recordAnswer(correct: false);
      }
      expect(nudges, [FocusNudge.struggling]);
    });
  });

  test('cooldown prevents nagging', () {
    fakeAsync((async) {
      final m = build(async)..startTask();
      async.elapse(const Duration(seconds: 31));
      expect(nudges, [FocusNudge.idle]);
      m.recordInteraction(); // 30 秒後又沒動，但仍在 2 分鐘冷卻內
      async.elapse(const Duration(seconds: 31));
      expect(nudges, [FocusNudge.idle]);
    });
  });

  test('welcome back only after being away over a minute', () {
    fakeAsync((async) {
      final m = build(async)..startTask();
      m.appPaused();
      async.elapse(const Duration(seconds: 10));
      m.appResumed();
      expect(nudges, isEmpty);

      m.appPaused();
      async.elapse(const Duration(minutes: 2));
      m.appResumed();
      expect(nudges, [FocusNudge.cameBack]);
    });
  });

  test('no nudges while paused', () {
    fakeAsync((async) {
      build(async)
        ..startTask()
        ..pause();
      async.elapse(const Duration(minutes: 5));
      expect(nudges, isEmpty);
    });
  });

  group('camera', () {
    void feed(
      FakeAsync async,
      FocusMonitor m,
      Duration total, {
      bool looking = true,
      bool closed = false,
    }) {
      const frame = Duration(milliseconds: 333);
      for (var t = Duration.zero; t < total; t += frame) {
        m.recordFace(lookingAtScreen: looking, eyesClosed: closed);
        async.elapse(frame);
      }
      m.recordFace(lookingAtScreen: looking, eyesClosed: closed);
    }

    test('looking away 10 seconds without touching nudges', () {
      fakeAsync((async) {
        final m = build(async)..startTask();
        feed(async, m, const Duration(seconds: 9), looking: false);
        expect(nudges, isEmpty);
        feed(async, m, const Duration(seconds: 2), looking: false);
        expect(nudges, [FocusNudge.lookingAway]);
      });
    });

    test('touching the screen while looking away counts as engaged', () {
      fakeAsync((async) {
        final m = build(async)..startTask();
        feed(async, m, const Duration(seconds: 8), looking: false);
        m.recordInteraction();
        feed(async, m, const Duration(seconds: 8), looking: false);
        expect(nudges, isEmpty);
      });
    });

    test('looking back at the screen resets the count', () {
      fakeAsync((async) {
        final m = build(async)..startTask();
        feed(async, m, const Duration(seconds: 8), looking: false);
        feed(async, m, const Duration(seconds: 1));
        feed(async, m, const Duration(seconds: 8), looking: false);
        expect(nudges, isEmpty);
      });
    });

    test('"still thinking" also gives more time to look away', () {
      fakeAsync((async) {
        final m = build(async)
          ..startTask()
          ..stillThinking();
        feed(async, m, const Duration(seconds: 15), looking: false);
        expect(nudges, isEmpty);
      });
    });

    test('eyes closed 5 seconds suggests a rest', () {
      fakeAsync((async) {
        final m = build(async)..startTask();
        feed(async, m, const Duration(seconds: 6), closed: true);
        expect(nudges, [FocusNudge.sleepy]);
      });
    });

    test('camera readings are ignored while paused', () {
      fakeAsync((async) {
        final m = build(async)
          ..startTask()
          ..pause();
        feed(async, m, const Duration(seconds: 30), looking: false);
        expect(nudges, isEmpty);
      });
    });
  });
}

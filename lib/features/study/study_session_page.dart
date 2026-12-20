import 'dart:async';

import 'package:flutter/material.dart';

import '../mascot/mascot.dart';
import '../../app/theme.dart';
import '../../core/widgets/keep_screen_on.dart';
import '../../services/voice/voice_coach.dart';
import '../focus/camera/camera_face_sensor.dart';
import '../focus/camera/face_reading.dart';
import '../debug/test_log.dart';
import '../focus/camera/snapshot.dart';
import '../history/study_record.dart';
import '../parent/parent_settings.dart';
import 'calm_timer.dart';
import 'study_watcher.dart';

/// 讀書中：鏡頭看著孩子，分心太久用語音提醒。
///
/// 畫面像一盞放在桌角的小夜燈（見 reports/不專心兒童介面設計.md）：
/// 暗色、完全靜態、不顯示孩子自己的鏡頭畫面；提醒只用語音。
/// 熱鬧的慶祝留到結束畫面。
class StudySessionPage extends StatefulWidget {
  const StudySessionPage({super.key, required this.duration});

  final Duration duration;

  @override
  State<StudySessionPage> createState() => _StudySessionPageState();
}

class _StudySessionPageState extends State<StudySessionPage> {
  final _coach = VoiceCoach();
  late final _watcher = StudyWatcher(onAlert: _onAlert, onLearned: _onLearned);

  StudyStatus _status = const StudyStatus('準備中', StatusTone.neutral);

  /// 小幫手記住孩子寫字的樣子時，短暫顯示「記住了」，幾秒後淡出。
  bool _showLearned = false;

  /// 提醒後自己回來繼續寫的次數（結束時稱讚用，只在記憶體）。
  int _comebacks = 0;

  /// 給家長看的讀書紀錄：只記每秒的狀態種類和提醒次數，沒有影像。
  final _log = SessionLog();

  /// 家長開啟測試模式時才有：每張畫面的數字、提醒時的小縮圖。
  TestLog? _test;
  SnapshotRequest? _snapshot;

  Timer? _ticker;
  late Duration _left = widget.duration;
  bool _onBreak = false;

  /// 孩子離開座位，計時暫停中。
  bool _away = false;
  bool _finished = false;
  bool _cameraOk = true;

  @override
  void initState() {
    super.initState();
    _coach.init().then((_) => _coach.say('start'));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _startTestLog();
  }

  Future<void> _startTestLog() async {
    if (!await ParentSettings.testMode() || !mounted) return;
    final log = await TestLog.start(
      plannedMinutes: widget.duration.inMinutes,
      device:
          '${Theme.of(context).platform.name} '
          '${MediaQuery.sizeOf(context).width.round()}x'
          '${MediaQuery.sizeOf(context).height.round()}',
    );
    if (!mounted) {
      await log.close();
      return;
    }
    setState(() {
      _test = log;
      _snapshot = SnapshotRequest();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _test?.close();
    _coach.dispose();
    super.dispose();
  }

  void _onSample(FaceSample sample) {
    _watcher.addSample(sample);
    final status = _watcher.status;
    _test?.frame(
      sample,
      status: status.label,
      baseYaw: _watcher.baseYaw,
      basePitch: _watcher.basePitch,
      drift: _watcher.drift.score,
      driftRules: _watcher.drift.active,
    );
    if (status != _status && mounted) setState(() => _status = status);
  }

  void _onLearned() {
    if (!mounted) return;
    setState(() => _showLearned = true);
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _showLearned = false);
    });
  }

  void _tick() {
    if (_finished) return;
    if (_onBreak) {
      _log.second(Moment.resting);
      return;
    }
    // 離開座位：計時停下來。確定離開前等的那段時間也補回去。
    final away = _watcher.awayFor;
    if (away > Duration.zero) {
      if (!_away) {
        final refund = away < widget.duration - _left
            ? away
            : widget.duration - _left;
        setState(() {
          _away = true;
          _left += refund;
        });
        _test?.event('away_pause');
      }
      _log.second(Moment.away);
      return;
    }
    if (_away) {
      setState(() => _away = false);
      _test?.event('away_resume');
    }
    _log.second(_momentNow());
    setState(() => _left -= const Duration(seconds: 1));
    if (_left <= Duration.zero) _finish();
  }

  /// 這一秒的狀態，給讀書紀錄用。
  Moment _momentNow() {
    if (!_cameraOk) return Moment.unknown;
    final s = _watcher.status;
    return switch (s.tone) {
      StatusTone.good => Moment.focused,
      StatusTone.warm => Moment.drifting,
      // 想一想（抬頭思考）和剛開始還在記姿勢，都當成在寫。
      StatusTone.neutral when s.label == '想一想' || s.label == '準備中' =>
        Moment.focused,
      StatusTone.neutral => Moment.unknown,
    };
  }

  void _finish() {
    if (_finished) return;
    StudyHistory.add(
      _log.finish(
        plannedMinutes: widget.duration.inMinutes,
        cameraOk: _cameraOk,
        endedEarly: _left > Duration.zero,
      ),
    );
    _watcher.pause();
    _test?.event(_left > Duration.zero ? 'end_early' : 'end');
    _test?.close();
    setState(() {
      _finished = true;
      _left = Duration.zero;
    });
    _coach.say('finish');
  }

  void _onAlert(StudyAlert alert) {
    debugPrint('[study] 提醒 ${alert.name}（看作業方向 ${_watcher.baseYaw?.round()}°）');
    final id = switch (alert) {
      StudyAlert.leftSeat => 'left_seat',
      StudyAlert.lookingAround => 'looking_around',
      StudyAlert.sleepy => 'sleepy',
      StudyAlert.stillAway => 'still_away',
      StudyAlert.welcomeBack => 'welcome_back',
      StudyAlert.cantSee => 'cant_see',
      StudyAlert.drifting => 'drifting',
    };
    switch (alert) {
      case StudyAlert.welcomeBack:
        _comebacks++;
        _log.comebacks++;
      case StudyAlert.lookingAround:
        _log.lookingAround++;
      case StudyAlert.leftSeat:
        _log.leftSeat++;
      case StudyAlert.sleepy:
        _log.sleepy++;
      // 「想到了嗎」只是輕輕問，不算進家長看的提醒次數。
      case StudyAlert.stillAway || StudyAlert.cantSee || StudyAlert.drifting:
        break;
    }
    // 提醒只用語音：孩子的眼睛在作業上，畫面不閃、不跳字。
    _coach.say(id);
    _recordAlert(id);
  }

  /// 測試模式：記下提醒，並拍一張提醒當下的小縮圖。
  Future<void> _recordAlert(String id) async {
    final log = _test;
    if (log == null) return;
    final jpg = await _snapshot?.take();
    await log.event(id, jpeg: jpg);
  }

  void _toggleBreak() {
    setState(() => _onBreak = !_onBreak);
    _test?.event(_onBreak ? 'break' : 'resume');
    if (_onBreak) _log.breaks++;
    if (_onBreak) {
      _watcher.pause();
    } else {
      _watcher.resume();
    }
    _status = _watcher.status;
  }

  @override
  Widget build(BuildContext context) {
    if (_finished) {
      return StudyFinishView(
        focusedMinutes: _watcher.focusedTime.inMinutes,
        totalMinutes: _watcher.totalTime.inMinutes,
        comebacks: _comebacks,
        cameraOk: _cameraOk,
      );
    }
    final status = !_cameraOk
        ? const StudyStatus('鏡頭沒開', StatusTone.neutral)
        : _away
        ? const StudyStatus('等你回來・計時暫停', StatusTone.warm)
        : _status;
    return KeepScreenOn(
      child: Theme(
        data: buildKidsTheme(
          brightness: Brightness.dark,
        ).copyWith(scaffoldBackgroundColor: const Color(0xFF141A24)),
        child: Builder(
          builder: (context) => Scaffold(
            body: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) {
                  final ring = (box.biggest.shortestSide * 0.5).clamp(
                    180.0,
                    360.0,
                  );
                  return Stack(
                    children: [
                      // 右上角只留一個低調的「鏡頭開著」提示，不顯示孩子自己的臉。
                      Positioned(
                        top: 8,
                        right: 4,
                        child: Opacity(
                          opacity: 0.7,
                          child: CameraFaceSensor(
                            onSample: _onSample,
                            snapshot: _snapshot,
                            extraStats: () {
                              String n(double? v) =>
                                  v == null ? '-' : '${v.round()}°';
                              return '寫字姿勢 左右 ${n(_watcher.baseYaw)} '
                                  '上下 ${n(_watcher.basePitch)}\n'
                                  '判斷：${_status.label}'
                                  '（看${_watcher.eyeMode}）\n'
                                  '${_watcher.driftText}';
                            },
                            onStatus: (ok) {
                              if (mounted) setState(() => _cameraOk = ok);
                            },
                          ),
                        ),
                      ),
                      Center(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CalmTimer(
                                total: widget.duration,
                                left: _left,
                                paused: _onBreak || _away,
                                size: ring,
                              ),
                              // 讀書中不放角色圖：畫面越安靜越不會分心。
                              const SizedBox(height: 28),
                              StatusDot(status: status),
                              const SizedBox(height: 12),
                              _LearnedNote(visible: _showLearned),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 24,
                        right: 24,
                        bottom: 16,
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.tonal(
                                onPressed: _toggleBreak,
                                child: Text(_onBreak ? '繼續' : '休息一下'),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: FilledButton.tonal(
                                onPressed: _finish,
                                child: const Text('結束'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 柔和的顏色點加 2～4 個字。不用紅色。
class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.status});

  final StudyStatus status;

  static Color colorOf(StatusTone tone) => switch (tone) {
    StatusTone.good => const Color(0xFF7FBF8E),
    StatusTone.warm => const Color(0xFFE3C27A),
    StatusTone.neutral => const Color(0xFF8A94A6),
  };

  @override
  Widget build(BuildContext context) {
    final color = colorOf(status.tone);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 14),
        Text(
          status.label,
          style: TextStyle(
            fontSize: 34,
            color: color.withValues(alpha: 0.9),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

/// 小幫手記住寫字的樣子：靜靜出現一行字，幾秒後淡出，不跳動。
class _LearnedNote extends StatelessWidget {
  const _LearnedNote({required this.visible});

  final bool visible;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.of(context).disableAnimations;
    return AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: still ? Duration.zero : const Duration(milliseconds: 800),
      child: Text(
        '⭐ 小幫手記住你寫字的樣子了',
        style: TextStyle(
          fontSize: 20,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

/// 結束畫面：讀書中省下的熱鬧放在這裡。稱讚努力，不給分數或排名。
class StudyFinishView extends StatefulWidget {
  const StudyFinishView({
    super.key,
    required this.focusedMinutes,
    required this.totalMinutes,
    required this.comebacks,
    required this.cameraOk,
  });

  final int focusedMinutes;
  final int totalMinutes;
  final int comebacks;
  final bool cameraOk;

  @override
  State<StudyFinishView> createState() => _StudyFinishViewState();
}

class _StudyFinishViewState extends State<StudyFinishView> {
  bool _shown = false;
  GrowthStage? _grewTo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
    _countFinish();
  }

  Future<void> _countFinish() async {
    final n = await Growth.addOne();
    final now = Growth.stageFor(n);
    if (now != Growth.stageFor(n - 1) && mounted) {
      setState(() => _grewTo = now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final still = MediaQuery.of(context).disableAnimations;
    // 結束畫面不需要保持螢幕開啟。
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 慶祝只有一下：小豆芽冒出來一次就停住。
                AnimatedScale(
                  scale: _shown ? 1 : 0.3,
                  duration: still
                      ? Duration.zero
                      : const Duration(milliseconds: 900),
                  curve: Curves.easeOutBack,
                  child: const Mascot(MascotPose.cheer, height: 150),
                ),
                const SizedBox(height: 12),
                Text('寫完了！', style: text.headlineMedium),
                const SizedBox(height: 4),
                Text('哇底家，一直陪你', style: text.titleMedium),
                const SizedBox(height: 16),
                if (widget.cameraOk) ...[
                  Text(
                    '你專心寫了 ${widget.focusedMinutes} 分鐘',
                    style: text.titleLarge,
                  ),
                  if (widget.comebacks > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Mascot(MascotPose.thumbsUp, height: 56),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            '中間自己回來繼續寫 ${widget.comebacks} 次，很棒！',
                            style: text.titleLarge,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
                if (_grewTo != null) ...[
                  const SizedBox(height: 28),
                  Mascot(Growth.homePose(_grewTo!), height: 110),
                  const SizedBox(height: 8),
                  Text(
                    _grewTo == GrowthStage.flower ? '小豆芽開花了！' : '小豆芽長出新葉子了！',
                    style: text.titleLarge,
                  ),
                ],
                const SizedBox(height: 40),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('回首頁'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

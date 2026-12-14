import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/voice/voice_coach.dart';
import 'time_blocks.dart';
import '../focus/camera/hand_sample.dart';
import '../focus/camera/face_reading.dart';
import '../focus/camera/camera_face_sensor.dart';
import 'study_watcher.dart';
import '../../core/widgets/keep_screen_on.dart';

/// 讀書中：鏡頭看著孩子，分心太久用語音提醒。
class StudySessionPage extends StatefulWidget {
  const StudySessionPage({super.key, required this.duration});

  final Duration duration;

  @override
  State<StudySessionPage> createState() => _StudySessionPageState();
}

class _StudySessionPageState extends State<StudySessionPage> {
  final _coach = VoiceCoach();
  late final _watcher = StudyWatcher(onAlert: _onAlert, onLearned: _onLearned);

  /// 小幫手學會孩子寫作業的姿勢了：跳一顆星星。
  bool _learned = false;
  bool _starBig = false;

  String _status = '';

  // 實驗：手腕偵測，只顯示，不影響提醒。
  final _handMotion = HandMotion();
  String _hand = '';
  DateTime _lastHandLog = DateTime(0);

  void _onHands(HandSample sample) {
    final now = DateTime.now();
    _handMotion.add(sample, now);
    final label = _handMotion.label;
    if (now.difference(_lastHandLog) >= const Duration(seconds: 1)) {
      _lastHandLog = now;
      debugPrint(
        '[hand] $label 移動=${_handMotion.movement.toStringAsFixed(3)} '
        '左=${sample.left} 右=${sample.right}',
      );
    }
    if (label != _hand && mounted) setState(() => _hand = label);
  }

  void _onSample(FaceSample sample) {
    _watcher.addSample(sample);
    final status = _watcher.statusLabel;
    if (status != _status && mounted) setState(() => _status = status);
  }

  void _onLearned() {
    if (!mounted) return;
    setState(() {
      _learned = true;
      _starBig = true;
    });
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _starBig = false);
    });
  }

  Timer? _ticker;
  late Duration _left = widget.duration;
  bool _onBreak = false;
  bool _finished = false;
  bool _cameraOk = true;
  String _owl = '加油！小幫手陪著你';

  @override
  void initState() {
    super.initState();
    _coach.init().then((_) => _coach.say('start'));
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _coach.dispose();
    super.dispose();
  }

  void _tick() {
    if (_onBreak || _finished) return;
    setState(() => _left -= const Duration(seconds: 1));
    if (_left <= Duration.zero) _finish();
  }

  void _finish() {
    _watcher.pause();
    setState(() {
      _finished = true;
      _left = Duration.zero;
    });
    _coach.say('finish');
  }

  void _onAlert(StudyAlert alert) {
    debugPrint('[study] 提醒 ${alert.name}（看作業方向 ${_watcher.baseYaw?.round()}°）');
    final (id, message) = switch (alert) {
      StudyAlert.leftSeat => ('left_seat', '你去哪裡了呢？快回來吧！'),
      StudyAlert.lookingAround => ('looking_around', '我們回來專心寫作業吧！'),
      StudyAlert.sleepy => ('sleepy', '有點累了嗎？伸個懶腰再加油！'),
      StudyAlert.stillAway => ('still_away', '小幫手還在等你喔！'),
      StudyAlert.welcomeBack => ('welcome_back', '太棒了，繼續加油！'),
      StudyAlert.cantSee => ('cant_see', '小幫手看不到你的臉，請把平板擺好喔！'),
    };
    _coach.say(id);
    if (mounted) setState(() => _owl = message);
  }

  void _toggleBreak() {
    setState(() => _onBreak = !_onBreak);
    if (_onBreak) {
      _watcher.pause();
      _owl = '休息一下，準備好再按「繼續」';
    } else {
      _watcher.resume();
      _owl = '加油！小幫手陪著你';
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    if (_finished) {
      final focused = _watcher.focusedTime.inMinutes;
      final total = _watcher.totalTime.inMinutes;
      // 結束畫面不需要保持螢幕開啟。
      return Scaffold(
        appBar: AppBar(title: const Text('讀書小幫手')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🎉', style: TextStyle(fontSize: 80)),
                Text('完成了！', style: text.headlineMedium),
                const SizedBox(height: 12),
                if (_cameraOk)
                  Text('你專心了 $focused 分鐘（共 $total 分鐘）', style: text.titleLarge),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('回首頁'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return KeepScreenOn(
      child: Scaffold(
        appBar: AppBar(title: const Text('讀書小幫手')),
        body: SafeArea(
          // 橫放時高度不夠，可以捲動；夠高時照原本排版（Spacer 撐開）。
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: IntrinsicHeight(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _onBreak ? '休息中' : '讀書中',
                                    style: text.headlineSmall,
                                  ),
                                  const SizedBox(height: 12),
                                  TimeBlocks(
                                    total: widget.duration,
                                    left: _left,
                                    paused: _onBreak,
                                  ),
                                  const SizedBox(height: 12),
                                  _LearnedBadge(
                                    learned: _learned,
                                    big: _starBig,
                                  ),
                                ],
                              ),
                            ),
                            // 鏡頭畫面一直顯示，讓孩子知道小幫手在看。
                            SizedBox(
                              width: 140,
                              child: Column(
                                children: [
                                  CameraFaceSensor(
                                    showPreview: true,
                                    onSample: _onSample,
                                    onHands: _onHands,
                                    onStatus: (ok) {
                                      if (mounted) {
                                        setState(() => _cameraOk = ok);
                                      }
                                    },
                                  ),
                                  const SizedBox(height: 6),
                                  // 小幫手此刻的判斷。
                                  Text(
                                    _status,
                                    textAlign: TextAlign.center,
                                    style: text.titleSmall,
                                  ),
                                  // 實驗：手腕偵測。
                                  Text(
                                    _hand,
                                    textAlign: TextAlign.center,
                                    style: text.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        const Text('🦉', style: TextStyle(fontSize: 96)),
                        Text(
                          _cameraOk ? _owl : '鏡頭沒有開啟，小幫手看不到你',
                          textAlign: TextAlign.center,
                          style: text.headlineMedium,
                        ),
                        const Spacer(),
                        Row(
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
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 學習中顯示「小幫手正在看你寫字」，學好了跳一顆星星。
class _LearnedBadge extends StatelessWidget {
  const _LearnedBadge({required this.learned, required this.big});

  final bool learned;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.titleMedium;
    if (!learned) {
      return Text('👀 小幫手正在看你寫字…', style: style);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedScale(
          scale: big ? 2.6 : 1,
          duration: const Duration(milliseconds: 500),
          curve: Curves.elasticOut,
          child: const Text('⭐', style: TextStyle(fontSize: 28)),
        ),
        const SizedBox(width: 8),
        Text('小幫手記住了！', style: style),
      ],
    );
  }
}

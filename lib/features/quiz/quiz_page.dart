import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';
import '../focus/camera/camera_face_sensor.dart';
import '../focus/camera/face_reading.dart';
import '../focus/focus_monitor.dart';
import '../focus/focus_watcher.dart';
import '../focus/help_sheet.dart';
import '../parent/parent_settings.dart';
import '../../core/widgets/keep_screen_on.dart';

enum _Help { hint, think, rest, carryOn }

class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.ai});

  final AiService ai;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  late final FocusMonitor _monitor = FocusMonitor(onNudge: _onNudge);
  List<QuizQuestion>? _questions;
  int _index = 0;
  int _score = 0;
  bool _cameraOn = false;

  /// 被提示刪掉的錯誤選項。
  final Set<int> _hidden = {};

  @override
  void initState() {
    super.initState();
    ParentSettings.cameraEnabled().then((on) {
      if (mounted) setState(() => _cameraOn = on ?? false);
    });
    widget.ai.generateQuiz('綜合').then((questions) {
      if (!mounted) return;
      setState(() => _questions = questions);
      _monitor.startTask();
    });
  }

  @override
  void dispose() {
    _monitor.dispose();
    super.dispose();
  }

  void _answer(int choice) {
    final questions = _questions!;
    final correct = choice == questions[_index].answerIndex;
    if (correct) _score++;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          correct ? '答對了！好棒 🎉' : '再想想看喔 💪',
          style: const TextStyle(fontSize: 20),
        ),
        duration: const Duration(milliseconds: 900),
      ),
    );
    setState(() {
      _index++;
      _hidden.clear();
    });
    _monitor.recordAnswer(correct: correct);
    if (_index < questions.length) {
      _monitor.startTask();
    } else {
      _monitor.pause();
    }
  }

  /// 提示：刪掉一個錯誤選項（至少留兩個）。
  void _giveHint() {
    final questions = _questions;
    if (questions == null || _index >= questions.length) return;
    final q = questions[_index];
    final remaining = [
      for (var i = 0; i < q.options.length; i++)
        if (i != q.answerIndex && !_hidden.contains(i)) i,
    ];
    if (q.options.length - _hidden.length <= 2 || remaining.isEmpty) return;
    setState(() => _hidden.add(remaining.first));
  }

  Future<void> _onNudge(FocusNudge nudge) async {
    _monitor.pause();
    final options = switch (nudge) {
      FocusNudge.idle || FocusNudge.lookingAway => const [
        HelpOption(Icons.lightbulb, '給我提示', _Help.hint),
        HelpOption(Icons.psychology, '我還在想', _Help.think),
        HelpOption(Icons.local_cafe, '休息一下', _Help.rest),
      ],
      FocusNudge.cameBack => const [
        HelpOption(Icons.play_arrow, '繼續', _Help.carryOn),
        HelpOption(Icons.local_cafe, '休息一下', _Help.rest),
      ],
      FocusNudge.sleepy => const [
        HelpOption(Icons.local_cafe, '休息一下', _Help.rest),
        HelpOption(Icons.play_arrow, '我還可以', _Help.carryOn),
      ],
      FocusNudge.rushing || FocusNudge.struggling => const [
        HelpOption(Icons.lightbulb, '給我提示', _Help.hint),
        HelpOption(Icons.play_arrow, '我自己來', _Help.carryOn),
      ],
    };
    final choice = await showHelpSheet(
      context,
      message: nudgeMessage(nudge),
      options: options,
    );
    if (!mounted) return;
    switch (choice) {
      case _Help.hint:
        _giveHint();
      case _Help.think:
        _monitor.stillThinking();
      case _Help.rest:
        await showRestDialog(context);
      case _Help.carryOn:
      case null:
        break;
    }
    if (!mounted) return;
    final questions = _questions;
    if (questions != null && _index < questions.length) {
      _monitor.resume();
    }
  }

  void _onFace(FaceSample sample) {
    final reading = classifySample(sample);
    _monitor.recordFace(
      lookingAtScreen: reading.lookingAtScreen,
      eyesClosed: reading.eyesClosed,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final questions = _questions;
    return KeepScreenOn(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('趣味小測驗'),
          actions: [if (_cameraOn) CameraFaceSensor(onSample: _onFace)],
        ),
        body: FocusWatcher(
          monitor: _monitor,
          child: Builder(
            builder: (context) {
              if (questions == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (_index >= questions.length) {
                return Center(
                  child: Text(
                    '你答對了 $_score / ${questions.length} 題！',
                    style: text.headlineMedium,
                  ),
                );
              }
              final q = questions[_index];
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('第 ${_index + 1} 題', style: text.titleLarge),
                    const SizedBox(height: 12),
                    Text(q.question, style: text.headlineMedium),
                    const SizedBox(height: 32),
                    for (var i = 0; i < q.options.length; i++)
                      if (!_hidden.contains(i)) ...[
                        FilledButton(
                          onPressed: () => _answer(i),
                          child: Text(q.options[i]),
                        ),
                        const SizedBox(height: 16),
                      ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

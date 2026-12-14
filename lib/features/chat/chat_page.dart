import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';
import '../focus/camera/camera_face_sensor.dart';
import '../focus/camera/face_reading.dart';
import '../focus/focus_monitor.dart';
import '../focus/focus_watcher.dart';
import '../focus/help_sheet.dart';
import '../parent/parent_settings.dart';
import '../../core/widgets/keep_screen_on.dart';

enum _Help { idea, think, carryOn }

const _ideas = ['為什麼天空是藍色的？', '恐龍都吃什麼？', '月亮為什麼會變形狀？', '魚怎麼在水裡呼吸？'];

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, required this.ai});

  final AiService ai;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _controller = TextEditingController();
  final _messages = <(bool fromKid, String text)>[];
  bool _loading = false;
  int _ideaIndex = 0;
  bool _cameraOn = false;
  late final FocusMonitor _monitor = FocusMonitor(
    onNudge: _onNudge,
    minIdle: const Duration(seconds: 45),
  );

  @override
  void initState() {
    super.initState();
    _monitor.startTask();
    ParentSettings.cameraEnabled().then((on) {
      if (mounted) setState(() => _cameraOn = on ?? false);
    });
  }

  Future<void> _onNudge(FocusNudge nudge) async {
    _monitor.pause();
    final askForIdea =
        nudge == FocusNudge.idle || nudge == FocusNudge.lookingAway;
    final options = askForIdea
        ? const [
            HelpOption(Icons.tips_and_updates, '給我一個點子', _Help.idea),
            HelpOption(Icons.psychology, '我還在想', _Help.think),
          ]
        : const [HelpOption(Icons.play_arrow, '繼續', _Help.carryOn)];
    final message = nudge == FocusNudge.idle
        ? '想不到要問什麼嗎？'
        : nudgeMessage(nudge);
    final choice = await showHelpSheet(
      context,
      message: message,
      options: options,
    );
    if (!mounted) return;
    switch (choice) {
      case _Help.idea:
        _controller.text = _ideas[_ideaIndex++ % _ideas.length];
      case _Help.think:
        _monitor.stillThinking();
      case _Help.carryOn:
      case null:
        break;
    }
    _monitor.resume();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _loading) return;
    setState(() {
      _messages.add((true, text));
      _loading = true;
      _controller.clear();
    });
    _monitor.pause();
    final reply = await widget.ai.ask(text);
    if (!mounted) return;
    setState(() {
      _messages.add((false, reply));
      _loading = false;
    });
    _monitor
      ..resume()
      ..startTask();
  }

  @override
  void dispose() {
    _controller.dispose();
    _monitor.dispose();
    super.dispose();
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
    final scheme = Theme.of(context).colorScheme;
    return KeepScreenOn(
      child: Scaffold(
        appBar: AppBar(
          title: const Text('問問AI老師'),
          actions: [if (_cameraOn) CameraFaceSensor(onSample: _onFace)],
        ),
        body: FocusWatcher(
          monitor: _monitor,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    for (final (fromKid, text) in _messages)
                      Align(
                        alignment: fromKid
                            ? Alignment.centerRight
                            : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: fromKid
                                ? scheme.primaryContainer
                                : scheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            text,
                            style: Theme.of(context).textTheme.bodyLarge,
                          ),
                        ),
                      ),
                    if (_loading)
                      const Center(child: CircularProgressIndicator()),
                  ],
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          style: const TextStyle(fontSize: 20),
                          decoration: const InputDecoration(hintText: '想問什麼呢？'),
                          // 系統鍵盤打字不會經過觸控偵測，要另外通知。
                          onChanged: (_) => _monitor.recordInteraction(),
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      IconButton.filled(
                        iconSize: 32,
                        icon: const Icon(Icons.send),
                        onPressed: _send,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'english_speaker.dart';
import 'topic_pack.dart';

/// 顯示一個主題包：一進來就念整段對話（念到的那句會亮），
/// 點單字卡或對話泡泡可以再聽一次。
class TopicPackPage extends StatefulWidget {
  const TopicPackPage({super.key, required this.pack, this.autoPlay = true});

  final TopicPack pack;
  final bool autoPlay;

  @override
  State<TopicPackPage> createState() => _TopicPackPageState();
}

class _TopicPackPageState extends State<TopicPackPage> {
  final _speaker = EnglishSpeaker();
  int _playing = -1;

  TopicPack get pack => widget.pack;

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _playDialogue());
    }
  }

  @override
  void dispose() {
    _speaker.stop();
    super.dispose();
  }

  Future<void> _playDialogue() => _speaker.sayAll(
    [for (final l in pack.dialogue) (text: l.en, kid: l.isKid)],
    onLine: (i) {
      if (mounted) setState(() => _playing = i);
    },
  );

  Future<void> _sayOne(String text, {bool kid = false}) async {
    await _speaker.stop();
    if (mounted) setState(() => _playing = -1);
    await _speaker.say(text, kid: kid);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('${pack.emoji} ${pack.topicZh}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (pack.heard != null) ...[
            Text('🦉 小幫手聽到你說：「${pack.heard}」', style: text.titleMedium),
            const SizedBox(height: 12),
          ],
          Text(pack.topicEn, style: text.headlineMedium),
          const SizedBox(height: 20),
          Row(
            children: [
              Text('對話', style: text.titleLarge),
              const Spacer(),
              FilledButton.icon(
                onPressed: _playing >= 0
                    ? () async {
                        await _speaker.stop();
                        if (mounted) setState(() => _playing = -1);
                      }
                    : _playDialogue,
                icon: Icon(_playing >= 0 ? Icons.stop : Icons.volume_up),
                label: Text(_playing >= 0 ? '停止' : '聽整段對話'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final (i, line) in pack.dialogue.indexed)
            _Bubble(
              line: line,
              role: pack.roles[line.role]!,
              playing: i == _playing,
              onTap: () => _sayOne(line.en, kid: line.isKid),
            ),
          const SizedBox(height: 28),
          Text('單字（點一下聽發音）', style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final w in pack.words)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _sayOne('${w.en}. ${w.example}'),
                    child: SizedBox(
                      width: 200,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(w.en, style: text.headlineSmall),
                                ),
                                Icon(Icons.volume_up, color: scheme.primary),
                              ],
                            ),
                            Text(w.zh, style: text.titleMedium),
                            const SizedBox(height: 8),
                            Text(w.example, style: text.bodyMedium),
                            Text(
                              w.exampleZh,
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.line,
    required this.role,
    required this.playing,
    required this.onTap,
  });

  final DialogueLine line;
  final TopicRole role;
  final bool playing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final kid = line.isKid;
    return Align(
      alignment: kid ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(14),
          constraints: const BoxConstraints(maxWidth: 480),
          decoration: BoxDecoration(
            color: kid ? scheme.primaryContainer : scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: playing ? Colors.orange : Colors.transparent,
              width: 3,
            ),
          ),
          child: Column(
            crossAxisAlignment: kid
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                '${playing ? '🔊 ' : ''}${kid ? '你（${role.zh}）' : role.zh}',
                style: text.labelMedium?.copyWith(color: scheme.primary),
              ),
              Text(line.en, style: text.titleLarge),
              Text(line.zh, style: text.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

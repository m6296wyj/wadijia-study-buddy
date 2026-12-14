import 'package:flutter/material.dart';

import 'voice_recorder.dart';
import 'topic_pack.dart';
import 'topic_pack_client.dart';
import 'topic_pack_page.dart';

/// 英文小對話：孩子說（或點）想學的地方、活動，小幫手即時準備教材。
class EnglishTopicPage extends StatefulWidget {
  const EnglishTopicPage({super.key, TopicPackClient? client})
    : _client = client;

  final TopicPackClient? _client;

  @override
  State<EnglishTopicPage> createState() => _EnglishTopicPageState();
}

class _EnglishTopicPageState extends State<EnglishTopicPage> {
  late final _client = widget._client ?? TopicPackClient();
  final _text = TextEditingController();
  bool _loading = false;
  String? _error;
  final _voice = VoiceRecorder();
  bool _listening = false;

  Future<void> _talk() async {
    if (_loading) return;
    if (_listening) return _finishTalk();
    setState(() => _error = null);
    final ok = await _voice.start(onAutoStop: _finishTalk);
    if (!mounted) return;
    if (!ok) {
      setState(() => _error = '不能用麥克風，請家長在設定裡打開麥克風權限');
      return;
    }
    setState(() => _listening = true);
  }

  Future<void> _finishTalk() async {
    final wav = await _voice.stop();
    if (!mounted) return;
    setState(() => _listening = false);
    if (wav == null) {
      setState(() => _error = '說太短了，按一下再說一次');
      return;
    }
    await _run(() => _client.fetchVoice(wav));
  }

  @override
  void dispose() {
    _voice.dispose();
    _text.dispose();
    super.dispose();
  }

  static const _ideas = [
    ('📚', '圖書館'),
    ('🦁', '動物園'),
    ('🛒', '超市'),
    ('🎂', '生日派對'),
    ('🩺', '看醫生'),
    ('🚇', '坐捷運'),
  ];

  Future<void> _go(String topic) async {
    final t = topic.trim();
    if (t.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    await _run(() => _client.fetch(t));
  }

  Future<void> _run(Future<TopicPack> Function() load) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pack = await load();
      if (!mounted) return;
      setState(() => _loading = false);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => TopicPackPage(pack: pack)),
      );
    } on TopicPackError catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('英文小對話')),
      body: SafeArea(
        child: _loading
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('🦉', style: TextStyle(fontSize: 80)),
                    const SizedBox(height: 16),
                    Text('小幫手正在準備…', style: text.headlineSmall),
                    const SizedBox(height: 24),
                    const CircularProgressIndicator(),
                  ],
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text('你想學什麼地方或活動的英文？', style: text.headlineSmall),
                  const SizedBox(height: 16),
                  Center(
                    child: FilledButton.tonalIcon(
                      onPressed: _talk,
                      icon: Icon(
                        _listening ? Icons.stop_circle : Icons.mic,
                        size: 40,
                      ),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 14,
                        ),
                        child: Text(
                          _listening ? '我在聽…（說完按這裡）' : '🎤 按一下，說說看',
                          style: text.titleLarge,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      _listening ? '例如：「我想學去圖書館借書」' : '或是用打字的：',
                      style: text.bodyLarge,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _text,
                          maxLength: 30,
                          style: text.titleLarge,
                          decoration: const InputDecoration(
                            hintText: '例如：去圖書館借書',
                            border: OutlineInputBorder(),
                            counterText: '',
                          ),
                          textInputAction: TextInputAction.go,
                          onSubmitted: _go,
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: () => _go(_text.text),
                        child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('開始'),
                        ),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: text.titleMedium?.copyWith(
                        color: Colors.orange.shade800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  Text('或是選一個：', style: text.titleMedium),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final (emoji, name) in _ideas)
                        ActionChip(
                          avatar: Text(emoji),
                          label: Text(name, style: text.titleMedium),
                          onPressed: () => _go(name),
                        ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

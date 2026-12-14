import 'package:flutter/material.dart';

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

  static const _ideas = [
    ('📚', '圖書館'),
    ('🦁', '動物園'),
    ('🛒', '超市'),
    ('🎂', '生日派對'),
    ('🩺', '看醫生'),
    ('🚇', '坐捷運'),
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _go(String topic) async {
    final t = topic.trim();
    if (t.isEmpty || _loading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final pack = await _client.fetch(t);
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

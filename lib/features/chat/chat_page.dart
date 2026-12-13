import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';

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

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _loading) return;
    setState(() {
      _messages.add((true, text));
      _loading = true;
      _controller.clear();
    });
    final reply = await widget.ai.ask(text);
    if (!mounted) return;
    setState(() {
      _messages.add((false, reply));
      _loading = false;
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('問問AI老師')),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final (fromKid, text) in _messages)
                  Align(
                    alignment: fromKid ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: fromKid ? scheme.primaryContainer : scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
                    ),
                  ),
                if (_loading) const Center(child: CircularProgressIndicator()),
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
    );
  }
}

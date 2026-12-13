import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';
import '../chat/chat_page.dart';
import '../quiz/quiz_page.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final ai = AiService.create();
    return Scaffold(
      appBar: AppBar(title: const Text('小小AI學堂')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('今天想學什麼？', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 32),
            FilledButton.icon(
              icon: const Icon(Icons.chat_bubble, size: 32),
              label: const Text('問問AI老師'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ChatPage(ai: ai)),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.extension, size: 32),
              label: const Text('趣味小測驗'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => QuizPage(ai: ai)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

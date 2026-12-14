import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';
import '../chat/chat_page.dart';
import '../english/english_topic_page.dart';
import '../parent/camera_consent.dart';
import '../parent/parent_settings.dart';
import '../quiz/quiz_page.dart';
import '../study/study_setup_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _ai = AiService.create();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (await ParentSettings.cameraEnabled() == null && mounted) {
        await showCameraConsent(context);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('小小AI學堂'),
        actions: [
          IconButton(
            tooltip: '家長設定',
            icon: const Icon(Icons.settings),
            onPressed: () => showParentSettings(context),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('今天想學什麼？', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 32),
            FilledButton.icon(
              icon: const Icon(Icons.menu_book, size: 32),
              label: const Text('讀書小幫手'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const StudySetupPage()),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.translate, size: 32),
              label: const Text('英文小對話'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const EnglishTopicPage()),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.chat_bubble, size: 32),
              label: const Text('問問AI老師'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ChatPage(ai: _ai)),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              icon: const Icon(Icons.extension, size: 32),
              label: const Text('趣味小測驗'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => QuizPage(ai: _ai)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

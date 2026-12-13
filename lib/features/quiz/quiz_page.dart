import 'package:flutter/material.dart';

import '../../services/ai/ai_service.dart';

class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.ai});

  final AiService ai;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  late final Future<List<QuizQuestion>> _quiz = widget.ai.generateQuiz('綜合');
  int _index = 0;
  int _score = 0;

  void _answer(List<QuizQuestion> questions, int choice) {
    final correct = choice == questions[_index].answerIndex;
    if (correct) _score++;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(correct ? '答對了！好棒 🎉' : '再想想看喔 💪', style: const TextStyle(fontSize: 20)),
        duration: const Duration(milliseconds: 900),
      ),
    );
    setState(() => _index++);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('趣味小測驗')),
      body: FutureBuilder<List<QuizQuestion>>(
        future: _quiz,
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final questions = snapshot.data!;
          if (_index >= questions.length) {
            return Center(
              child: Text('你答對了 $_score / ${questions.length} 題！', style: text.headlineMedium),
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
                for (var i = 0; i < q.options.length; i++) ...[
                  FilledButton(onPressed: () => _answer(questions, i), child: Text(q.options[i])),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

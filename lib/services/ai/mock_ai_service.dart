import 'ai_service.dart';

/// 開發用的假 AI，不連網路。
class MockAiService implements AiService {
  @override
  Future<String> ask(String question) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    return '好問題！「$question」我們一起來想想看吧～（這是測試用的回答）';
  }

  @override
  Future<List<QuizQuestion>> generateQuiz(String topic, {int count = 3}) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    const samples = [
      QuizQuestion(
        question: '1 + 2 等於多少？',
        options: ['2', '3', '4'],
        answerIndex: 1,
      ),
      QuizQuestion(
        question: '哪一種動物會飛？',
        options: ['小狗', '小貓', '小鳥'],
        answerIndex: 2,
      ),
      QuizQuestion(
        question: '天空通常是什麼顏色？',
        options: ['藍色', '綠色', '紅色'],
        answerIndex: 0,
      ),
    ];
    return samples.take(count).toList();
  }
}

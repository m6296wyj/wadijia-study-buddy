import '../../core/config/app_config.dart';
import 'mock_ai_service.dart';

/// 一題選擇題。
class QuizQuestion {
  const QuizQuestion({
    required this.question,
    required this.options,
    required this.answerIndex,
  });

  final String question;
  final List<String> options;
  final int answerIndex;
}

/// AI 功能的介面。之後接真正後端時，新增一個實作即可，畫面不用改。
abstract class AiService {
  /// 小朋友問問題，回傳適合兒童的回答。
  Future<String> ask(String question);

  /// 依主題產生測驗題。
  Future<List<QuizQuestion>> generateQuiz(String topic, {int count = 3});

  static AiService create() {
    if (AppConfig.useMockAi) return MockAiService();
    // TODO: 後端完成後改成 RemoteAiService(AppConfig.apiBaseUrl)
    return MockAiService();
  }
}

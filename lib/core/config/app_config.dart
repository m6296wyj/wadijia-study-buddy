/// 設定值用 --dart-define 傳入，不要把 AI 的 API key 放進 app。
/// app 只連自己的後端，由後端去呼叫 AI 服務並做內容過濾。
///
///   flutter run --dart-define=API_BASE_URL=https://your-backend.example.com
class AppConfig {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// 沒設定後端網址時，使用假資料（MockAiService）開發。
  static bool get useMockAi => apiBaseUrl.isEmpty;
}

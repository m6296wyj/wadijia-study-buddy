/// 設定值用 --dart-define 傳入，不要把 AI 的 API key 放進 app。
/// app 只連自己的後端，由後端去呼叫 AI 服務並做內容過濾。
///
///   flutter run --dart-define=API_BASE_URL=https://your-backend.example.com
///   flutter run --dart-define=KIDS_API_URL=http://127.0.0.1:8787 \
///               --dart-define=KIDS_APP_TOKEN=...
class AppConfig {
  static const apiBaseUrl = String.fromEnvironment('API_BASE_URL');

  /// 沒設定後端網址時，使用假資料（MockAiService）開發。
  static bool get useMockAi => apiBaseUrl.isEmpty;

  /// 英文小對話的後端（server/kids_api.py）。
  static const kidsApiUrl = String.fromEnvironment(
    'KIDS_API_URL',
    defaultValue: 'https://kids.zeroegg.tw',
  );

  /// 只能用來產生兒童主題包的 app 憑證（不是 AI 服務的金鑰）。
  /// 不放進原始碼；建置時用 --dart-define=KIDS_APP_TOKEN=... 傳入。
  static const kidsAppToken = String.fromEnvironment('KIDS_APP_TOKEN');

  static bool get englishOnline => kidsApiUrl.isNotEmpty;
}

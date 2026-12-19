import 'package:shared_preferences/shared_preferences.dart';

/// 家長的設定。只存家長的選擇（讀書紀錄另外存在 history/study_record.dart）。
class ParentSettings {
  static const _cameraKey = 'parent.cameraEnabled';

  /// null 表示家長還沒決定。
  static Future<bool?> cameraEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_cameraKey);
  }

  static Future<void> setCameraEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_cameraKey, value);
  }

  static const _testKey = 'parent.testMode';

  /// 測試模式：記錄每張畫面的數字，提醒時存小縮圖（只在裝置上）。
  static Future<bool> testMode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_testKey) ?? false;
  }

  static Future<void> setTestMode(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_testKey, value);
  }
}

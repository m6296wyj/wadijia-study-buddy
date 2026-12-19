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
}

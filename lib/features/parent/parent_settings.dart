import 'package:shared_preferences/shared_preferences.dart';

/// 家長的設定。只存家長的選擇與家長填的暱稱（只在這台平板上），不存其他孩子的資料。
class ParentSettings {
  static const _cameraKey = 'parent.cameraEnabled';
  static const _nameKey = 'parent.nickname';

  /// null 表示家長還沒決定。
  static Future<bool?> cameraEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_cameraKey);
  }

  static Future<void> setCameraEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_cameraKey, value);
  }

  /// 家長填的孩子暱稱（用在語音提醒）；沒填是 null。
  static Future<String?> nickname() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_nameKey);
  }

  static Future<void> setNickname(String? value) async {
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(_nameKey);
    } else {
      await prefs.setString(_nameKey, value);
    }
  }
}

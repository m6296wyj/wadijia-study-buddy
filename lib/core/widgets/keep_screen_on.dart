import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// 包住的頁面顯示期間，螢幕不會自動鎖定。
///
/// 用計數管理：從一個保持開啟的頁面換到另一個時（例如擺放設定 → 讀書中），
/// 舊頁面關掉不會把新頁面的設定也關掉。App 切出去再回來時會重新開啟。
class KeepScreenOn extends StatefulWidget {
  const KeepScreenOn({super.key, required this.child});

  final Widget child;

  static int _active = 0;

  /// 測試用：目前有幾個頁面要求保持開啟。
  static int get activeCount => _active;

  static Future<void> _apply() async {
    try {
      await WakelockPlus.toggle(enable: _active > 0);
    } catch (_) {
      // 測試環境或不支援的平台，忽略。
    }
  }

  @override
  State<KeepScreenOn> createState() => _KeepScreenOnState();
}

class _KeepScreenOnState extends State<KeepScreenOn>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    KeepScreenOn._active++;
    KeepScreenOn._apply();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) KeepScreenOn._apply();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    KeepScreenOn._active--;
    KeepScreenOn._apply();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

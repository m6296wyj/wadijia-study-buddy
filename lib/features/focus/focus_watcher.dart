import 'package:flutter/widgets.dart';

import 'focus_monitor.dart';

/// 把觸控與 app 前景／背景的變化轉給 [FocusMonitor]。
/// 不讀取觸控位置或內容，只知道「有碰螢幕」。
class FocusWatcher extends StatefulWidget {
  const FocusWatcher({super.key, required this.monitor, required this.child});

  final FocusMonitor monitor;
  final Widget child;

  @override
  State<FocusWatcher> createState() => _FocusWatcherState();
}

class _FocusWatcherState extends State<FocusWatcher>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        widget.monitor.appPaused();
      case AppLifecycleState.resumed:
        widget.monitor.appResumed();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => widget.monitor.recordInteraction(),
      child: widget.child,
    );
  }
}

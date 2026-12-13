import 'package:flutter/material.dart';

import 'focus_monitor.dart';

/// 提醒用語：由角色關心，不說「你分心了」。
String nudgeMessage(FocusNudge nudge) => switch (nudge) {
  FocusNudge.idle => '需要幫忙嗎？',
  FocusNudge.cameBack => '歡迎回來！要從剛剛那裡繼續嗎？',
  FocusNudge.rushing => '慢慢來～要不要看個小提示？',
  FocusNudge.struggling => '這題有點難，要給你一個小提示嗎？',
  FocusNudge.lookingAway => '我們回來看題目吧！需要幫忙嗎？',
  FocusNudge.sleepy => '有點累了嗎？要不要休息一下？',
};

class HelpOption<T> {
  const HelpOption(this.icon, this.label, this.value);

  final IconData icon;
  final String label;
  final T value;
}

/// 顯示「需要幫忙嗎？」的大按鈕選單，回傳孩子選的項目。
Future<T?> showHelpSheet<T>(
  BuildContext context, {
  required String message,
  required List<HelpOption<T>> options,
}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '🦉',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 56),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 20),
            for (final option in options) ...[
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 60)),
                icon: Icon(option.icon, size: 28),
                label: Text(option.label, style: const TextStyle(fontSize: 20)),
                onPressed: () => Navigator.pop(context, option.value),
              ),
              const SizedBox(height: 12),
            ],
          ],
        ),
      ),
    ),
  );
}

/// 休息一下：孩子按「我回來了」才繼續。
Future<void> showRestDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('休息一下 ☕', textAlign: TextAlign.center),
      content: const Text(
        '喝口水、動一動，準備好再回來喔！',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 20),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('我回來了'),
        ),
      ],
    ),
  );
}

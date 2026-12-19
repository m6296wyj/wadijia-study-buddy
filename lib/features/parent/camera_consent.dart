import 'package:flutter/material.dart';

import '../debug/test_mode_page.dart';
import '../history/history_page.dart';
import 'parent_gate.dart';
import 'parent_settings.dart';

const cameraExplanation =
    '開啟後，寫作業時會用前鏡頭在平板上判斷孩子有沒有專心。'
    '孩子分心太久或看起來累了，小幫手會溫和地問「需要幫忙嗎？」\n\n'
    '・不拍照、不錄影、不上傳\n'
    '・只在平板上記下每次讀書的時間和專心摘要，給家長參考，可隨時刪除\n'
    '・不做身分辨識\n'
    '・使用時畫面右上角會顯示鏡頭提示\n'
    '・隨時可在「家長設定」關閉';

/// 第一次使用時請家長決定是否開啟鏡頭小幫手。開啟需要通過家長驗證。
Future<void> showCameraConsent(BuildContext context) async {
  final enable = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: const Text('家長請看：鏡頭小幫手'),
      content: const SingleChildScrollView(child: Text(cameraExplanation)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('先不要'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('開啟'),
        ),
      ],
    ),
  );
  if (!context.mounted) return;
  if (enable == true && await showParentGate(context)) {
    await ParentSettings.setCameraEnabled(true);
  } else if (enable == false) {
    await ParentSettings.setCameraEnabled(false);
  }
  // 驗證失敗就不記錄，下次再問。
}

/// 家長設定頁（需先通過家長驗證）。
Future<void> showParentSettings(BuildContext context) async {
  if (!await showParentGate(context) || !context.mounted) return;
  var on = await ParentSettings.cameraEnabled() ?? false;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('家長設定'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SwitchListTile(
                title: const Text('鏡頭小幫手'),
                value: on,
                onChanged: (value) async {
                  await ParentSettings.setCameraEnabled(value);
                  setState(() => on = value);
                },
              ),
              const Text(cameraExplanation, style: TextStyle(fontSize: 14)),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                icon: const Icon(Icons.history),
                label: const Text('讀書紀錄'),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const HistoryPage()),
                  );
                },
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                icon: const Icon(Icons.bug_report_outlined),
                label: const Text('測試模式（調整誤判用）'),
                onPressed: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const TestModePage()),
                  );
                },
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('完成'),
          ),
        ],
      ),
    ),
  );
}

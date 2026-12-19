import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../parent/parent_settings.dart';
import 'test_log.dart';

const testModeExplanation =
    '測試模式是用來找出「明明在寫卻被提醒」的原因。開啟後：\n\n'
    '・讀書時每張畫面記下一行數字：頭的角度、眼睛開合、臉在畫面的位置、'
    '小幫手判斷成什麼\n'
    '・每次播出提醒時，存一張很小的縮圖（約 160 像素），看得出姿勢\n'
    '・全部只存在這台裝置，不會自動上傳\n'
    '・由家長按「匯出」自己傳出去，用完可以全部刪除\n\n'
    '縮圖會拍到孩子，請只在家長同意、需要調整時開啟，測完就關掉。';

/// 家長設定裡的測試模式（需先通過家長驗證才進得來）。
class TestModePage extends StatefulWidget {
  const TestModePage({super.key});

  @override
  State<TestModePage> createState() => _TestModePageState();
}

class _TestModePageState extends State<TestModePage> {
  bool? _on;
  int _count = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final on = await ParentSettings.testMode();
    final n = await TestLog.count();
    if (mounted) {
      setState(() {
        _on = on;
        _count = n;
      });
    }
  }

  Future<void> _toggle(bool value) async {
    if (value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('開啟測試模式？'),
          content: const SingleChildScrollView(
            child: Text(testModeExplanation),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('我同意，開啟'),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    await ParentSettings.setTestMode(value);
    _load();
  }

  Future<void> _export(BuildContext buttonContext) async {
    // iPad 的分享視窗要知道從哪裡彈出：先記下按鈕位置。
    final box = buttonContext.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    setState(() => _busy = true);
    try {
      final zip = await TestLog.exportZip();
      if (zip == null || !mounted) return;
      await SharePlus.instance.share(
        ShareParams(files: [XFile(zip.path)], sharePositionOrigin: origin),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除全部測試紀錄？'),
        content: const Text('數字和縮圖都會刪除，找不回來。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await TestLog.clear();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final on = _on;
    return Scaffold(
      appBar: AppBar(title: const Text('測試模式')),
      body: on == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                SwitchListTile(
                  title: const Text('測試模式'),
                  subtitle: Text(on ? '開啟中：讀書時會記錄數字和提醒縮圖' : '關閉'),
                  value: on,
                  onChanged: _toggle,
                ),
                const SizedBox(height: 12),
                const Text(testModeExplanation),
                const SizedBox(height: 24),
                Text(
                  '目前存了 $_count 次讀書的測試紀錄',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                Builder(
                  builder: (buttonContext) => FilledButton.icon(
                    icon: const Icon(Icons.ios_share),
                    label: Text(_busy ? '打包中…' : '匯出測試紀錄'),
                    onPressed: _count == 0 || _busy
                        ? null
                        : () => _export(buttonContext),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '會打包成一個 zip 檔，可以用 AirDrop 傳到電腦。',
                  style: TextStyle(fontSize: 14),
                ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('刪除全部測試紀錄'),
                  onPressed: _count == 0 ? null : _clear,
                ),
              ],
            ),
    );
  }
}

import 'dart:math';

import 'package:flutter/material.dart';

/// 家長驗證：回答一題小朋友不容易算的加法。通過回傳 true。
Future<bool> showParentGate(BuildContext context, {Random? random}) async {
  final r = random ?? Random();
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) =>
        _ParentGateDialog(a: 12 + r.nextInt(8), b: 6 + r.nextInt(4)),
  );
  return ok ?? false;
}

class _ParentGateDialog extends StatefulWidget {
  const _ParentGateDialog({required this.a, required this.b});

  final int a;
  final int b;

  @override
  State<_ParentGateDialog> createState() => _ParentGateDialogState();
}

class _ParentGateDialogState extends State<_ParentGateDialog> {
  // 由視窗自己管理，關閉動畫結束後才釋放。
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('請家長回答'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${widget.a} + ${widget.b} = ?',
            style: const TextStyle(fontSize: 28),
          ),
          TextField(
            key: const Key('parentGateAnswer'),
            controller: _controller,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 24),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _controller.text.trim() == '${widget.a + widget.b}',
          ),
          child: const Text('確定'),
        ),
      ],
    );
  }
}

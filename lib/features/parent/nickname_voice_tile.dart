import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../services/voice/name_voice.dart';
import 'parent_settings.dart';

/// 家長設定裡的「小朋友的暱稱」：輸入後即時錄製有名字的提醒語音。
class NicknameVoiceTile extends StatefulWidget {
  const NicknameVoiceTile({super.key});

  @override
  State<NicknameVoiceTile> createState() => _NicknameVoiceTileState();
}

class _NicknameVoiceTileState extends State<NicknameVoiceTile> {
  final _field = TextEditingController();
  final _player = AudioPlayer();
  String? _saved;
  bool _ready = false;
  int? _done;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final name = await ParentSettings.nickname();
    final files = await NameVoice.files();
    if (!mounted) return;
    setState(() {
      _saved = name;
      _ready = name != null && files.length == namedLines.length;
      if (name != null) _field.text = name;
    });
  }

  @override
  void dispose() {
    _field.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final name = cleanNickname(_field.text);
    if (name == null) {
      setState(() => _error = '請輸入 1～6 個中文字或英文字母');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _done = 0;
    });
    try {
      await NameVoice.generate(
        name,
        onProgress: (d, _) {
          if (mounted) setState(() => _done = d);
        },
      );
      await ParentSettings.setNickname(name);
      if (!mounted) return;
      setState(() {
        _saved = name;
        _ready = true;
        _done = null;
      });
      await _preview();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _done = null;
        _error = e is NameVoiceException ? e.message : '錄製失敗，請稍後再試';
      });
    }
  }

  Future<void> _preview() async {
    final files = await NameVoice.files();
    final path = files['looking_around'];
    if (path != null) await _player.play(DeviceFileSource(path));
  }

  Future<void> _clear() async {
    await NameVoice.clear();
    await ParentSettings.setNickname(null);
    if (!mounted) return;
    setState(() {
      _saved = null;
      _ready = false;
      _field.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    final busy = _done != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('小朋友的暱稱', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        const Text(
          '填了之後，提醒會叫孩子的名字，例如「小明要專心一點喔！」。'
          '要在家裡的 Wi-Fi 才能錄製，錄好後存在這台平板，出門也能用。'
          '名字念不對可以改用同音字。',
          style: TextStyle(fontSize: 13),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('nicknameField'),
                controller: _field,
                enabled: !busy,
                maxLength: 6,
                decoration: const InputDecoration(
                  hintText: '例如：小明',
                  counterText: '',
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: busy ? null : _generate,
              child: Text(_saved == null ? '產生語音' : '重新產生'),
            ),
          ],
        ),
        if (busy) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: _done! / namedLines.length),
          const SizedBox(height: 4),
          Text('正在錄製 $_done／${namedLines.length} 句，大約一分鐘…'),
        ],
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
        if (_ready && !busy) ...[
          const SizedBox(height: 8),
          Text('✅ 已準備好「$_saved」的提醒語音'),
          Row(
            children: [
              TextButton.icon(
                icon: const Icon(Icons.volume_up),
                label: const Text('聽聽看'),
                onPressed: _preview,
              ),
              TextButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: const Text('清除'),
                onPressed: _clear,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

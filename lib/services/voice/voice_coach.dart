import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import 'name_voice.dart';

/// 解析 assets/voice/lines.tsv（第一行是標題：id、text）。
Map<String, String> parseVoiceLines(String tsv) {
  final lines = <String, String>{};
  for (final row in tsv.split('\n').skip(1)) {
    final cols = row.split('\t');
    if (cols.length >= 2 && cols[0].trim().isNotEmpty) {
      lines[cols[0].trim()] = cols[1].trim();
    }
  }
  return lines;
}

/// 播放語音提醒，全部離線：播放 `assets/voice/{id}.mp3`（用 tool/generate_voice_gpu.sh 預先產生）。
/// 家長設定了暱稱時，改播放有名字的版本（見 [NameVoice]）。
///
/// 不使用手機內建朗讀：它在 iOS 會改動音訊設定，可能干擾鏡頭。
/// 音訊設成與其他聲音混合，不搶走其他 app 或鏡頭的音訊設定。
class VoiceCoach {
  final _player = AudioPlayer();
  Map<String, String> _lines = {};
  final Set<String> _recorded = {};
  Map<String, String> _named = {};

  Future<void> init() async {
    _lines = parseVoiceLines(
      await rootBundle.loadString('assets/voice/lines.tsv'),
    );
    for (final id in _lines.keys) {
      try {
        await rootBundle.load('assets/voice/$id.mp3');
        _recorded.add(id);
      } catch (_) {
        // 還沒錄：不播放。
      }
    }
    try {
      _named = await NameVoice.files();
    } catch (_) {}
    try {
      await _player.setAudioContext(
        AudioContextConfig(
          focus: AudioContextConfigFocus.mixWithOthers,
        ).build(),
      );
    } catch (_) {}
  }

  /// 已錄好的句子（測試用）。
  Set<String> get recorded => _recorded;

  Future<void> say(String id) async {
    final named = _named[id];
    if (named != null) {
      await _player.stop();
      await _player.play(DeviceFileSource(named));
      return;
    }
    if (!_recorded.contains(id) || !_lines.containsKey(id)) return;
    await _player.stop();
    await _player.play(AssetSource('voice/$id.mp3'));
  }

  Future<void> dispose() async {
    await _player.dispose();
  }
}

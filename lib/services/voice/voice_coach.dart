import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';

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

/// 播放語音提醒，全部離線。
///
/// 優先播放 `assets/voice/{id}.mp3`（用 tool/generate_voice.sh 以配音 API 預先產生）；
/// 還沒產生的句子改用手機內建語音朗讀 lines.tsv 裡的文字。
class VoiceCoach {
  final _player = AudioPlayer();
  final _tts = FlutterTts();
  Map<String, String> _lines = {};
  final Set<String> _recorded = {};

  Future<void> init() async {
    _lines = parseVoiceLines(
      await rootBundle.loadString('assets/voice/lines.tsv'),
    );
    for (final id in _lines.keys) {
      try {
        await rootBundle.load('assets/voice/$id.mp3');
        _recorded.add(id);
      } catch (_) {
        // 還沒錄，用手機朗讀。
      }
    }
    await _tts.setLanguage('zh-TW');
    await _tts.setSpeechRate(0.45);
  }

  Future<void> say(String id) async {
    await _player.stop();
    await _tts.stop();
    if (_recorded.contains(id)) {
      await _player.play(AssetSource('voice/$id.mp3'));
    } else if (_lines[id] case final text?) {
      await _tts.speak(text);
    }
  }

  Future<void> dispose() async {
    await _player.dispose();
    await _tts.stop();
  }
}

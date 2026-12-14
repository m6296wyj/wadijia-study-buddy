import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

/// 用裝置內建的英文語音念單字和對話（離線、不上傳）。
class EnglishSpeaker {
  final _tts = FlutterTts();
  bool _ready = false;
  int _run = 0; // 每次 stop() 都換一輪，讓正在播的整段對話停下來

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    await _tts.awaitSpeakCompletion(true);
    if (Platform.isIOS) {
      await _tts.setSharedInstance(true);
      // 靜音開關打開時也要有聲音。
      await _tts.setIosAudioCategory(IosTextToSpeechAudioCategory.playback, [
        IosTextToSpeechAudioCategoryOptions.mixWithOthers,
      ]);
    }
    final ok = await _tts.isLanguageAvailable('en-US');
    await _tts.setLanguage(ok == true ? 'en-US' : 'en-GB');
    // 給孩子聽：慢一點。Android 和 iOS 的速度刻度不同。
    await _tts.setSpeechRate(Platform.isIOS ? 0.42 : 0.38);
    debugPrint('[speak] 英文語音 ${ok == true ? 'en-US' : 'en-GB'}');
  }

  /// 念一句。[kid] = 小朋友的角色，聲音高一點。
  Future<void> say(String text, {bool kid = false}) async {
    await _init();
    await _tts.stop();
    await _tts.setPitch(kid ? 1.35 : 1.0);
    await _tts.speak(text);
  }

  /// 依序念好幾句；[onLine] 告訴畫面現在念到第幾句（-1 = 念完或被停）。
  Future<void> sayAll(
    List<({String text, bool kid})> lines, {
    void Function(int index)? onLine,
  }) async {
    await _init();
    final run = ++_run;
    await _tts.stop();
    for (var i = 0; i < lines.length; i++) {
      if (run != _run) return;
      onLine?.call(i);
      await _tts.setPitch(lines[i].kid ? 1.35 : 1.0);
      await _tts.speak(lines[i].text);
      await Future<void>.delayed(const Duration(milliseconds: 450));
    }
    if (run == _run) onLine?.call(-1);
  }

  Future<void> stop() async {
    _run++;
    await _tts.stop();
  }
}

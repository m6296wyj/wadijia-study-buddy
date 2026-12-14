import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// 聽孩子說一句中文，轉成文字。不錄音存檔；優先在裝置上辨識，
/// 裝置不支援時改用系統的語音服務（Google／Apple）轉文字。
class SpeechInput {
  final _stt = SpeechToText();
  bool _ready = false;
  bool _onDevice = true;
  String? _localeId;
  void Function(String text, bool done)? _onText;
  void Function(String message)? _onFail;
  bool _gotText = false;

  bool get isListening => _stt.isListening;

  /// 第一次會跳出麥克風權限。回傳 false = 沒有權限或裝置不支援。
  Future<bool> _init() async {
    if (_ready) return true;
    _ready = await _stt.initialize(onError: _error, onStatus: _status);
    if (_ready) {
      final locales = await _stt.locales();
      final ids = locales.map((l) => l.localeId).toList();
      _localeId = ids.firstWhere(
        (id) => id.toLowerCase().replaceAll('-', '_') == 'zh_tw',
        orElse: () => ids.firstWhere(
          (id) => id.toLowerCase().contains('hant'),
          orElse: () => ids.firstWhere(
            (id) =>
                id.toLowerCase().startsWith('zh') ||
                id.toLowerCase().startsWith('cmn'),
            orElse: () => 'zh_TW',
          ),
        ),
      );
      debugPrint('[speech] 語言 $_localeId（共 ${ids.length} 種）');
    }
    return _ready;
  }

  Future<void> listen({
    required void Function(String text, bool done) onText,
    required void Function(String message) onFail,
  }) async {
    _onText = onText;
    _onFail = onFail;
    if (!await _init()) {
      onFail('不能用麥克風，請家長在設定裡打開麥克風權限');
      return;
    }
    await _start();
  }

  Future<void> _start() async {
    _gotText = false;
    debugPrint('[speech] 開始聽（${_onDevice ? '裝置上辨識' : '系統語音服務'}）');
    await _stt.listen(
      onResult: _result,
      listenOptions: SpeechListenOptions(
        localeId: _localeId,
        onDevice: _onDevice,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.search,
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> stop() => _stt.stop();

  void _result(SpeechRecognitionResult r) {
    if (r.recognizedWords.isNotEmpty) _gotText = true;
    _onText?.call(r.recognizedWords, r.finalResult);
  }

  void _status(String status) => debugPrint('[speech] 狀態 $status');

  void _error(SpeechRecognitionError e) {
    debugPrint('[speech] 錯誤 ${e.errorMsg}（裝置上=$_onDevice）');
    // 裝置上沒有中文辨識：改用系統語音服務再聽一次。
    final unsupported = const {
      'error_language_not_supported',
      'error_language_unavailable',
      'error_server_disconnected',
      'error_client',
    }.contains(e.errorMsg);
    if (_onDevice && unsupported && !_gotText) {
      _onDevice = false;
      _start();
      return;
    }
    _onFail?.call(switch (e.errorMsg) {
      'error_no_match' || 'error_speech_timeout' => '沒聽清楚，再說一次好嗎？',
      'error_language_not_supported' ||
      'error_language_unavailable' => '平板還沒有中文語音辨識，請家長下載「中文（台灣）」語音包，先用打字的喔',
      'error_network' || 'error_network_timeout' => '連不上語音服務，可以用打字的喔',
      _ => '沒聽清楚，再說一次好嗎？',
    });
  }
}

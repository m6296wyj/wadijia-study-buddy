import 'dart:async';
import 'dart:typed_data';

import 'package:record/record.dart';

/// 錄孩子說的一句話（最多 10 秒），只放在記憶體裡，
/// 送給後端理解後就丟掉；不寫檔、不保存。
class VoiceRecorder {
  static const sampleRate = 16000;
  static const maxLength = Duration(seconds: 10);

  final _rec = AudioRecorder();
  final _pcm = BytesBuilder(copy: false);
  StreamSubscription<Uint8List>? _sub;
  Timer? _limit;

  bool get isRecording => _sub != null;

  /// 回傳 false = 沒有麥克風權限。到 10 秒會自動停，[onAutoStop] 會被呼叫。
  Future<bool> start({void Function()? onAutoStop}) async {
    if (!await _rec.hasPermission()) return false;
    _pcm.clear();
    final stream = await _rec.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: sampleRate,
        numChannels: 1,
      ),
    );
    _sub = stream.listen(_pcm.add);
    _limit = Timer(maxLength, () => onAutoStop?.call());
    return true;
  }

  /// 停止並回傳 WAV（16kHz 單聲道）；太短（不到 0.5 秒）回傳 null。
  Future<Uint8List?> stop() async {
    if (_sub == null) return null;
    _limit?.cancel();
    await _rec.stop();
    await _sub?.cancel();
    _sub = null;
    final pcm = _pcm.takeBytes();
    if (pcm.length < sampleRate) return null; // 0.5 秒 × 2 bytes
    return wav(pcm);
  }

  Future<void> dispose() async {
    _limit?.cancel();
    await _sub?.cancel();
    _sub = null;
    _pcm.clear();
    await _rec.dispose();
  }

  /// 16-bit PCM 加上 WAV 檔頭。
  static Uint8List wav(Uint8List pcm, {int rate = sampleRate}) {
    final h = ByteData(44);
    void str(int at, String s) {
      for (var i = 0; i < s.length; i++) {
        h.setUint8(at + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    h.setUint32(4, 36 + pcm.length, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    h.setUint32(16, 16, Endian.little);
    h.setUint16(20, 1, Endian.little); // PCM
    h.setUint16(22, 1, Endian.little); // 單聲道
    h.setUint32(24, rate, Endian.little);
    h.setUint32(28, rate * 2, Endian.little);
    h.setUint16(32, 2, Endian.little);
    h.setUint16(34, 16, Endian.little);
    str(36, 'data');
    h.setUint32(40, pcm.length, Endian.little);
    return (BytesBuilder(copy: false)
          ..add(h.buffer.asUint8List())
          ..add(pcm))
        .takeBytes();
  }
}

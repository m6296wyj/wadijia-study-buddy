import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/english/voice_recorder.dart';

void main() {
  test('wav header describes 16 kHz mono 16-bit PCM', () {
    final pcm = Uint8List(32000); // 1 秒
    final wav = VoiceRecorder.wav(pcm);
    final h = ByteData.sublistView(wav);
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
    expect(h.getUint16(22, Endian.little), 1);
    expect(h.getUint32(24, Endian.little), 16000);
    expect(h.getUint32(40, Endian.little), 32000);
    expect(wav.length, 44 + 32000);
  });
}

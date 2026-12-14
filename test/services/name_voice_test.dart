import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/parent/parent_settings.dart';
import 'package:kids_ai_learn/services/voice/name_voice.dart';
import 'package:kids_ai_learn/services/voice/voice_coach.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('nickname must be 1-6 Chinese characters or letters', () {
    expect(cleanNickname(' 致融 '), '致融');
    expect(cleanNickname('Amy'), 'Amy');
    expect(cleanNickname(''), isNull);
    expect(cleanNickname('一二三四五六七'), isNull);
    expect(cleanNickname('小明123'), isNull);
    expect(cleanNickname('小明，你好'), isNull);
  });

  test('every named line puts the name in and has a built-in fallback', () {
    final builtIn = parseVoiceLines(
      File('assets/voice/lines.tsv').readAsStringSync(),
    );
    for (final id in namedLines.keys) {
      expect(builtIn.containsKey(id), isTrue, reason: id);
      expect(namedText(id, '致融'), contains('致融'), reason: id);
    }
    expect(namedText('looking_around', '致融'), startsWith('致融要專心一點喔'));
  });

  test('nickname is remembered and can be cleared', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await ParentSettings.nickname(), isNull);
    await ParentSettings.setNickname('致融');
    expect(await ParentSettings.nickname(), '致融');
    await ParentSettings.setNickname(null);
    expect(await ParentSettings.nickname(), isNull);
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/services/voice/voice_coach.dart';

void main() {
  test('every reminder used by the study page has a line', () {
    final lines = parseVoiceLines(
      File('assets/voice/lines.tsv').readAsStringSync(),
    );
    for (final id in [
      'start',
      'left_seat',
      'looking_around',
      'sleepy',
      'still_away',
      'welcome_back',
      'finish',
    ]) {
      expect(lines[id], isNotEmpty, reason: id);
    }
  });
}

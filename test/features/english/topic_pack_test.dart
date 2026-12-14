import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/english/topic_pack.dart';

void main() {
  test('parses every sample pack in content/topics', () {
    final files = Directory(
      'content/topics',
    ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
    expect(files, isNotEmpty);
    for (final f in files) {
      final pack = TopicPack.fromJson(
        jsonDecode(f.readAsStringSync()) as Map<String, dynamic>,
      );
      expect(pack.words, hasLength(5));
      expect(pack.dialogue, hasLength(6));
      expect(pack.dialogue.first.isKid, isFalse);
    }
  });

  test('rejects a dialogue line with an unknown role', () {
    final j =
        jsonDecode(File('content/topics/圖書館.json').readAsStringSync())
            as Map<String, dynamic>;
    (j['dialogue'] as List).first['role'] = 'teacher';
    expect(() => TopicPack.fromJson(j), throwsFormatException);
  });
}

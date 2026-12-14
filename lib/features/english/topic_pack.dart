/// 英文小對話的一個主題：5 個單字 + 一段角色對話。
class TopicPack {
  const TopicPack({
    required this.topicZh,
    required this.topicEn,
    required this.emoji,
    required this.words,
    required this.roles,
    required this.dialogue,
    this.heard,
  });

  /// 用說的時候，小幫手聽到的話（讓孩子確認）。
  final String? heard;

  final String topicZh;
  final String topicEn;
  final String emoji;
  final List<TopicWord> words;

  /// 角色 id（kid / other）→ 角色名稱。
  final Map<String, TopicRole> roles;
  final List<DialogueLine> dialogue;

  /// 格式不對就丟出 FormatException。
  factory TopicPack.fromJson(Map<String, dynamic> j) {
    String s(Map<String, dynamic> m, String k) {
      final v = m[k];
      if (v is String && v.isNotEmpty) return v;
      throw FormatException('缺少 $k');
    }

    final words = [
      for (final w in (j['words'] as List).cast<Map<String, dynamic>>())
        TopicWord(
          en: s(w, 'en'),
          zh: s(w, 'zh'),
          example: s(w, 'example'),
          exampleZh: s(w, 'example_zh'),
        ),
    ];
    final roles = {
      for (final r in (j['roles'] as List).cast<Map<String, dynamic>>())
        s(r, 'id'): TopicRole(en: s(r, 'en'), zh: s(r, 'zh')),
    };
    final dialogue = [
      for (final l in (j['dialogue'] as List).cast<Map<String, dynamic>>())
        DialogueLine(role: s(l, 'role'), en: s(l, 'en'), zh: s(l, 'zh')),
    ];
    if (words.isEmpty || dialogue.isEmpty) {
      throw const FormatException('內容是空的');
    }
    for (final l in dialogue) {
      if (!roles.containsKey(l.role)) throw FormatException('角色 ${l.role}');
    }
    return TopicPack(
      topicZh: s(j, 'topic_zh'),
      topicEn: s(j, 'topic_en'),
      emoji: s(j, 'emoji'),
      words: words,
      roles: roles,
      dialogue: dialogue,
      heard: j['heard'] is String ? j['heard'] as String : null,
    );
  }
}

class TopicWord {
  const TopicWord({
    required this.en,
    required this.zh,
    required this.example,
    required this.exampleZh,
  });

  final String en;
  final String zh;
  final String example;
  final String exampleZh;
}

class TopicRole {
  const TopicRole({required this.en, required this.zh});

  final String en;
  final String zh;
}

class DialogueLine {
  const DialogueLine({required this.role, required this.en, required this.zh});

  /// kid = 小朋友，other = 對方。
  final String role;
  final String en;
  final String zh;

  bool get isKid => role == 'kid';
}

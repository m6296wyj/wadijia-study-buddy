import 'package:flutter/material.dart';

import 'topic_pack.dart';

/// 顯示一個主題包：單字卡 + 角色對話。
class TopicPackPage extends StatelessWidget {
  const TopicPackPage({super.key, required this.pack});

  final TopicPack pack;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text('${pack.emoji} ${pack.topicZh}')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (pack.heard != null) ...[
            Text('🦉 小幫手聽到你說：「${pack.heard}」', style: text.titleMedium),
            const SizedBox(height: 12),
          ],
          Text(pack.topicEn, style: text.headlineMedium),
          const SizedBox(height: 20),
          Text('單字', style: text.titleLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final w in pack.words)
                Card(
                  child: SizedBox(
                    width: 200,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(w.en, style: text.headlineSmall),
                          Text(w.zh, style: text.titleMedium),
                          const SizedBox(height: 8),
                          Text(w.example, style: text.bodyMedium),
                          Text(
                            w.exampleZh,
                            style: text.bodySmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 28),
          Text('對話', style: text.titleLarge),
          const SizedBox(height: 8),
          for (final line in pack.dialogue)
            _Bubble(line: line, role: pack.roles[line.role]!),
        ],
      ),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.line, required this.role});

  final DialogueLine line;
  final TopicRole role;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final kid = line.isKid;
    return Align(
      alignment: kid ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(14),
        constraints: const BoxConstraints(maxWidth: 480),
        decoration: BoxDecoration(
          color: kid ? scheme.primaryContainer : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: kid
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            Text(
              kid ? '你（${role.zh}）' : role.zh,
              style: text.labelMedium?.copyWith(color: scheme.primary),
            ),
            Text(line.en, style: text.titleLarge),
            Text(line.zh, style: text.bodyMedium),
          ],
        ),
      ),
    );
  }
}

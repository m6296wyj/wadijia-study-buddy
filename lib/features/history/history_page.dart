import 'package:flutter/material.dart';

import 'study_record.dart';

/// 家長看的讀書紀錄（要先通過家長驗證才進得來）。
class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});

  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<StudyRecord>? _records;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await StudyHistory.all();
    if (mounted) setState(() => _records = r);
  }

  Future<void> _clear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('刪除全部紀錄？'),
        content: const Text('刪除後就找不回來了。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('刪除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await StudyHistory.clear();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final records = _records;
    return Scaffold(
      appBar: AppBar(
        title: const Text('讀書紀錄'),
        actions: [
          if (records != null && records.isNotEmpty)
            IconButton(
              tooltip: '刪除全部紀錄',
              icon: const Icon(Icons.delete_outline),
              onPressed: _clear,
            ),
        ],
      ),
      body: records == null
          ? const Center(child: CircularProgressIndicator())
          : records.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  '還沒有紀錄。\n孩子每讀完一次，這裡就會多一筆。',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18),
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: records.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, i) => i == records.length
                  ? const _PrivacyNote()
                  : _RecordTile(records[i]),
            ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  const _RecordTile(this.r);
  final StudyRecord r;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final summary = RecordSummary.of(r);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => RecordDetailPage(r)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      formatWhen(r.startedAt),
                      style: text.titleMedium,
                    ),
                  ),
                  Text('讀了 ${r.minutes} 分鐘', style: text.titleMedium),
                ],
              ),
              const SizedBox(height: 10),
              Timeline(r.timeline, height: 14),
              const SizedBox(height: 10),
              Text(summary.trend, style: text.bodyLarge),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一次讀書的詳細情形。
class RecordDetailPage extends StatelessWidget {
  const RecordDetailPage(this.r, {super.key});
  final StudyRecord r;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final summary = RecordSummary.of(r);
    final ratio = r.focusRatio;
    return Scaffold(
      appBar: AppBar(title: Text(formatWhen(r.startedAt))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text('這次的大概方向', style: text.titleLarge),
          const SizedBox(height: 8),
          Text(
            summary.trend,
            style: text.titleLarge?.copyWith(fontWeight: FontWeight.w600),
          ),
          if (summary.tip != null) ...[
            const SizedBox(height: 8),
            Text(summary.tip!, style: text.bodyLarge),
          ],
          const SizedBox(height: 24),
          Text('時間軸（一格一分鐘）', style: text.titleMedium),
          const SizedBox(height: 8),
          Timeline(r.timeline, height: 28),
          const SizedBox(height: 6),
          _TimeAxis(minutes: r.minutes),
          const SizedBox(height: 12),
          const _Legend(),
          const SizedBox(height: 24),
          _Fact('設定時間', '${r.plannedMinutes} 分鐘'),
          _Fact('實際讀了', '${r.minutes} 分鐘${r.endedEarly ? '（提早結束）' : ''}'),
          if (r.cameraOk) ...[
            _Fact('專心的時間', '約 ${r.focusedMinutes} 分鐘'),
            if (ratio != null)
              _Fact('看得到孩子時專心的比例', '約 ${(ratio * 100).round()}%'),
            _Fact('東張西望被提醒', '${r.lookingAround} 次'),
            _Fact('離開座位被提醒', '${r.leftSeat} 次'),
            _Fact('看起來想睡被提醒', '${r.sleepy} 次'),
            _Fact('提醒後自己回來', '${r.comebacks} 次'),
          ],
          _Fact('休息', '${r.breaks} 次'),
          const SizedBox(height: 24),
          Text(
            '鏡頭判斷會有誤差，例如光線、角度或孩子在翻書時，可能被當成分心。'
            '請把這裡當成參考，不要拿來處罰孩子。',
            style: text.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 17))),
        Text(
          value,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ],
    ),
  );
}

Color momentColor(Moment m) => switch (m) {
  Moment.focused => const Color(0xFF7FBF8E),
  Moment.drifting => const Color(0xFFE3C27A),
  Moment.resting => const Color(0xFF9DB7D5),
  Moment.away => const Color(0xFFC4B5DA),
  Moment.unknown => const Color(0xFFD5D9E0),
};

String momentLabel(Moment m) => switch (m) {
  Moment.focused => '專心',
  Moment.drifting => '分心',
  Moment.resting => '休息',
  Moment.away => '離開',
  Moment.unknown => '看不到',
};

/// 一排色塊：每一格是一分鐘。
class Timeline extends StatelessWidget {
  const Timeline(this.moments, {super.key, this.height = 20});
  final List<Moment> moments;
  final double height;

  @override
  Widget build(BuildContext context) {
    if (moments.isEmpty) return SizedBox(height: height);
    return Semantics(
      label: _describe(moments),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height / 3),
        child: SizedBox(
          height: height,
          child: Row(
            // 撐滿高度；沒有 child 的 ColoredBox 不會自己長高。
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in moments)
                Expanded(child: ColoredBox(color: momentColor(m))),
            ],
          ),
        ),
      ),
    );
  }

  static String _describe(List<Moment> ms) => Moment.values
      .map((m) => '${momentLabel(m)} ${ms.where((x) => x == m).length} 分鐘')
      .join('，');
}

class _TimeAxis extends StatelessWidget {
  const _TimeAxis({required this.minutes});
  final int minutes;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: [
        Text('開始', style: style),
        const Spacer(),
        if (minutes >= 4) Text('${minutes ~/ 2} 分', style: style),
        const Spacer(),
        Text('$minutes 分', style: style),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 8,
    children: [
      for (final m in Moment.values)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: momentColor(m),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            Text(momentLabel(m)),
          ],
        ),
    ],
  );
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text(
      '紀錄只存在這台平板上，只有時間和次數，沒有照片、影片或聲音，也不會上傳。'
      '最多保留最近 ${StudyHistory.maxRecords} 次。',
      textAlign: TextAlign.center,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// 例如「12/18（四）下午 4:05」。
String formatWhen(DateTime t) {
  const week = ['一', '二', '三', '四', '五', '六', '日'];
  final h = t.hour;
  final part = h < 12 ? '上午' : (h < 18 ? '下午' : '晚上');
  final h12 = h % 12 == 0 ? 12 : h % 12;
  final mm = t.minute.toString().padLeft(2, '0');
  return '${t.month}/${t.day}（${week[t.weekday - 1]}）$part $h12:$mm';
}

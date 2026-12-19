import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 讀書時間軸上每一分鐘的樣子。
enum Moment {
  /// 在寫作業或在想（低頭寫、抬頭想一想）。
  focused('f'),

  /// 分心：東張西望、離開座位、看起來想睡。
  drifting('d'),

  /// 孩子按了「休息一下」。
  resting('r'),

  /// 離開座位（計時暫停）。
  away('a'),

  /// 看不到、鏡頭沒開、剛開始還在找人。
  unknown('u');

  const Moment(this.code);
  final String code;

  static Moment of(String code) =>
      values.firstWhere((m) => m.code == code, orElse: () => unknown);
}

/// 最常出現的分心樣子（給家長的建議用）。
enum Drift { lookingAround, leftSeat, sleepy }

/// 一次讀書的紀錄。給家長看「這次大概的方向」。
///
/// 隱私：只有時間和數字，沒有影像、聲音或臉部資料；只存在這台裝置上，
/// 不上傳，家長可以全部刪除。
class StudyRecord {
  const StudyRecord({
    required this.startedAt,
    required this.plannedMinutes,
    required this.timeline,
    required this.cameraOk,
    required this.endedEarly,
    this.lookingAround = 0,
    this.leftSeat = 0,
    this.sleepy = 0,
    this.comebacks = 0,
    this.breaks = 0,
  });

  final DateTime startedAt;
  final int plannedMinutes;

  /// 每一分鐘一格（最後不滿一分鐘也算一格）。
  final List<Moment> timeline;
  final bool cameraOk;

  /// 時間還沒到就按了「結束」。
  final bool endedEarly;

  /// 各種提醒的次數。
  final int lookingAround;
  final int leftSeat;
  final int sleepy;

  /// 被提醒後自己回來繼續寫的次數。
  final int comebacks;

  /// 按「休息一下」的次數。
  final int breaks;

  int get minutes => timeline.length;
  int count(Moment m) => timeline.where((x) => x == m).length;
  int get focusedMinutes => count(Moment.focused);
  int get alerts => lookingAround + leftSeat + sleepy;

  /// 看得到孩子、而且不是休息的時間裡，專心的比例（0～1）。
  /// 沒有可判斷的時間時回傳 null。
  double? get focusRatio {
    final seen = count(Moment.focused) + count(Moment.drifting);
    return seen == 0 ? null : count(Moment.focused) / seen;
  }

  Drift? get mainDrift {
    final top = [
      (Drift.lookingAround, lookingAround),
      (Drift.leftSeat, leftSeat),
      (Drift.sleepy, sleepy),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return top.first.$2 == 0 ? null : top.first.$1;
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'at': startedAt.toIso8601String(),
    'plan': plannedMinutes,
    'tl': timeline.map((m) => m.code).join(),
    'cam': cameraOk,
    'early': endedEarly,
    'la': lookingAround,
    'ls': leftSeat,
    'sl': sleepy,
    'cb': comebacks,
    'br': breaks,
  };

  factory StudyRecord.fromJson(Map<String, dynamic> j) => StudyRecord(
    startedAt: DateTime.parse(j['at'] as String),
    plannedMinutes: j['plan'] as int? ?? 0,
    timeline: (j['tl'] as String? ?? '').split('').map(Moment.of).toList(),
    cameraOk: j['cam'] as bool? ?? false,
    endedEarly: j['early'] as bool? ?? false,
    lookingAround: j['la'] as int? ?? 0,
    leftSeat: j['ls'] as int? ?? 0,
    sleepy: j['sl'] as int? ?? 0,
    comebacks: j['cb'] as int? ?? 0,
    breaks: j['br'] as int? ?? 0,
  );
}

/// 讀書中一秒一秒記下狀態，結束時整理成每分鐘一格。
class SessionLog {
  SessionLog({DateTime? startedAt}) : startedAt = startedAt ?? DateTime.now();

  final DateTime startedAt;
  final _seconds = <Moment>[];
  int lookingAround = 0;
  int leftSeat = 0;
  int sleepy = 0;
  int comebacks = 0;
  int breaks = 0;

  void second(Moment m) => _seconds.add(m);

  /// 每 60 秒一格，取那一分鐘裡最多的狀態。
  /// 同樣多時：分心 > 專心 > 休息 > 看不到（家長比較想知道分心的時段）。
  static List<Moment> toMinutes(List<Moment> seconds) {
    const priority = [
      Moment.drifting,
      Moment.away,
      Moment.focused,
      Moment.resting,
      Moment.unknown,
    ];
    final out = <Moment>[];
    for (var i = 0; i < seconds.length; i += 60) {
      final chunk = seconds.sublist(i, (i + 60).clamp(0, seconds.length));
      // 最後不到 10 秒的零頭不算一格。
      if (chunk.length < 10 && out.isNotEmpty) break;
      Moment best = Moment.unknown;
      var bestN = -1;
      for (final m in priority) {
        final n = chunk.where((x) => x == m).length;
        if (n > bestN) {
          best = m;
          bestN = n;
        }
      }
      out.add(best);
    }
    return out;
  }

  StudyRecord finish({
    required int plannedMinutes,
    required bool cameraOk,
    required bool endedEarly,
  }) => StudyRecord(
    startedAt: startedAt,
    plannedMinutes: plannedMinutes,
    timeline: toMinutes(_seconds),
    cameraOk: cameraOk,
    endedEarly: endedEarly,
    lookingAround: lookingAround,
    leftSeat: leftSeat,
    sleepy: sleepy,
    comebacks: comebacks,
    breaks: breaks,
  );
}

/// 讀書紀錄的存放處：只在這台裝置的 SharedPreferences。
class StudyHistory {
  static const _key = 'history.records';

  /// 最多留幾筆，太舊的自動刪掉。
  static const maxRecords = 100;

  /// 不到 1 分鐘的不記（多半是按錯或試按）。
  static Future<void> add(StudyRecord r) async {
    if (r.minutes < 1) return;
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_key) ?? [];
    list.insert(0, jsonEncode(r.toJson()));
    await prefs.setStringList(_key, list.take(maxRecords).toList());
  }

  /// 新的在前面。
  static Future<List<StudyRecord>> all() async {
    final prefs = await SharedPreferences.getInstance();
    final out = <StudyRecord>[];
    for (final s in prefs.getStringList(_key) ?? const <String>[]) {
      try {
        out.add(StudyRecord.fromJson(jsonDecode(s) as Map<String, dynamic>));
      } catch (_) {
        // 壞掉的紀錄略過，不讓整頁打不開。
      }
    }
    return out;
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

/// 給家長的一句話：這次大概的方向，加一個溫和的建議。
/// 不評分、不比較，只描述看到的樣子。
class RecordSummary {
  const RecordSummary(this.trend, this.tip);
  final String trend;
  final String? tip;

  factory RecordSummary.of(StudyRecord r) {
    if (!r.cameraOk) {
      return const RecordSummary('這次鏡頭沒有開，只記下讀書時間。', null);
    }
    final ratio = r.focusRatio;
    if (ratio == null) {
      return const RecordSummary(
        '這次大部分時間看不到孩子，沒辦法判斷專心的情形。',
        '可以檢查平板的位置和光線，讓鏡頭看得到孩子的臉。',
      );
    }

    // 前半和後半各自的專心比例，看是越來越專心還是越來越分心。
    final seen = r.timeline
        .where((m) => m == Moment.focused || m == Moment.drifting)
        .toList();
    String trend;
    if (seen.length >= 6) {
      double part(List<Moment> xs) =>
          xs.where((m) => m == Moment.focused).length / xs.length;
      final half = seen.length ~/ 2;
      final first = part(seen.sublist(0, half));
      final second = part(seen.sublist(half));
      if (first - second >= 0.25) {
        trend = '前半段比較專心，後半段開始容易分心。';
      } else if (second - first >= 0.25) {
        trend = '一開始比較難進入狀況，後面越來越專心。';
      } else {
        trend = _overall(ratio);
      }
    } else {
      trend = _overall(ratio);
    }

    String? tip;
    final drift = r.mainDrift;
    if (trend.startsWith('前半段')) {
      tip = '可能是累了，下次可以試試時間短一點，或中間休息一下。';
    } else if (drift == Drift.lookingAround) {
      tip = '最常東張西望，可以看看桌子附近有沒有容易吸引孩子的東西。';
    } else if (drift == Drift.leftSeat) {
      tip = '比較常離開座位，開始前可以先喝水、上廁所、把需要的東西拿齊。';
    } else if (drift == Drift.sleepy) {
      tip = '看起來有點累，可以注意睡眠，或換一個比較有精神的時段。';
    }
    if (r.comebacks > 0) {
      final praise = '被提醒後有 ${r.comebacks} 次自己回來繼續寫，可以稱讚孩子。';
      tip = tip == null ? praise : '$tip\n$praise';
    }
    return RecordSummary(trend, tip);
  }

  static String _overall(double ratio) => ratio >= 0.8
      ? '整段都很穩定，大部分時間都在寫。'
      : ratio >= 0.5
      ? '大致上有在寫，中間有幾段分心。'
      : '這次比較難專心，分心的時間比較多。';
}

import 'dart:math' as math;

import '../focus/camera/face_reading.dart';

/// 計分池的一條規則：符合時每秒加（或減）幾分。
class DriftRule {
  const DriftRule(this.id, this.label, this.perSecond, this.why);

  /// 寫進測試紀錄用的代號。
  final String id;

  /// 診斷資訊顯示的名字。
  final String label;

  /// 每秒加幾分；負的是減分。
  final double perSecond;

  /// 為什麼這樣算（給以後調整的人看）。
  final String why;
}

/// 「看起來像在寫，但可能在發呆」的計分池。
///
/// 明確的分心（轉頭、盯著平板、離開、閉眼）由 [StudyWatcher] 直接判斷。
/// 這裡只處理**看起來在看作業、但說不準**的狀況：每條規則符合時每秒加分，
/// 有在寫、在讀的跡象就減分，分數到 [threshold] 才輕輕問一句。
/// 一次的訊號不算數，要持續一段時間才會累積到門檻。
///
/// 規則和分數都是起始估計，要用測試紀錄調整。見
/// docs/design/distraction_catalog.md「計分池」。
class DriftScore {
  DriftScore({
    this.threshold = 60,
    this.cap = 100,
    this.decayPerSecond = 0.5,
    this.stillWindow = const Duration(seconds: 8),
    this.motionWindow = const Duration(seconds: 4),
    this.stillHead = 0.8,
    this.stillEyes = 0.03,
    this.moveHead = 1.2,
    this.scanEyes = 0.2,
    this.mouthOpen = 0.35,
  });

  /// 分數到這裡就提醒。
  final double threshold;

  /// 分數最多累積到這裡（避免發呆很久之後，要很久才降下來）。
  final double cap;

  /// 沒有任何規則符合時，每秒自然減幾分。
  final double decayPerSecond;

  /// 「完全不動」要看多久的資料。
  final Duration stillWindow;

  /// 「有在動」（寫字、掃字）看多久的資料。
  final Duration motionWindow;

  /// 頭左右、上下的標準差都小於這個角度，算頭不動。
  /// 實測寫字時 8 秒內頭的標準差小於 0.8 度的只有 3%。
  final double stillHead;

  /// 眼睛往下、往左右的標準差都小於這個值，算眼睛不動。
  final double stillEyes;

  /// 頭左右或上下的標準差超過這個角度，算頭跟著筆在動（寫字）。
  /// 實測寫字時 5 秒內約 1.6～1.9 度。
  final double moveHead;

  /// 眼睛左右在 [motionWindow] 內來回超過這個範圍，算在一行一行讀。
  final double scanEyes;

  /// 嘴巴張開超過這個值（打哈欠、講話）。
  final double mouthOpen;

  static const still = DriftRule(
    'still',
    '頭和眼睛都不動',
    1.0,
    '盯著橡皮擦、發呆：頭和眼睛都靜止很久。寫字時頭會跟著筆小動，讀書時眼睛會掃。',
  );
  static const mouth = DriftRule(
    'mouth',
    '嘴巴一直張開',
    1.0,
    '打哈欠、講話、吃東西。小聲唸題目時會同時在寫或在讀，會被減分抵掉。',
  );
  static const writing = DriftRule(
    'writing',
    '頭跟著筆在動',
    -3.0,
    '寫字時頭會一直小幅移動，是在寫的跡象。',
  );
  static const reading = DriftRule(
    'reading',
    '眼睛在掃字',
    -3.0,
    '讀書時眼睛會左右來回，是在讀的跡象。',
  );

  /// 全部規則，依顯示順序。
  ///
  /// 考慮過但沒放的：「眼睛往旁邊看」。計分池只管眼睛往下看的時候，
  /// 往下又往旁邊通常是在看旁邊的課本（抄題目），是在寫；往上看旁邊
  /// （電視、家人）已經由「想一想」太久的規則處理。
  static const rules = [still, mouth, writing, reading];

  double _score = 0;
  Set<String> _active = {};
  final Map<String, double> _total = {};
  final List<(DateTime, FaceSample)> _recent = [];

  /// 目前的分數（0～[cap]）。
  double get score => _score;

  /// 這一刻符合的規則代號。
  Set<String> get active => _active;

  /// 本次每條規則累計加減了幾分（給測試紀錄和診斷資訊看）。
  Map<String, double> get totals => Map.unmodifiable(_total);

  bool get full => _score >= threshold;

  /// 一張畫面。[ambiguous]：這一刻看起來在看作業（不是明確的分心，也不是
  /// 看不到人）；只有這時候才計分，其他時候分數不動。
  void add(
    FaceSample s,
    DateTime now,
    Duration step, {
    required bool ambiguous,
  }) {
    if (!s.facePresent || s.lookDown == null) {
      // 看不到臉、或沒有眼睛數字（ML Kit）：中斷，不計分。
      _recent.clear();
      _active = {};
      return;
    }
    _recent.add((now, s));
    final keep = now.subtract(stillWindow);
    while (_recent.first.$1.isBefore(keep)) {
      _recent.removeAt(0);
    }
    if (!ambiguous) {
      _active = {};
      return;
    }
    final hits = _check(now);
    _active = {for (final r in hits) r.id};
    final secs = step.inMilliseconds / 1000;
    var delta = hits.isEmpty ? -decayPerSecond * secs : 0.0;
    for (final r in hits) {
      final d = r.perSecond * secs;
      delta += d;
      _total[r.id] = (_total[r.id] ?? 0) + d;
    }
    _score = (_score + delta).clamp(0.0, cap);
  }

  /// 提醒過或回來寫了：重新開始累積。
  void reset() {
    _score = 0;
    _active = {};
  }

  List<DriftRule> _check(DateTime now) {
    final hits = <DriftRule>[];
    final all = [for (final (_, s) in _recent) s];
    final from = now.subtract(motionWindow);
    final short = [
      for (final (t, s) in _recent)
        if (!t.isBefore(from)) s,
    ];
    if (short.length < 4) return hits;

    final movingHead =
        _sd([for (final s in short) s.yaw]) >= moveHead ||
        _sd([for (final s in short) s.pitch]) >= moveHead;
    final scanning = _range([for (final s in short) s.lookSide]) >= scanEyes;
    if (movingHead) hits.add(writing);
    if (scanning) hits.add(reading);

    // 「不動」要整段 [stillWindow] 都有資料。
    final covered =
        _recent.isNotEmpty &&
        now.difference(_recent.first.$1) >= stillWindow * 0.9 &&
        all.length >= 10;
    if (covered && !movingHead && !scanning) {
      final headStill =
          _sd([for (final s in all) s.yaw]) < stillHead &&
          _sd([for (final s in all) s.pitch]) < stillHead;
      final eyesStill =
          _sd([for (final s in all) s.lookDown]) < stillEyes &&
          _sd([for (final s in all) s.lookSide]) < stillEyes;
      if (headStill && eyesStill) hits.add(still);
    }

    final jaw = _median([for (final s in short) s.jawOpen]);
    if (jaw != null && jaw >= mouthOpen) hits.add(mouth);
    return hits;
  }

  static double _sd(List<double?> values) {
    final v = values.whereType<double>().toList();
    if (v.length < 2) return 0;
    final mean = v.reduce((a, b) => a + b) / v.length;
    var sum = 0.0;
    for (final x in v) {
      sum += (x - mean) * (x - mean);
    }
    return math.sqrt(sum / v.length);
  }

  static double _range(List<double?> values) {
    final v = values.whereType<double>().toList();
    if (v.length < 2) return 0;
    return v.reduce(math.max) - v.reduce(math.min);
  }

  static double? _median(List<double?> values) {
    final v = values.whereType<double>().toList()..sort();
    return v.isEmpty ? null : v[v.length ~/ 2];
  }
}

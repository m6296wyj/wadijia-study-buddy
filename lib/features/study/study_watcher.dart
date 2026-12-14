import 'package:flutter/foundation.dart';

import '../focus/camera/face_reading.dart';

/// 讀書小幫手要說的話。
enum StudyAlert {
  /// 看不到人一段時間（可能離開座位）。
  leftSeat,

  /// 頭一直轉向旁邊（東張西望、聊天、看電視）。
  lookingAround,

  /// 眼睛閉著一段時間（可能累了、趴著）。
  sleepy,

  /// 提醒後還沒回來，再提醒一次。
  stillAway,

  /// 提醒後回來專心了，稱讚一下。
  welcomeBack,

  /// 一開始就偵測不到臉（平板擺放角度、光線）。不是孩子分心，請調整平板。
  cantSee,
}

/// 每張畫面判斷出的狀態。
enum _State { focused, headDown, leftSeat, lookingAround, sleepy, unknown }

/// 孩子寫紙本作業時，用鏡頭判斷是否分心。孩子不碰平板，所以只看鏡頭。
///
/// 設計上要處理的實際狀況：
/// 1. 平板放在側邊：以「看作業的方向」為準，不是以鏡頭為準。孩子不需要配合
///    校正：取最近 [directionWindow] 內頭部方向的中位數，會隨坐姿、平板位置
///    自動調整，短暫轉頭不影響。
/// 2. 偵測數值會跳動：不要求「連續」幾秒，而是看最近一段時間內分心的時間
///    累積到多少（例如 18.75 秒內有 15 秒在轉頭）。
/// 3. 頭轉太多偵測不到臉：臉消失前頭是轉開的，算東張西望，不算離座。
/// 4. 低頭寫字偵測不到臉、或眼皮垂下看起來像閉眼：臉消失前是低頭的，
///    在 [headDownLimit] 內都算在寫作業；低頭時眼睛看起來閉著也不算想睡。
/// 5. 一開始就看不到臉（擺放、光線）：先說「看不到你」，不當成離座
///    （參考 Euro NCAP：系統無法運作時要告知，不能當成駕駛有狀況）。
/// 6. 一下看這一下看那，每次都很短：[cumulativeWindow] 內累計轉開
///    [cumulativeAway] 也提醒（參考 Euro NCAP 的 30 秒內累計 10 秒）。
/// 7. 打瞌睡（一直慢慢眨眼）：[sleepyWindow] 內閉眼比例超過
///    [sleepyRatio] 也算想睡（參考 PERCLOS：每分鐘閉眼的時間比例）。
///
/// 隱私：只收到臉部偵測的數字，不收影像；所有狀態只在記憶體裡。
/// 門檻是起始估計，需實際試用後調整。
class StudyWatcher {
  StudyWatcher({
    required this.onAlert,
    this.leftSeatLimit = const Duration(seconds: 30),
    this.lookAroundLimit = const Duration(seconds: 15),
    this.sleepyLimit = const Duration(seconds: 10),
    this.headDownLimit = const Duration(minutes: 3),
    this.maxYaw = 15,
    this.lookingDownPitch = -15,
    this.repeatEvery = const Duration(seconds: 45),
    this.maxRepeats = 2,
    this.backAfter = const Duration(seconds: 3),
    this.cantSeeAfter = const Duration(seconds: 10),
    this.cumulativeAway = const Duration(seconds: 30),
    this.cumulativeWindow = const Duration(seconds: 60),
    this.sleepyWindow = const Duration(seconds: 60),
    this.sleepyRatio = 0.3,
    this.directionWindow = const Duration(minutes: 3),
    this.minDirectionData = const Duration(seconds: 20),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(StudyAlert alert) onAlert;

  /// 累積多久看不到人才提醒。
  final Duration leftSeatLimit;

  /// 累積多久頭轉向旁邊才提醒。
  final Duration lookAroundLimit;

  /// 累積多久眼睛閉著才提醒。
  final Duration sleepyLimit;

  /// 低頭後偵測不到臉，多久內仍當作在寫作業。
  final Duration headDownLimit;

  /// 頭左右偏離看作業的方向幾度算「轉向旁邊」（用最近 1.5 秒的中位數）。
  /// 實測：坐好時約 ±5 度內跳動；轉頭時在 22～52 度之間跳動，
  /// 頭轉到約 50～60 度臉就偵測不到了，所以門檻不能太大。
  final double maxYaw;

  /// 頭的上下角度低於這個值算低頭（ML Kit：正值是抬頭）。
  final double lookingDownPitch;

  /// 提醒後還沒回來，隔多久再提醒。
  final Duration repeatEvery;

  /// 最多再提醒幾次（之後安靜等孩子回來，不一直唸）。
  final int maxRepeats;

  /// 回到專心狀態多久才算真的回來（避免一閃而過）。
  final Duration backAfter;

  /// 開始後多久都沒看過臉，就說「看不到你」。
  final Duration cantSeeAfter;

  /// 在 [cumulativeWindow] 內累計分心多久就提醒（短暫但頻繁的分心）。
  final Duration cumulativeAway;
  final Duration cumulativeWindow;

  /// 在 [sleepyWindow] 內閉眼時間超過這個比例算想睡。
  final Duration sleepyWindow;
  final double sleepyRatio;

  /// 用最近多久的頭部方向推算「看作業的方向」。
  final Duration directionWindow;

  /// 至少要累積多久的資料才開始判斷東張西望。
  final Duration minDirectionData;

  final DateTime Function() _now;

  /// 分心時間要在 limit × 這個倍數的時間內累積到 limit 才提醒。
  static const _windowFactor = 1.25;

  final List<(DateTime, _State)> _history = [];
  final List<(DateTime, double)> _yaws = [];

  /// 一直朝同一個新方向（平板被移動了）的紀錄。
  final List<(DateTime, double)> _moved = [];

  /// 穩定朝新方向多久，就當作平板換位置、重新學方向。
  static const _moveAfter = Duration(minutes: 2);
  DateTime? _lastBaseUpdate;
  double? _baseYaw;

  FaceSample? _lastFace;
  DateTime? _startedAt;
  bool _everSeen = false;
  bool _cantSeeSaid = false;
  final List<(DateTime, double)> _recentYaws = [];
  double? _smoothYaw;
  DateTime? _lostAt;
  _State? _lostAs;

  DateTime? _lastAlert;
  DateTime? _lastSample;
  bool _alerted = false;
  int _repeats = 0;
  bool _paused = false;
  Duration _focused = Duration.zero;
  Duration _total = Duration.zero;

  /// 本次專心的時間（只在記憶體，結束時顯示給孩子看）。
  Duration get focusedTime => _focused;

  /// 本次偵測的總時間。
  Duration get totalTime => _total;

  /// 推算出的「看作業的方向」（頭的左右角度）；資料還不夠時是 null。
  double? get baseYaw => _baseYaw;

  void pause() {
    _paused = true;
    _lastSample = null;
  }

  void resume() {
    _paused = false;
    _startedAt = null;
    _everSeen = false;
    _recentYaws.clear();
    _history.clear();
    _lostAt = null;
  }

  void addSample(FaceSample sample) {
    if (_paused) return;
    final now = _now();
    final last = _lastSample;
    _lastSample = now;
    // 每張畫面間隔約 0.3 秒；中間斷掉（例如鏡頭重開）最多算 1 秒。
    var step = last == null ? Duration.zero : now.difference(last);
    if (step > const Duration(seconds: 1)) step = const Duration(seconds: 1);
    _total += step;
    final state = _classify(sample, now);
    _learnDirection(sample, state, now);
    if (state == _State.focused || state == _State.headDown) _focused += step;

    _history.add((now, state));
    var span = leftSeatLimit * _windowFactor;
    for (final w in [cumulativeWindow, sleepyWindow]) {
      if (w > span) span = w;
    }
    final keep = now.subtract(span * 1.1);
    while (_history.isNotEmpty && _history.first.$1.isBefore(keep)) {
      _history.removeAt(0);
    }

    if (state == _State.unknown) {
      if (!_cantSeeSaid && now.difference(_startedAt!) >= cantSeeAfter) {
        _cantSeeSaid = true;
        onAlert(StudyAlert.cantSee);
      }
      return;
    }

    if (_alerted) {
      _afterAlert(now);
    } else {
      _checkAlert(now);
    }
  }

  void _checkAlert(DateTime now) {
    // 先看最短的門檻，讓最明確的原因先被說出來。
    for (final (kind, state, limit) in [
      (StudyAlert.sleepy, _State.sleepy, sleepyLimit),
      (StudyAlert.lookingAround, _State.lookingAround, lookAroundLimit),
      (StudyAlert.leftSeat, _State.leftSeat, leftSeatLimit),
    ]) {
      if (_timeIn({state}, limit * _windowFactor, now) >= limit) {
        _alert(kind, now);
        return;
      }
    }
    // 打瞌睡：一分鐘內閉眼的比例（PERCLOS）。
    if (_spans(sleepyWindow, now) &&
        _timeIn({_State.sleepy}, sleepyWindow, now) >=
            sleepyWindow * sleepyRatio) {
      _alert(StudyAlert.sleepy, now);
      return;
    }
    // 短暫但頻繁（一下轉頭、一下不見）累計也算。
    const away = {_State.leftSeat, _State.lookingAround, _State.sleepy};
    if (_timeIn(away, cumulativeWindow, now) >= cumulativeAway) {
      _alert(StudyAlert.lookingAround, now);
    }
  }

  void _afterAlert(DateTime now) {
    const ok = {_State.focused, _State.headDown};
    if (_timeIn(ok, backAfter, now) >= backAfter * 0.8) {
      _alerted = false;
      _repeats = 0;
      _history.clear();
      onAlert(StudyAlert.welcomeBack);
      return;
    }
    if (_repeats < maxRepeats && now.difference(_lastAlert!) >= repeatEvery) {
      _repeats++;
      _lastAlert = now;
      onAlert(StudyAlert.stillAway);
    }
  }

  void _alert(StudyAlert kind, DateTime now) {
    _alerted = true;
    _lastAlert = now;
    onAlert(kind);
  }

  /// 最近 [window] 內處於 [states] 的時間。
  Duration _timeIn(Set<_State> states, Duration window, DateTime now) {
    final from = now.subtract(window);
    var total = Duration.zero;
    for (var i = 1; i < _history.length; i++) {
      final (t, s) = _history[i];
      if (t.isBefore(from) || !states.contains(s)) continue;
      var step = t.difference(_history[i - 1].$1);
      if (step > const Duration(seconds: 1)) step = const Duration(seconds: 1);
      total += step;
    }
    return total;
  }

  /// 紀錄是否已涵蓋最近 [window]。
  bool _spans(Duration window, DateTime now) =>
      _history.isNotEmpty && now.difference(_history.first.$1) >= window * 0.95;

  _State _classify(FaceSample s, DateTime now) {
    _startedAt ??= now;
    if (!s.facePresent && !_everSeen) return _State.unknown;
    if (!s.facePresent) {
      // 臉不見時，看不見之前頭是什麼方向。
      if (_lostAt == null) {
        _lostAt = now;
        _lostAs = _reasonForLoss();
      }
      if (_lostAs == _State.headDown &&
          now.difference(_lostAt!) > headDownLimit) {
        return _State.leftSeat;
      }
      return _lostAs!;
    }
    _lostAt = null;
    _lastFace = s;
    _everSeen = true;
    _smooth(s, now);

    final lookingDown = (s.pitch ?? 0) < lookingDownPitch;
    // 低頭看作業時眼皮會垂下，看起來像閉眼，不算想睡。
    if (s.eyesClosed && !lookingDown) return _State.sleepy;
    if (_turnedAway(s)) return _State.lookingAround;
    return _State.focused;
  }

  /// 偵測數值會跳動，用最近 1.5 秒的中位數。
  void _smooth(FaceSample s, DateTime now) {
    final yaw = s.yaw;
    if (yaw == null) return;
    _recentYaws.add((now, yaw));
    final from = now.subtract(const Duration(milliseconds: 1500));
    while (_recentYaws.first.$1.isBefore(from)) {
      _recentYaws.removeAt(0);
    }
    final sorted = [for (final (_, y) in _recentYaws) y]..sort();
    _smoothYaw = sorted[sorted.length ~/ 2];
  }

  _State _reasonForLoss() {
    final last = _lastFace;
    if (last == null) return _State.leftSeat;
    // 頭轉太多偵測不到臉（看消失前那一刻，不用中位數）。
    final yaw = last.yaw;
    final base = _baseYaw;
    if (yaw != null && base != null && (yaw - base).abs() > maxYaw) {
      return _State.lookingAround;
    }
    // 低頭寫字偵測不到臉。
    if ((last.pitch ?? 0) < lookingDownPitch) return _State.headDown;
    return _State.leftSeat;
  }

  /// 平板移位置時，孩子看作業的方向會穩定地換到新角度；
  /// 東張西望則是到處看，角度分散。
  void _watchForMove(double yaw, DateTime now) {
    _moved.add((now, yaw));
    if (now.difference(_moved.first.$1) < _moveAfter) return;
    final sorted = [for (final (_, y) in _moved) y]..sort();
    final q1 = sorted[sorted.length ~/ 4];
    final q3 = sorted[sorted.length * 3 ~/ 4];
    if (q3 - q1 <= 10) {
      debugPrint('[study] 平板換位置，重新學方向');
      _yaws
        ..clear()
        ..addAll(_moved);
      _baseYaw = sorted[sorted.length ~/ 2];
    }
    _moved.clear();
  }

  bool _turnedAway(FaceSample s) {
    final yaw = _smoothYaw;
    final base = _baseYaw;
    // 還不知道看作業的方向時，不判斷東張西望。
    return yaw != null && base != null && (yaw - base).abs() > maxYaw;
  }

  void _learnDirection(FaceSample s, _State state, DateTime now) {
    final yaw = s.yaw;
    if (s.facePresent && !s.eyesClosed && yaw != null) {
      if (state == _State.lookingAround) {
        _watchForMove(yaw, now);
      } else {
        // 轉頭時的角度不拿來學，否則轉久了基準會被拉過去。
        _yaws.add((now, yaw));
        _moved.clear();
      }
    }
    final oldest = now.subtract(directionWindow);
    while (_yaws.isNotEmpty && _yaws.first.$1.isBefore(oldest)) {
      _yaws.removeAt(0);
    }
    // 每秒更新一次就夠了。
    final last = _lastBaseUpdate;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    _lastBaseUpdate = now;
    if (_yaws.isEmpty || now.difference(_yaws.first.$1) < minDirectionData) {
      return; // 資料還不夠：先不判斷東張西望。
    }
    final sorted = [for (final (_, y) in _yaws) y]..sort();
    final base = sorted[sorted.length ~/ 2];
    if (_baseYaw == null) {
      debugPrint('[study] 看作業的方向 左右=${base.round()}°');
    }
    _baseYaw = base;
  }
}

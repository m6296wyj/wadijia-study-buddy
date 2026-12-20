import 'package:flutter/foundation.dart';

import '../focus/camera/face_reading.dart';
import 'drift_score.dart';

/// 讀書小幫手要說的話。
enum StudyAlert {
  /// 看不到人一段時間（可能離開座位）。
  leftSeat,

  /// 頭一直轉向旁邊或抬著頭（東張西望、聊天、看電視）。
  lookingAround,

  /// 眼睛閉著一段時間（可能累了、趴著）。
  sleepy,

  /// 提醒後還沒回來，再提醒一次。
  stillAway,

  /// 提醒後回來專心了，稱讚一下。
  welcomeBack,

  /// 一開始就偵測不到臉（平板擺放角度、光線）。不是孩子分心，請調整平板。
  cantSee,

  /// 看起來在看作業，但計分池累積到門檻（可能發呆、卡住）。輕輕問一句，
  /// 不當成分心、不算提醒次數。
  drifting,
}

/// 每張畫面判斷出的狀態。
/// 狀態點的顏色：綠（在寫）、暖黃（輕輕提醒）、灰（中性）。
enum StatusTone { good, warm, neutral }

class StudyStatus {
  const StudyStatus(this.label, this.tone);
  final String label;
  final StatusTone tone;

  @override
  bool operator ==(Object other) =>
      other is StudyStatus && other.label == label && other.tone == tone;

  @override
  int get hashCode => Object.hash(label, tone);
}

enum _State {
  focused,
  headDown,
  headUp,
  atScreen,
  leftSeat,
  lookingAround,
  sleepy,
  unknown,
}

/// 孩子寫紙本作業時，用鏡頭判斷是否分心。孩子不碰平板，所以只看鏡頭。
///
/// 基本原則：寫作業、看書時是「低頭」看著作業；偏離這個姿勢才是分心。
///
/// 設計上要處理的實際狀況：
/// 1. 平板放在側邊、高度不同：以孩子「寫作業時的頭部方向」為準，不是以鏡頭
///    為準。孩子不需要配合校正：取最近 [directionWindow] 內專心時頭部方向
///    （左右、上下）的中位數，轉頭或抬頭時的角度不拿來學，避免被拉偏。
///    頭穩定朝新方向一段時間（平板被移動）才重新學。
/// 2. 抬頭：比寫作業時的角度抬高超過 [maxPitchUp] 度算抬頭。孩子思考時
///    會抬頭看別處，所以要累積 [headUpLimit] 才提醒。
///    實測：低頭寫字約 -7～-15 度，抬頭看前方約 +11～+18 度。
/// 3. 偵測數值會跳動：用 1.5 秒中位數，並看一段時間內累積的分心時間，
///    不要求「連續」。
/// 4. 頭轉太多偵測不到臉：臉消失前頭是轉開的，算東張西望，不算離座。
/// 5. 低頭太多偵測不到臉、或眼皮垂下看起來像閉眼：臉消失前是低頭的，
///    在 [headDownLimit] 內都算在寫作業；低頭時眼睛看起來閉著也不算想睡。
/// 6. 一開始就看不到臉（擺放、光線）：先說「看不到你」，不當成離座
///    （參考 Euro NCAP：系統無法運作時要告知，不能當成駕駛有狀況）。
/// 7. 一下看這一下看那，每次都很短：[cumulativeWindow] 內累計分心
///    [cumulativeAway] 也提醒（參考 Euro NCAP 的 30 秒內累計 10 秒）。
/// 8. 打瞌睡（一直慢慢眨眼）：[sleepyWindow] 內閉眼比例超過
///    [sleepyRatio] 也算想睡（參考 PERCLOS：每分鐘閉眼的時間比例）。
///
/// 隱私：只收到臉部偵測的數字，不收影像；狀態只在記憶體裡
/// （讀書紀錄只另外記下每分鐘的狀態種類和提醒次數）。
/// 門檻是起始估計，需實際試用後調整。
class StudyWatcher {
  StudyWatcher({
    required this.onAlert,
    this.onLearned,
    this.leftSeatLimit = const Duration(seconds: 30),
    this.lookAroundLimit = const Duration(seconds: 15),
    this.headUpLimit = const Duration(seconds: 20),
    this.awayConfirm = const Duration(seconds: 20),
    this.atScreenLimit = const Duration(seconds: 12),
    this.screenPitch = 22,
    this.screenYaw = 20,
    this.screenLookDownBelow = 0.1,
    this.screenEyeOpen = 0.8,
    this.writingLookDown = 0.25,
    this.writingLookDownLow = 0.1,
    this.writingEyeOpen = 0.6,
    this.sleepyLimit = const Duration(seconds: 10),
    this.headDownLimit = const Duration(minutes: 3),
    this.headDownLimitTracked = const Duration(seconds: 45),
    this.headDownLimitShort = const Duration(seconds: 20),
    this.bottomEdge = 0.85,
    this.eyesVerifyAfter = const Duration(seconds: 5),
    this.eyesGiveUpAfter = const Duration(minutes: 3),
    this.maxYaw = 15,
    this.maxPitchUp = 10,
    this.lookingDownPitch = -15,
    this.eyesDownAt = 0.35,
    this.repeatEvery = const Duration(seconds: 45),
    this.maxRepeats = 2,
    this.backAfter = const Duration(seconds: 3),
    this.quietAfterBack = const Duration(seconds: 90),
    this.cantSeeAfter = const Duration(seconds: 10),
    this.cumulativeAway = const Duration(seconds: 30),
    this.cumulativeWindow = const Duration(seconds: 60),
    this.sleepyWindow = const Duration(seconds: 60),
    this.sleepyRatio = 0.3,
    this.directionWindow = const Duration(minutes: 3),
    this.minDirectionData = const Duration(seconds: 20),
    this.driftCooldown = const Duration(minutes: 3),
    DriftScore? drift,
    DateTime Function()? now,
  }) : drift = drift ?? DriftScore(),
       _now = now ?? DateTime.now;

  /// 「看起來在寫、但說不準」的計分池。
  final DriftScore drift;

  /// 計分池問過一次後，多久內不再問。
  final Duration driftCooldown;
  DateTime? _lastDrift;

  final void Function(StudyAlert alert) onAlert;

  /// 第一次學會孩子寫作業的姿勢時呼叫（畫面上告訴孩子「小幫手記住了」）。
  final VoidCallback? onLearned;

  /// 累積多久看不到人才提醒。
  final Duration leftSeatLimit;

  /// 累積多久頭轉向旁邊才提醒。
  final Duration lookAroundLimit;

  /// 累積多久抬著頭才提醒（思考時會短暫抬頭，所以比轉頭長）。
  final Duration headUpLimit;

  /// 看不到人多久才確定離開座位（計時暫停）。
  final Duration awayConfirm;

  /// 累積多久一直看著平板才提醒。
  final Duration atScreenLimit;

  /// 「看著平板」：頭相對鏡頭的上下、左右角度在這個範圍內
  /// （MediaPipe 的角度是相對「臉到鏡頭的連線」，0 度就是正對鏡頭）。
  final double screenPitch;
  final double screenYaw;

  /// 「看著平板」時眼睛往下看要低於這個值（盯著鏡頭時約 0～0.02）。
  final double screenLookDownBelow;

  /// 頭低著也算「看著平板」時，眼睛要睜得這麼大（看鏡頭時約 1.0）。
  final double screenEyeOpen;

  /// 臉框下緣超過畫面這個比例時消失，算從下面滑出去（低頭寫字）。
  final double bottomEdge;

  /// 累計看到這麼久「眼睛明顯往下看」，才確定這個孩子的眼睛數字讀得到。
  final Duration eyesVerifyAfter;

  /// 看到臉這麼久還沒確定，就當成眼睛數字讀不到，改看頭的角度。
  final Duration eyesGiveUpAfter;

  /// 眼睛往下看超過這個值，算在看紙（MediaPipe；實測寫字時 0.3～0.5）。
  final double writingLookDown;

  /// 眼皮垂下（睜眼 ≤ [writingEyeOpen]）時，往下看超過這個值也算在看紙。
  final double writingLookDownLow;
  final double writingEyeOpen;

  /// 累積多久眼睛閉著才提醒。
  final Duration sleepyLimit;

  /// 低頭後偵測不到臉，多久內仍當作在寫作業。
  final Duration headDownLimit;

  /// 同上，偵測器是 MediaPipe、臉從畫面下緣滑出去時用。
  final Duration headDownLimitTracked;

  /// 同上，偵測器是 MediaPipe、臉不是從下緣出去時用。
  final Duration headDownLimitShort;

  /// 頭左右偏離寫作業的方向幾度算「轉向旁邊」（用最近 1.5 秒的中位數）。
  /// 實測：坐好時約 ±5 度內跳動；轉頭時在 22～52 度之間跳動，
  /// 頭轉到約 50～60 度臉就偵測不到了，所以門檻不能太大。
  final double maxYaw;

  /// 頭比寫作業時抬高幾度算「抬頭」。
  /// 實測：平板放前方時抬頭差約 40 度；放很側邊（側臉）時只差 13～16 度，
  /// 低頭寫字時自然跳動約 5 度以內，所以取 10 度。
  final double maxPitchUp;

  /// 臉消失前頭的上下角度低於這個值，算低頭寫字（ML Kit：負值是低頭）。
  final double lookingDownPitch;

  /// MediaPipe 的「眼睛往下看」高於這個值，眼睛看起來閉著也算在看作業。
  /// 實測低頭寫字約 0.4～0.5；是起始值，之後看測試紀錄調整。
  final double eyesDownAt;

  /// 提醒後還沒回來，隔多久再提醒。
  final Duration repeatEvery;

  /// 最多再提醒幾次（之後安靜等孩子回來，不一直唸）。
  final int maxRepeats;

  /// 回到專心狀態多久才算真的回來（避免一閃而過）。
  final Duration backAfter;

  /// 回來繼續寫之後，多久內不再提醒新的事情。
  /// 誤判時最怕「叫回來 → 回來了 → 又叫回來」一直循環，孩子會覺得被唸。
  final Duration quietAfterBack;

  /// 開始後多久都沒看過臉，就說「看不到你」。
  final Duration cantSeeAfter;

  /// 在 [cumulativeWindow] 內累計分心多久就提醒（短暫但頻繁的分心）。
  final Duration cumulativeAway;
  final Duration cumulativeWindow;

  /// 在 [sleepyWindow] 內閉眼時間超過這個比例算想睡。
  final Duration sleepyWindow;
  final double sleepyRatio;

  /// 用最近多久的頭部方向推算「寫作業的方向」。
  final Duration directionWindow;

  /// 至少要累積多久的資料才開始判斷轉頭、抬頭。
  final Duration minDirectionData;

  final DateTime Function() _now;

  /// 分心時間要在 limit × 這個倍數的時間內累積到 limit 才提醒。
  static const _windowFactor = 1.25;

  /// 穩定朝新方向多久，就當作平板換位置、重新學方向。
  static const _moveAfter = Duration(minutes: 2);

  final List<(DateTime, _State)> _history = [];

  /// 專心時的頭部方向（時間、左右、上下）。
  final List<(DateTime, double, double)> _poses = [];

  /// 一直朝同一個新方向（平板被移動了）的紀錄。
  final List<(DateTime, double, double)> _moved = [];
  DateTime? _lastBaseUpdate;
  double? _baseYaw;
  double? _basePitch;

  /// 最近 1.5 秒（偵測數值會跳動，用中位數）。
  final List<(DateTime, double, double)> _recent = [];
  double? _smoothYaw;
  double? _smoothPitch;

  /// 看得到臉的累計時間，和其中「眼睛明顯往下看」的時間（MediaPipe）。
  /// 有些孩子的眼睛數字讀不到（眼鏡反光、太暗、太遠），一直是 0：
  /// 這時不能靠眼睛判斷，退回看頭的角度。
  Duration _faceTime = Duration.zero;
  Duration _eyesDownTime = Duration.zero;
  DateTime? _lastFaceAt;

  /// 眼睛數字確定可用：看過孩子明顯往下看紙。
  bool get _eyesVerified => _eyesDownTime >= eyesVerifyAfter;

  /// 看臉的時間夠久了，卻一直沒看過眼睛往下看：眼睛數字讀不到。
  bool get _eyesUnreadable => !_eyesVerified && _faceTime >= eyesGiveUpAfter;

  /// 用眼睛判斷（MediaPipe 而且眼睛數字讀得到）。
  bool _useEyes(FaceSample s) => s.lookDown != null && !_eyesUnreadable;

  /// 眼睛數字目前的狀態，給診斷資訊看。
  String get eyeMode => _lastFace?.lookDown == null
      ? '頭的角度'
      : _eyesVerified
      ? '眼睛'
      : _eyesUnreadable
      ? '眼睛讀不到→頭的角度'
      : '眼睛（確認中）';

  /// 最近 1.5 秒「眼睛往下看」的中位數（MediaPipe 才有）。
  final List<(DateTime, double)> _recentDown = [];
  double? _smoothDown;

  FaceSample? _lastFace;
  DateTime? _startedAt;
  bool _everSeen = false;
  bool _cantSeeSaid = false;
  DateTime? _lostAt;
  _State? _lostAs;
  bool _lostAtBottom = false;

  DateTime? _lastAlert;
  DateTime? _lastSample;
  bool _alerted = false;
  DateTime? _quietUntil;
  int _repeats = 0;
  bool _paused = false;
  Duration _focused = Duration.zero;
  Duration _total = Duration.zero;

  /// 本次專心的時間（只在記憶體，結束時顯示給孩子看）。
  Duration get focusedTime => _focused;

  /// 本次偵測的總時間。
  Duration get totalTime => _total;

  _State _current = _State.unknown;

  /// 小幫手此刻的判斷，用柔和的顏色點加 2～4 個字顯示。
  ///
  /// 不用紅色、不寫「不專心」這類責備的字；不確定時顯示中性狀態。
  /// 抬頭可能是在想題目，所以也是中性。
  StudyStatus get status {
    if (_paused) return const StudyStatus('休息中', StatusTone.neutral);
    return switch (_current) {
      _State.focused when _baseYaw == null => const StudyStatus(
        '準備中',
        StatusTone.neutral,
      ),
      _State.focused ||
      _State.headDown => const StudyStatus('寫作業中', StatusTone.good),
      // 抬頭提醒過還沒回來，就不再說「想一想」。
      _State.headUp when _alerted => const StudyStatus('回來寫吧', StatusTone.warm),
      _State.headUp => const StudyStatus('想一想', StatusTone.neutral),
      _State.atScreen => const StudyStatus('在看平板', StatusTone.warm),
      _State.lookingAround => const StudyStatus('回來寫吧', StatusTone.warm),
      _State.leftSeat => const StudyStatus('等你回來', StatusTone.warm),
      _State.sleepy => const StudyStatus('累了嗎？', StatusTone.warm),
      _State.unknown => const StudyStatus('找你中', StatusTone.neutral),
    };
  }

  /// 孩子確定離開座位多久了（看不到人超過 [awayConfirm] 才算）；
  /// 沒離開是 Duration.zero。讀書頁用來暫停計時。
  Duration get awayFor {
    final lost = _lostAt;
    if (_paused || _current != _State.leftSeat || lost == null) {
      return Duration.zero;
    }
    final d = _now().difference(lost);
    return d >= awayConfirm ? d : Duration.zero;
  }

  /// 計分池的狀態，給診斷資訊看，例如「發呆分數 42/60（頭和眼睛都不動）」。
  String get driftText {
    final names = [
      for (final r in DriftScore.rules)
        if (drift.active.contains(r.id))
          '${r.label}${r.perSecond > 0 ? '+' : ''}${r.perSecond.toStringAsFixed(r.perSecond % 1 == 0 ? 0 : 1)}',
    ];
    return '發呆分數 ${drift.score.round()}/${drift.threshold.round()}'
        '${names.isEmpty ? '' : '（${names.join('、')}）'}';
  }

  /// 推算出的寫作業時頭的左右角度；資料還不夠時是 null。
  double? get baseYaw => _baseYaw;

  /// 推算出的寫作業時頭的上下角度；資料還不夠時是 null。
  double? get basePitch => _basePitch;

  void pause() {
    _paused = true;
    _lastSample = null;
  }

  void resume() {
    _paused = false;
    _startedAt = null;
    _everSeen = false;
    _recent.clear();
    _recentDown.clear();
    _smoothDown = null;
    _history.clear();
    _lostAt = null;
    drift.reset();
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
    _current = state;
    _learnDirection(sample, state, now);
    // 計分池只在「看起來在看作業」時計分：明確的分心由下面的規則判斷。
    drift.add(
      sample,
      now,
      step,
      ambiguous:
          state == _State.focused &&
          _useEyes(sample) &&
          _eyesVerified &&
          _writingLike(sample),
    );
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
    final quiet = _quietUntil;
    if (quiet != null && now.isBefore(quiet)) return;
    final lastDrift = _lastDrift;
    if (drift.full &&
        (lastDrift == null || now.difference(lastDrift) >= driftCooldown)) {
      _lastDrift = now;
      drift.reset();
      onAlert(StudyAlert.drifting);
      return;
    }
    // 先看最短的門檻，讓最明確的原因先被說出來。
    for (final (kind, state, limit) in [
      (StudyAlert.sleepy, _State.sleepy, sleepyLimit),
      (StudyAlert.lookingAround, _State.lookingAround, lookAroundLimit),
      (StudyAlert.lookingAround, _State.atScreen, atScreenLimit),
      (StudyAlert.lookingAround, _State.headUp, headUpLimit),
      (StudyAlert.leftSeat, _State.leftSeat, leftSeatLimit),
    ]) {
      if (_timeIn({state}, limit * _windowFactor, now) >= limit) {
        _alert(kind, now);
        return;
      }
    }
    // 轉頭和抬頭交替也算。
    const looking = {_State.lookingAround, _State.headUp, _State.atScreen};
    if (_timeIn(looking, headUpLimit * _windowFactor, now) >= headUpLimit) {
      _alert(StudyAlert.lookingAround, now);
      return;
    }
    // 打瞌睡：一分鐘內閉眼的比例（PERCLOS）。
    if (_spans(sleepyWindow, now) &&
        _timeIn({_State.sleepy}, sleepyWindow, now) >=
            sleepyWindow * sleepyRatio) {
      _alert(StudyAlert.sleepy, now);
      return;
    }
    // 短暫但頻繁（一下轉頭、一下不見）累計也算。
    // 抬頭不算在內：看題目、看課本、想一想都會抬頭，誤判最多；
    // 一直抬著頭仍由上面的 [headUpLimit] 提醒。
    const away = {
      _State.leftSeat,
      _State.lookingAround,
      _State.sleepy,
      _State.atScreen,
    };
    if (_timeIn(away, cumulativeWindow, now) >= cumulativeAway) {
      _alert(StudyAlert.lookingAround, now);
    }
  }

  void _afterAlert(DateTime now) {
    const ok = {_State.focused, _State.headDown};
    // 只看提醒之後的時間：提醒前專心的時間不能算成「回來了」。
    if (now.difference(_lastAlert!) >= backAfter &&
        _timeIn(ok, backAfter, now) >= backAfter * 0.8) {
      _alerted = false;
      _repeats = 0;
      _history.clear();
      drift.reset();
      _quietUntil = now.add(quietAfterBack);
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
    drift.reset();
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
    if (!s.facePresent) {
      _lastFaceAt = null;
      if (!_everSeen) return _State.unknown;
      // 臉不見時，看不見之前頭是什麼方向。
      if (_lostAt == null) {
        _lostAt = now;
        _lostAs = _reasonForLoss();
        final box = _lastFace?.box;
        _lostAtBottom = box != null && box.y + box.h >= bottomEdge;
      }
      // MediaPipe 頭很低也大多追得到臉；實測低頭寫字時臉滑出畫面下緣，
      // 一次 5～20 秒，所以給 [headDownLimitTracked]。
      // 臉不是從下緣出去的（例如鏡頭被轉走），寬限短一點。
      final limit = _lastFace?.lookDown == null
          ? headDownLimit
          : _lostAtBottom
          ? headDownLimitTracked
          : headDownLimitShort;
      if (_lostAs == _State.headDown && now.difference(_lostAt!) > limit) {
        return _State.leftSeat;
      }
      return _lostAs!;
    }
    _lostAt = null;
    _lastFace = s;
    _everSeen = true;
    _smooth(s, now);
    final lastAt = _lastFaceAt;
    if (lastAt != null) {
      var step = now.difference(lastAt);
      if (step > const Duration(seconds: 1)) step = const Duration(seconds: 1);
      _faceTime += step;
      if ((_smoothDown ?? 0) >= writingLookDown) _eyesDownTime += step;
    }
    _lastFaceAt = now;

    // 低頭看作業時眼皮會垂下，看起來像閉眼，不算想睡。
    if (s.eyesClosed &&
        !_lookingDown(s.pitch) &&
        !_eyesDown(s) &&
        !(_useEyes(s) && _writingLike(s))) {
      return _State.sleepy;
    }
    if (_useEyes(s)) return _classifyByEyes(s);
    if (_turnedAway()) return _State.lookingAround;
    if (_headUp()) return _State.headUp;
    return _State.focused;
  }

  /// MediaPipe：以眼睛為主判斷。
  ///
  /// 實測（手機平放桌上、離孩子很近）：看紙和看鏡頭時頭的角度一樣（都約
  /// -40 度），分不出來；眼睛分得很清楚——寫字時眼睛往下看 0.3～0.5、
  /// 眼皮垂下（睜眼 0.3～0.5），盯著鏡頭時往下看 0～0.02、眼睛睜大（1.0）。
  /// 見 docs/design/study_situations.md。
  _State _classifyByEyes(FaceSample s) {
    // 眼睛在看紙：寫字、看課本，就算頭偏向一邊（看旁邊的課本）也算。
    if (_writingLike(s)) return _State.focused;
    if (_atScreen(s)) return _State.atScreen;
    if (_turnedAway()) return _State.lookingAround;
    // 眼睛沒在看紙：抬頭想、發呆、眼睛飄來飄去。先當成「想一想」，太久會提醒。
    // 還沒確定這個孩子的眼睛數字讀得到之前，先看頭的角度，避免一開始就誤判。
    if (!_eyesVerified) return _headUp() ? _State.headUp : _State.focused;
    return _State.headUp;
  }

  /// 眼睛在看紙（MediaPipe）：眼睛往下看，或眼皮垂下而且有一點往下看。
  /// 只看這一刻的樣子，不靠學到的姿勢：孩子一開始沒在寫，也不會被當成寫字姿勢。
  bool _writingLike([FaceSample? s]) {
    final down = _smoothDown;
    if (down == null) return true;
    if (down >= writingLookDown) return true;
    final open = s?.eyeOpen ?? _lastFace?.eyeOpen;
    return open != null && open <= writingEyeOpen && down >= writingLookDownLow;
  }

  void _smooth(FaceSample s, DateTime now) {
    final down = s.lookDown;
    if (down != null) {
      _recentDown.add((now, down));
      final from = now.subtract(const Duration(milliseconds: 1500));
      while (_recentDown.first.$1.isBefore(from)) {
        _recentDown.removeAt(0);
      }
      _smoothDown = _median([for (final (_, d) in _recentDown) d]);
    }
    final yaw = s.yaw;
    final pitch = s.pitch;
    if (yaw == null || pitch == null) return;
    _recent.add((now, yaw, pitch));
    final from = now.subtract(const Duration(milliseconds: 1500));
    while (_recent.first.$1.isBefore(from)) {
      _recent.removeAt(0);
    }
    _smoothYaw = _median([for (final (_, y, _) in _recent) y]);
    _smoothPitch = _median([for (final (_, _, p) in _recent) p]);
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
    if (last.lookDown != null) {
      // MediaPipe：消失前在看紙、頭低著，或臉是從畫面下緣滑出去的，
      // 都是低頭寫字。其他（從上面或旁邊出去、坐正時不見）是離開。
      final pitch = last.pitch;
      final box = last.box;
      final atBottom = box != null && box.y + box.h >= bottomEdge;
      if (atBottom ||
          (pitch != null && pitch < lookingDownPitch) ||
          (_useEyes(last) && _writingLike(last))) {
        return _State.headDown;
      }
      return _State.leftSeat;
    }
    if (_lookingDown(last.pitch)) return _State.headDown;
    return _State.leftSeat;
  }

  /// 是不是低著頭看作業。
  ///
  /// 平板放正前方時，低頭寫字只有約 -7～-15 度，只看固定的
  /// [lookingDownPitch] 會漏掉，眼皮垂下就被當成想睡。所以寫作業的
  /// 姿勢本身是低頭的（學到的角度小於 0）時，頭在這個角度附近或更低，
  /// 也算低頭看作業。
  bool _lookingDown(double? pitch) {
    if (pitch == null) return false;
    if (pitch < lookingDownPitch) return true;
    final base = _basePitch;
    return base != null && base < 0 && pitch <= base + 3;
  }

  /// 眼睛往下看（MediaPipe 才有這個數字）：眼皮垂下是因為在看作業，不是閉眼。
  bool _eyesDown(FaceSample s) => (s.lookDown ?? 0) >= eyesDownAt;

  /// 盯著平板看（MediaPipe 才判斷得出來）：臉正對鏡頭、眼睛沒往下看，
  /// 而且頭比寫字時抬高。寫紙本作業時一直看平板就是沒在寫。
  /// 偶爾瞄一下倒數很正常，所以要累積 [atScreenLimit] 才提醒。
  bool _atScreen(FaceSample s) {
    final down = _smoothDown;
    final yaw = _smoothYaw, pitch = _smoothPitch;
    if (s.lookDown == null || down == null || yaw == null || pitch == null) {
      return false;
    }
    if (down >= screenLookDownBelow) return false;
    // 角度是相對「臉到鏡頭的連線」，0 度就是正對鏡頭，不用學到的姿勢。
    if (yaw.abs() > screenYaw || pitch > screenPitch) return false;
    // 看鏡頭時眼睛是睜大的（實測 0.96～1.0）；寫字時眼皮垂下（0.3～0.5）。
    // 頭正對鏡頭，或頭低著、眼睛往上看鏡頭（手機平放、離得很近時）都算。
    final open = s.eyeOpen;
    return open != null && open >= screenEyeOpen;
  }

  bool _turnedAway() {
    final yaw = _smoothYaw;
    final base = _baseYaw;
    // 還不知道寫作業的方向時，不判斷。
    return yaw != null && base != null && (yaw - base).abs() > maxYaw;
  }

  bool _headUp() {
    final pitch = _smoothPitch;
    final base = _basePitch;
    return pitch != null && base != null && pitch - base > maxPitchUp;
  }

  void _learnDirection(FaceSample s, _State state, DateTime now) {
    final yaw = s.yaw;
    final pitch = s.pitch;
    // MediaPipe：沒在看紙的樣子不拿來學，也不當成「平板被移動」。
    final notWriting = _useEyes(s) && _eyesVerified && !_writingLike(s);
    if (s.facePresent &&
        !s.eyesClosed &&
        yaw != null &&
        pitch != null &&
        !notWriting) {
      if (state == _State.lookingAround ||
          state == _State.headUp ||
          state == _State.atScreen) {
        _watchForMove(yaw, pitch, now);
      } else {
        // 轉頭、抬頭時的角度不拿來學，否則久了基準會被拉過去。
        _poses.add((now, yaw, pitch));
        _moved.clear();
      }
    }
    final oldest = now.subtract(directionWindow);
    while (_poses.isNotEmpty && _poses.first.$1.isBefore(oldest)) {
      _poses.removeAt(0);
    }
    // 每秒更新一次就夠了。
    final last = _lastBaseUpdate;
    if (last != null && now.difference(last) < const Duration(seconds: 1)) {
      return;
    }
    _lastBaseUpdate = now;
    if (_poses.isEmpty || now.difference(_poses.first.$1) < minDirectionData) {
      return; // 資料還不夠：先不判斷轉頭、抬頭。
    }
    final first = _baseYaw == null;
    _baseYaw = _median([for (final (_, y, _) in _poses) y]);
    // 寫作業的標準姿勢是低頭：取偏低頭的那一段（第 25 百分位），
    // 一開始還沒低頭寫字時，基準比較不會被抬頭的角度帶偏。
    _basePitch = _quantile([for (final (_, _, p) in _poses) p], 0.25);
    if (first) {
      onLearned?.call();
      debugPrint(
        '[study] 寫作業的方向 左右=${_baseYaw!.round()}° 上下=${_basePitch!.round()}°',
      );
    }
  }

  /// 平板移位置時，孩子寫作業的方向會穩定地換到新角度；
  /// 東張西望則是到處看，角度分散。
  void _watchForMove(double yaw, double pitch, DateTime now) {
    _moved.add((now, yaw, pitch));
    if (now.difference(_moved.first.$1) < _moveAfter) return;
    final yaws = [for (final (_, y, _) in _moved) y];
    final pitches = [for (final (_, _, p) in _moved) p];
    if (_spread(yaws) <= 10 && _spread(pitches) <= 10) {
      debugPrint('[study] 平板換位置，重新學方向');
      _poses
        ..clear()
        ..addAll(_moved);
      _baseYaw = _median(yaws);
      _basePitch = _median(pitches);
    }
    _moved.clear();
  }

  static double _quantile(List<double> values, double q) {
    final sorted = [...values]..sort();
    return sorted[(sorted.length * q).floor().clamp(0, sorted.length - 1)];
  }

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    return sorted[sorted.length ~/ 2];
  }

  /// 四分位距：中間一半的數值分散多少。
  static double _spread(List<double> values) {
    final sorted = [...values]..sort();
    return sorted[sorted.length * 3 ~/ 4] - sorted[sorted.length ~/ 4];
  }
}

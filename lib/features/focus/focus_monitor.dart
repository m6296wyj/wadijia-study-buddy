import 'dart:async';

/// 跳出「需要幫忙嗎？」的原因。
enum FocusNudge {
  /// 停在同一題太久沒操作。
  idle,

  /// 離開 app 一段時間後回來。
  cameBack,

  /// 連續很快作答又答錯（可能在亂按）。
  rushing,

  /// 連續答錯（可能卡關）。
  struggling,

  /// 鏡頭：一段時間沒看螢幕（臉不在或頭轉開），也沒碰螢幕。
  lookingAway,

  /// 鏡頭：眼睛閉上一段時間（可能累了）。
  sleepy,
}

/// 判斷孩子是不是需要幫忙。
///
/// 隱私原則：不存檔、不上傳。鏡頭畫面只在手機上即時分析，
/// 這裡只收到「有沒有在看螢幕、眼睛是否閉著」兩個結果，不收影像。
/// 所有數字只存在這個物件的記憶體裡，頁面關掉就消失。
///
/// 門檻值是起始估計，沒有兒童研究可依據，需實際試用後調整。
class FocusMonitor {
  FocusMonitor({
    required this.onNudge,
    this.minIdle = const Duration(seconds: 30),
    this.idleFactor = 3,
    this.awayThreshold = const Duration(minutes: 1),
    this.rushThreshold = const Duration(milliseconds: 1500),
    this.streakToNudge = 3,
    this.cooldown = const Duration(minutes: 2),
    this.lookAwayLimit = const Duration(seconds: 10),
    this.eyesClosedLimit = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(FocusNudge nudge) onNudge;

  /// 最少等多久沒操作才提醒。
  final Duration minIdle;

  /// 等待時間至少是「這次平均作答時間」的幾倍，讓答得慢的孩子不被打擾。
  final int idleFactor;

  /// 離開 app 超過多久，回來時才說「歡迎回來」。
  final Duration awayThreshold;

  /// 比這更快作答且答錯，算一次「亂按」。
  final Duration rushThreshold;

  /// 連續幾次亂按或答錯才提醒。
  final int streakToNudge;

  /// 兩次提醒之間至少間隔多久。
  final Duration cooldown;

  /// 沒看螢幕、也沒碰螢幕多久才提醒。孩子思考時移開視線是正常的，所以不能太短。
  final Duration lookAwayLimit;

  /// 眼睛閉上多久才問要不要休息。
  final Duration eyesClosedLimit;

  final DateTime Function() _now;
  DateTime? _lastInteraction;
  DateTime? _notLookingSince;
  DateTime? _eyesClosedSince;

  Timer? _idleTimer;
  DateTime? _taskStart;
  DateTime? _awaySince;
  DateTime? _lastNudge;
  bool _paused = false;
  int _thinkMultiplier = 1;
  int _rushStreak = 0;
  int _wrongStreak = 0;
  Duration _totalAnswerTime = Duration.zero;
  int _answerCount = 0;

  /// 目前要等多久沒操作才提醒。
  Duration get idleLimit {
    var limit = minIdle;
    if (_answerCount > 0) {
      final scaled = (_totalAnswerTime ~/ _answerCount) * idleFactor;
      if (scaled > limit) limit = scaled;
    }
    return limit * _thinkMultiplier;
  }

  /// 開始一題（或一段活動）。
  void startTask() {
    _taskStart = _now();
    _thinkMultiplier = 1;
    _clearFace();
    _restartIdleTimer();
  }

  /// 孩子碰了螢幕或打了字。
  void recordInteraction() {
    _lastInteraction = _now();
    _restartIdleTimer();
  }

  /// 鏡頭的即時判斷結果（每秒數次）。
  void recordFace({required bool lookingAtScreen, required bool eyesClosed}) {
    if (_paused || _awaySince != null || _taskStart == null) return;
    final now = _now();
    _notLookingSince = lookingAtScreen ? null : (_notLookingSince ?? now);
    _eyesClosedSince = eyesClosed ? (_eyesClosedSince ?? now) : null;

    final since = _notLookingSince;
    if (since != null) {
      // 有碰螢幕就代表還在操作，從最後一次碰螢幕開始算。
      final touch = _lastInteraction;
      final from = (touch != null && touch.isAfter(since)) ? touch : since;
      if (now.difference(from) >= lookAwayLimit * _thinkMultiplier) {
        _clearFace();
        _nudge(FocusNudge.lookingAway);
        return;
      }
    }
    final closed = _eyesClosedSince;
    if (closed != null && now.difference(closed) >= eyesClosedLimit) {
      _clearFace();
      _nudge(FocusNudge.sleepy);
    }
  }

  void _clearFace() {
    _notLookingSince = null;
    _eyesClosedSince = null;
  }

  /// 孩子作答了。
  void recordAnswer({required bool correct}) {
    final start = _taskStart;
    if (start != null) {
      final took = _now().difference(start);
      _totalAnswerTime += took;
      _answerCount++;
      _rushStreak = (!correct && took < rushThreshold) ? _rushStreak + 1 : 0;
    }
    _wrongStreak = correct ? 0 : _wrongStreak + 1;
    _idleTimer?.cancel();

    if (_rushStreak >= streakToNudge) {
      _rushStreak = 0;
      _wrongStreak = 0;
      _nudge(FocusNudge.rushing);
    } else if (_wrongStreak >= streakToNudge) {
      _wrongStreak = 0;
      _nudge(FocusNudge.struggling);
    }
  }

  /// 孩子按了「我還在想」：這題的等待時間加倍。
  void stillThinking() {
    _thinkMultiplier *= 2;
    _restartIdleTimer();
  }

  /// 暫停偵測（顯示提醒、休息、聽故事、等 AI 回答時）。
  void pause() {
    _paused = true;
    _clearFace();
    _idleTimer?.cancel();
  }

  void resume() {
    _paused = false;
    _restartIdleTimer();
  }

  /// App 切到背景。
  void appPaused() {
    _awaySince ??= _now();
    _clearFace();
    _idleTimer?.cancel();
  }

  /// App 回到前景。
  void appResumed() {
    final since = _awaySince;
    _awaySince = null;
    if (since != null && _now().difference(since) >= awayThreshold) {
      _nudge(FocusNudge.cameBack, ignoreCooldown: true);
    } else {
      _restartIdleTimer();
    }
  }

  void dispose() => _idleTimer?.cancel();

  void _restartIdleTimer() {
    _idleTimer?.cancel();
    if (_paused || _awaySince != null || _taskStart == null) return;
    _idleTimer = Timer(idleLimit, () => _nudge(FocusNudge.idle));
  }

  void _nudge(FocusNudge nudge, {bool ignoreCooldown = false}) {
    if (_paused) return;
    final now = _now();
    final last = _lastNudge;
    if (!ignoreCooldown && last != null && now.difference(last) < cooldown) {
      _restartIdleTimer();
      return;
    }
    _lastNudge = now;
    _idleTimer?.cancel();
    onNudge(nudge);
  }
}

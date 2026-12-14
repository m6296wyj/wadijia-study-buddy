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
}

/// 孩子寫紙本作業時，用鏡頭判斷是否分心。孩子不碰平板，所以只看鏡頭。
///
/// 寫字時孩子會低頭，所以「低頭」不算分心，只看：
/// 人不在、頭轉向旁邊、眼睛閉著。
///
/// 「頭轉向旁邊」以孩子坐好時的方向為準，不是以鏡頭為準：平板常放在
/// 孩子的左邊或右邊，孩子看前方作業時，從鏡頭看頭本來就是轉的。
/// 開始後先用前幾秒（[calibrateFor]）記下孩子平常的方向，之後看偏離多少。
///
/// 隱私：只收到臉部偵測的數字，不收影像；所有狀態只在記憶體裡。
/// 門檻是起始估計，需實際試用後調整。
class StudyWatcher {
  StudyWatcher({
    required this.onAlert,
    this.leftSeatLimit = const Duration(seconds: 30),
    this.lookAroundLimit = const Duration(seconds: 15),
    this.sleepyLimit = const Duration(seconds: 10),
    this.maxYaw = 40,
    this.repeatEvery = const Duration(seconds: 45),
    this.maxRepeats = 2,
    this.backAfter = const Duration(seconds: 3),
    this.calibrateFor = const Duration(seconds: 5),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(StudyAlert alert) onAlert;

  /// 看不到人多久才提醒。低頭寫字時偶爾會偵測不到臉，所以設長一點。
  final Duration leftSeatLimit;

  /// 頭轉向旁邊多久才提醒。
  final Duration lookAroundLimit;

  /// 眼睛閉著多久才提醒。
  final Duration sleepyLimit;

  /// 頭左右轉超過幾度算「轉向旁邊」（相對孩子坐好時的方向）。
  final double maxYaw;

  /// 開始後用多久的畫面記下孩子平常的頭部方向。
  final Duration calibrateFor;

  /// 提醒後還沒回來，隔多久再提醒。
  final Duration repeatEvery;

  /// 最多再提醒幾次（之後安靜等孩子回來，不一直唸）。
  final int maxRepeats;

  /// 回到專心狀態多久才算真的回來（避免一閃而過）。
  final Duration backAfter;

  final DateTime Function() _now;

  DateTime? _offSince;
  DateTime? _onSince;
  DateTime? _lastAlert;
  DateTime? _lastSample;
  bool _alerted = false;
  int _repeats = 0;
  bool _paused = false;
  final List<double> _calibration = [];
  Duration _calibrated = Duration.zero;
  double? _baseYaw;
  Duration _focused = Duration.zero;
  Duration _total = Duration.zero;

  /// 本次專心的時間（只在記憶體，結束時顯示給孩子看）。
  Duration get focusedTime => _focused;

  /// 本次偵測的總時間。
  Duration get totalTime => _total;

  /// 孩子坐好時頭的左右方向（度）；還在記錄時是 null。
  double? get baseYaw => _baseYaw;

  /// 重新記錄孩子坐好時的方向（例如移動了平板）。
  void recalibrate() {
    _baseYaw = null;
    _calibration.clear();
    _calibrated = Duration.zero;
  }

  void pause() {
    _paused = true;
    _lastSample = null;
  }

  void resume() {
    _paused = false;
    _offSince = null;
    _onSince = null;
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
    _learnDirection(sample, step);

    final kind = _classify(sample);
    if (kind == null) {
      _focused += step;
      _offSince = null;
      _onSince ??= now;
      if (_alerted && now.difference(_onSince!) >= backAfter) {
        _alerted = false;
        _repeats = 0;
        onAlert(StudyAlert.welcomeBack);
      }
      return;
    }

    _onSince = null;
    _offSince ??= now;
    final offFor = now.difference(_offSince!);
    if (!_alerted) {
      if (offFor >= _limitFor(kind)) {
        _alerted = true;
        _lastAlert = now;
        onAlert(kind);
      }
    } else if (_repeats < maxRepeats &&
        now.difference(_lastAlert!) >= repeatEvery) {
      _repeats++;
      _lastAlert = now;
      onAlert(StudyAlert.stillAway);
    }
  }

  void _learnDirection(FaceSample s, Duration step) {
    if (_baseYaw != null) return;
    final yaw = s.yaw;
    if (!s.facePresent || s.eyesClosed || yaw == null) return;
    _calibration.add(yaw);
    _calibrated += step;
    if (_calibrated >= calibrateFor) {
      final sorted = [..._calibration]..sort();
      _baseYaw = sorted[sorted.length ~/ 2];
    }
  }

  /// null = 專心中。
  StudyAlert? _classify(FaceSample s) {
    if (!s.facePresent) return StudyAlert.leftSeat;
    if (s.eyesClosed) return StudyAlert.sleepy;
    final yaw = s.yaw;
    final base = _baseYaw;
    // 還在記錄方向時不判斷東張西望。
    if (yaw != null && base != null && (yaw - base).abs() > maxYaw) {
      return StudyAlert.lookingAround;
    }
    return null;
  }

  Duration _limitFor(StudyAlert kind) => switch (kind) {
    StudyAlert.leftSeat => leftSeatLimit,
    StudyAlert.lookingAround => lookAroundLimit,
    StudyAlert.sleepy => sleepyLimit,
    _ => leftSeatLimit,
  };
}

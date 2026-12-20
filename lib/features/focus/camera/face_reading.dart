/// 一張畫面的臉部偵測原始數值（只有數字，沒有影像）。
class FaceSample {
  const FaceSample({
    required this.facePresent,
    this.yaw,
    this.pitch,
    this.leftEyeOpen,
    this.rightEyeOpen,
    this.lookDown,
    this.lookSide,
    this.jawOpen,
    this.box,
  });

  const FaceSample.none() : this(facePresent: false);

  final bool facePresent;

  /// 頭左右轉的角度（度）。
  final double? yaw;

  /// 頭上下的角度（度）。
  final double? pitch;

  /// 眼睛睜開的機率 0～1。
  final double? leftEyeOpen;
  final double? rightEyeOpen;

  /// 眼睛往下看的程度 0～1（只有 MediaPipe 有；ML Kit 是 null）。
  /// 低頭寫字時眼皮會垂下，眼睛「睜開程度」變小，靠這個分辨是往下看還是閉眼。
  final double? lookDown;

  /// 眼睛往左右看的程度，-1～1（只有 MediaPipe 有）。正負只代表方向，
  /// 用來看「眼睛有沒有在動」（讀書時一行一行掃）和「頭不動、眼睛偷瞄旁邊」。
  final double? lookSide;

  /// 嘴巴張開的程度 0～1（只有 MediaPipe 有）：打哈欠、講話。
  final double? jawOpen;

  /// 臉在畫面裡的位置和大小，以畫面寬高為 1 的比例（左、上、寬、高）。
  /// 用來判斷離太遠、太近、偏到邊邊；也寫進測試紀錄。
  final ({double x, double y, double w, double h})? box;

  /// 兩眼睜開程度的平均（0～1）；沒有數字時是 null。
  double? get eyeOpen {
    final l = leftEyeOpen, r = rightEyeOpen;
    if (l == null && r == null) return null;
    if (l == null) return r;
    if (r == null) return l;
    return (l + r) / 2;
  }

  bool get eyesClosed =>
      facePresent &&
      leftEyeOpen != null &&
      rightEyeOpen != null &&
      leftEyeOpen! < 0.2 &&
      rightEyeOpen! < 0.2;
}

/// 一張畫面的判斷結果。
class FaceReading {
  const FaceReading({required this.lookingAtScreen, required this.eyesClosed});

  final bool lookingAtScreen;
  final bool eyesClosed;
}

/// 把臉部偵測的數值轉成「有沒有在看螢幕、眼睛是否閉著」。
///
/// 只看頭的角度，不是精準的視線追蹤；角度門檻是起始估計，需實測調整。
/// 平板平放在桌上時孩子會低頭，所以上下角度放寬一些。
FaceReading classifyFace({
  required bool facePresent,
  double? yaw,
  double? pitch,
  double? leftEyeOpen,
  double? rightEyeOpen,
  double maxYaw = 35,
  double maxPitch = 30,
  double closedBelow = 0.2,
}) {
  if (!facePresent) {
    return const FaceReading(lookingAtScreen: false, eyesClosed: false);
  }
  final turned =
      (yaw != null && yaw.abs() > maxYaw) ||
      (pitch != null && pitch.abs() > maxPitch);
  final eyesClosed =
      leftEyeOpen != null &&
      rightEyeOpen != null &&
      leftEyeOpen < closedBelow &&
      rightEyeOpen < closedBelow;
  return FaceReading(lookingAtScreen: !turned, eyesClosed: eyesClosed);
}

FaceReading classifySample(FaceSample s) => classifyFace(
  facePresent: s.facePresent,
  yaw: s.yaw,
  pitch: s.pitch,
  leftEyeOpen: s.leftEyeOpen,
  rightEyeOpen: s.rightEyeOpen,
);

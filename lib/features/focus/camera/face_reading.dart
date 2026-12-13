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

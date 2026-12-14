import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

/// 實驗：一張畫面裡手腕的位置（只有數字，沒有影像）。
/// 位置是相對畫面大小的比例（0～1），不同解析度可以比較。
class HandSample {
  const HandSample({this.left, this.right});

  const HandSample.none() : left = null, right = null;

  factory HandSample.fromPoses(List<Pose> poses, int width, int height) {
    if (poses.isEmpty) return const HandSample.none();
    final marks = poses.first.landmarks;
    (double, double)? wrist(PoseLandmarkType type) {
      final m = marks[type];
      if (m == null || m.likelihood < 0.5) return null;
      return (m.x / width, m.y / height);
    }

    return HandSample(
      left: wrist(PoseLandmarkType.leftWrist),
      right: wrist(PoseLandmarkType.rightWrist),
    );
  }

  final (double, double)? left;
  final (double, double)? right;

  bool get visible => left != null || right != null;
}

/// 看最近幾秒手腕有沒有在小幅移動（寫字時手會一直小幅移動）。
class HandMotion {
  final List<(DateTime, double, double)> _points = [];

  void add(HandSample s, DateTime now) {
    // 看得到哪隻手就用哪隻；兩隻都看得到時用比較低的（通常是在桌上寫字的手）。
    final l = s.left, r = s.right;
    final p = (l != null && r != null) ? (l.$2 > r.$2 ? l : r) : (l ?? r);
    if (p != null) {
      _points.add((now, p.$1, p.$2));
    }
    final from = now.subtract(const Duration(seconds: 3));
    while (_points.isNotEmpty && _points.first.$1.isBefore(from)) {
      _points.removeAt(0);
    }
  }

  /// 最近 3 秒看得到手嗎。
  bool get handVisible => _points.isNotEmpty;

  /// 手腕平均每次移動多少（畫面比例）。寫字約是小幅、持續的移動。
  double get movement {
    if (_points.length < 3) return 0;
    var sum = 0.0;
    for (var i = 1; i < _points.length; i++) {
      final dx = _points[i].$2 - _points[i - 1].$2;
      final dy = _points[i].$3 - _points[i - 1].$3;
      sum += dx.abs() + dy.abs();
    }
    return sum / (_points.length - 1);
  }

  String get label {
    if (!handVisible) return '✋ 看不到手';
    final m = movement;
    if (m > 0.08) return '✋ 手大動作';
    if (m > 0.005) return '✍️ 手在小幅移動（可能在寫字）';
    return '✋ 手沒在動';
  }
}

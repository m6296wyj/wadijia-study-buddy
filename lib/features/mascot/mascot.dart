import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 小豆芽的各種動作。圖檔在 assets/images/mascot/。
enum MascotPose {
  peek,
  wave,
  writing,
  thinking,
  rest,
  waiting,
  sleepy,
  cheer,
  thumbsUp,
  leaves,
  flower;

  String get asset =>
      'assets/images/mascot/${switch (this) {
        MascotPose.thumbsUp => 'thumbsup',
        _ => name,
      }}.png';
}

/// 讀書中的狀態文字對應到小豆芽的動作。
MascotPose poseForStatus(String label) => switch (label) {
  '寫作業中' => MascotPose.writing,
  '想一想' => MascotPose.thinking,
  '休息中' => MascotPose.rest,
  '回來寫吧' || '等你回來' => MascotPose.waiting,
  '累了嗎？' => MascotPose.sleepy,
  _ => MascotPose.peek,
};

/// 小豆芽長大的階段：寫完的次數越多，豆芽長得越大。
enum GrowthStage { sprout, leaves, flower }

class Growth {
  static const leavesAt = 5;
  static const flowerAt = 20;
  static const _key = 'mascot.finishedCount';

  static GrowthStage stageFor(int count) => count >= flowerAt
      ? GrowthStage.flower
      : count >= leavesAt
      ? GrowthStage.leaves
      : GrowthStage.sprout;

  /// 首頁打招呼用的樣子。
  static MascotPose homePose(GrowthStage stage) => switch (stage) {
    GrowthStage.sprout => MascotPose.wave,
    GrowthStage.leaves => MascotPose.leaves,
    GrowthStage.flower => MascotPose.flower,
  };

  /// 只存「寫完幾次」這一個數字，不存時間、內容或任何影像。
  static Future<int> count() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_key) ?? 0;
  }

  /// 寫完一次就加一，回傳新的次數。
  static Future<int> addOne() async {
    final prefs = await SharedPreferences.getInstance();
    final next = (prefs.getInt(_key) ?? 0) + 1;
    await prefs.setInt(_key, next);
    return next;
  }
}

/// 顯示小豆芽。換動作時直接換圖，不做動畫。
class Mascot extends StatelessWidget {
  const Mascot(this.pose, {super.key, this.height = 160});

  final MascotPose pose;
  final double height;

  @override
  Widget build(BuildContext context) => Image.asset(
    pose.asset,
    height: height,
    gaplessPlayback: true,
    semanticLabel: '小豆芽',
  );
}

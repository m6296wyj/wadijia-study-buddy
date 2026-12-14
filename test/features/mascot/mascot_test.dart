import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/mascot/mascot.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('every pose has an image file', () {
    for (final pose in MascotPose.values) {
      expect(File(pose.asset).existsSync(), isTrue, reason: pose.asset);
    }
  });

  test('study status labels map to matching poses', () {
    expect(poseForStatus('寫作業中'), MascotPose.writing);
    expect(poseForStatus('想一想'), MascotPose.thinking);
    expect(poseForStatus('休息中'), MascotPose.rest);
    expect(poseForStatus('回來寫吧'), MascotPose.waiting);
    expect(poseForStatus('等你回來'), MascotPose.waiting);
    expect(poseForStatus('累了嗎？'), MascotPose.sleepy);
    expect(poseForStatus('準備中'), MascotPose.peek);
    expect(poseForStatus('找你中'), MascotPose.peek);
  });

  test('sprout grows with finished sessions', () {
    expect(Growth.stageFor(0), GrowthStage.sprout);
    expect(Growth.stageFor(Growth.leavesAt - 1), GrowthStage.sprout);
    expect(Growth.stageFor(Growth.leavesAt), GrowthStage.leaves);
    expect(Growth.stageFor(Growth.flowerAt), GrowthStage.flower);
  });

  test('finished count only stores a number', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await Growth.count(), 0);
    expect(await Growth.addOne(), 1);
    expect(await Growth.addOne(), 2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'mascot.finishedCount'});
  });
}

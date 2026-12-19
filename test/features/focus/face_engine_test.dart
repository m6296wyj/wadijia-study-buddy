import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/focus/camera/face_engine.dart';

/// 繞 x 軸轉 [pitchDeg]、繞 y 軸轉 [yawDeg] 的 4×4 欄優先矩陣。
List<double> rotation({
  double pitchDeg = 0,
  double yawDeg = 0,
  double rollDeg = 0,
}) {
  final p = pitchDeg * math.pi / 180, y = yawDeg * math.pi / 180;
  // R = Ry * Rx
  var r = [
    [math.cos(y), math.sin(y) * math.sin(p), math.sin(y) * math.cos(p)],
    [0.0, math.cos(p), -math.sin(p)],
    [-math.sin(y), math.cos(y) * math.sin(p), math.cos(y) * math.cos(p)],
  ];
  if (rollDeg != 0) {
    final z = rollDeg * math.pi / 180;
    final rz = [
      [math.cos(z), -math.sin(z), 0.0],
      [math.sin(z), math.cos(z), 0.0],
      [0.0, 0.0, 1.0],
    ];
    r = [
      for (var i = 0; i < 3; i++)
        [
          for (var j = 0; j < 3; j++)
            rz[i][0] * r[0][j] + rz[i][1] * r[1][j] + rz[i][2] * r[2][j],
        ],
    ];
  }
  final m = List<double>.filled(16, 0);
  for (var row = 0; row < 3; row++) {
    for (var col = 0; col < 3; col++) {
      m[col * 4 + row] = r[row][col];
    }
  }
  m[15] = 1;
  return m;
}

void main() {
  const face = [Offset(0.3, 0.2), Offset(0.6, 0.7)];

  test('沒轉頭時角度是 0', () {
    final s = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(),
    );
    expect(s.yaw, closeTo(0, 0.01));
    expect(s.pitch, closeTo(0, 0.01));
  });

  test('左右轉頭的角度讀得出來', () {
    final s = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(yawDeg: 30),
    );
    expect(s.yaw!.abs(), closeTo(30, 0.5));
    expect(s.pitch, closeTo(0, 0.5));
  });

  test('上下角度與 ML Kit 同一個方向（往一邊轉 25 度就是 ±25）', () {
    final a = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(pitchDeg: 25),
    );
    final b = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(pitchDeg: -25),
    );
    expect(a.pitch!.abs(), closeTo(25, 0.5));
    expect(b.pitch, closeTo(-a.pitch!, 0.01));
  });

  test('閉眼數值換成睜眼程度，往下看取兩眼平均，框是臉的範圍', () {
    final s = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {
        'eyeBlinkLeft': 0.9,
        'eyeBlinkRight': 0.7,
        'eyeLookDownLeft': 0.4,
        'eyeLookDownRight': 0.6,
      },
    );
    expect(s.facePresent, isTrue);
    expect(s.leftEyeOpen, closeTo(0.1, 1e-9));
    expect(s.rightEyeOpen, closeTo(0.3, 1e-9));
    expect(s.lookDown, closeTo(0.5, 1e-9));
    expect(s.box!.x, closeTo(0.3, 1e-9));
    expect(s.box!.h, closeTo(0.5, 1e-9));
    expect(s.yaw, isNull);
  });

  test('臉躺著（畫面方向轉錯）當成沒看到臉，頭稍微歪還是算', () {
    final lying = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(rollDeg: 80),
    );
    final tilted = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: rotation(rollDeg: 20, pitchDeg: -20),
    );
    expect(lying.facePresent, isFalse);
    expect(tilted.facePresent, isTrue);
  });
}

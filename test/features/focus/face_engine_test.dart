import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/focus/camera/face_engine.dart';
import 'package:kids_ai_learn/features/focus/camera/face_reading.dart';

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

  group('完整 478 點（像素）', () {
    // 640×480 的畫面，臉在中間。只放用得到的點，其他點放在臉框內。
    List<Offset> mesh({required double lidGap}) {
      final pts = List<Offset>.filled(478, const Offset(0.5, 0.5));
      pts[0] = const Offset(0.4, 0.3);
      pts[1] = const Offset(0.6, 0.7);
      Offset p(double x, double y) => Offset(x / 640, y / 480);
      pts[33] = p(280, 200); // 兩眼外眼角相距 80 像素
      pts[263] = p(360, 200);
      for (final (center, top, bottom) in [(468, 159, 145), (473, 386, 374)]) {
        final cx = center == 468 ? 295.0 : 345.0;
        pts[center] = p(cx, 200);
        // 黑眼珠半徑 6 像素 → 直徑 12。
        pts[center + 1] = p(cx + 6, 200);
        pts[center + 2] = p(cx, 194);
        pts[center + 3] = p(cx - 6, 200);
        pts[center + 4] = p(cx, 206);
        pts[top] = p(cx, 200 - lidGap / 2);
        pts[bottom] = p(cx, 200 + lidGap / 2);
      }
      return pts;
    }

    FaceSample read(double lidGap, double blink, {double down = 0}) =>
        sampleFromMediaPipe(
          landmarks: mesh(lidGap: lidGap),
          blendshapes: {
            'eyeBlinkLeft': blink,
            'eyeBlinkRight': blink,
            'eyeLookDownLeft': down,
            'eyeLookDownRight': down,
          },
          frameWidth: 640,
          frameHeight: 480,
        );

    test('眼皮張開（距離 ≈ 黑眼珠直徑）是睜眼', () {
      expect(read(11, 0.05).eyesClosed, isFalse);
    });

    test('眼皮幾乎碰在一起、eyeBlink 也高，才算閉眼', () {
      expect(read(1.5, 0.9).eyesClosed, isTrue);
    });

    test('低頭看紙：眼皮垂一半、eyeBlink 0.5，不算閉眼', () {
      expect(read(5, 0.5, down: 0.5).eyesClosed, isFalse);
    });

    test('眼皮很近但 eyeBlink 低，不算閉眼（兩個訊號都要同意）', () {
      expect(read(1.5, 0.3).eyesClosed, isFalse);
    });

    test('臉太小（兩眼距離不到門檻）當成沒看到臉', () {
      final pts = mesh(lidGap: 11);
      pts[263] = Offset(pts[33].dx + 10 / 640, pts[33].dy);
      final s = sampleFromMediaPipe(
        landmarks: pts,
        blendshapes: const {},
        frameWidth: 640,
        frameHeight: 480,
      );
      expect(s.facePresent, isFalse);
    });
  });

  test('相對「臉到鏡頭的連線」算角度：臉在畫面上方、正對鏡頭時是 0 度', () {
    // 臉在鏡頭上方 15 公分、前方 45 公分，鼻子正對鏡頭。
    const tx = 0.0, ty = 15.0, tz = -45.0;
    final n = math.sqrt(tx * tx + ty * ty + tz * tz);
    final fx = -tx / n, fy = -ty / n, fz = -tz / n;
    // 第三欄 = 鼻子方向；第二欄 = 與它垂直的上方向；第一欄 = 叉積。
    final ux = 0.0, uy = fz, uz = -fy;
    final rx = uy * fz - uz * fy,
        ry = uz * fx - ux * fz,
        rz = ux * fy - uy * fx;
    final m = <double>[
      rx,
      ry,
      rz,
      0,
      ux,
      uy,
      uz,
      0,
      fx,
      fy,
      fz,
      0,
      tx,
      ty,
      tz,
      1,
    ];
    final s = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: m,
    );
    expect(s.pitch, closeTo(0, 0.5));
    expect(s.yaw, closeTo(0, 0.5));
  });

  test('距離不合理（10 公分內）當成假的臉', () {
    final m = rotation();
    m[14] = -8;
    m[13] = 0;
    final s = sampleFromMediaPipe(
      landmarks: face,
      blendshapes: const {},
      matrix: m,
    );
    expect(s.facePresent, isFalse);
  });
}

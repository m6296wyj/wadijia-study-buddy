import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart'
    as mlkit;
import 'package:mediapipe_vision/mediapipe_vision.dart';

import 'face_reading.dart';

/// 把一張相機畫面變成 [FaceSample] 的偵測器。
///
/// 預設用 MediaPipe Face Landmarker：頭很低時也抓得到臉，而且「眼睛往下看」
/// 和「閉眼」是分開的兩個數字，低頭寫字比較不會被當成想睡。
/// MediaPipe 開不起來（裝置不支援等）時退回 ML Kit。
abstract class FaceEngine {
  /// 'mediapipe' 或 'mlkit'，寫進測試紀錄、診斷畫面。
  String get name;

  /// [rotationDegrees]：畫面要順時針轉幾度才是臉朝上。
  Future<FaceSample> analyse(CameraImage image, int rotationDegrees);

  Future<void> close();

  static Future<FaceEngine> create() async {
    try {
      return await MediaPipeFaceEngine.create();
    } catch (e) {
      if (kDebugMode) debugPrint('[face] MediaPipe 無法啟動，改用 ML Kit：$e');
      return MlKitFaceEngine();
    }
  }
}

/// MediaPipe Face Landmarker（CPU，video 模式，一次一張）。
class MediaPipeFaceEngine implements FaceEngine {
  MediaPipeFaceEngine._(this._task);

  final FaceLandmarker _task;
  final _clock = Stopwatch()..start();
  var _lastStamp = -1;

  static Future<MediaPipeFaceEngine> create() async {
    final task = await FaceLandmarker.create(
      FaceLandmarkerOptions(
        model: VisionModels.faceLandmarker,
        runningMode: RunningMode.video,
        numFaces: 1,
        outputFaceBlendshapes: true,
        outputFacialTransformationMatrixes: true,
      ),
    );
    return MediaPipeFaceEngine._(task);
  }

  @override
  String get name => 'mediapipe';

  @override
  Future<FaceSample> analyse(CameraImage image, int rotationDegrees) async {
    final frame = uprightRgb(image, rotationDegrees);
    if (frame == null) return const FaceSample.none();
    // 時間戳必須一直變大。
    final now = _clock.elapsedMilliseconds;
    _lastStamp = now > _lastStamp ? now : _lastStamp + 1;
    final result = await _task.detectForVideo(
      VisionImage.fromPixels(
        pixels: frame.rgb,
        width: frame.width,
        height: frame.height,
        format: VisionPixelFormat.rgb,
      ),
      timestampMilliseconds: _lastStamp,
    );
    if (result.faceLandmarks.isEmpty) return const FaceSample.none();
    return sampleFromMediaPipe(
      landmarks: [
        for (final p in result.faceLandmarks.first) Offset(p.x, p.y),
      ],
      blendshapes: {
        if (result.faceBlendshapes.isNotEmpty)
          for (final c in result.faceBlendshapes.first)
            if (c.categoryName != null) c.categoryName!: c.score,
      },
      matrix: result.facialTransformationMatrixes.isEmpty
          ? null
          : result.facialTransformationMatrixes.first.data,
    );
  }

  @override
  Future<void> close() => _task.dispose();
}

/// 把 MediaPipe 的結果換成跟 ML Kit 一樣意思的數字：
/// - pitch：負的是低頭、正的是抬頭（度）
/// - yaw：左右轉頭（度）
/// - 眼睛睜開程度 = 1 − eyeBlink
/// - lookDown：眼睛往下看（0～1）
/// 臉歪超過這個角度就當成畫面方向錯了。
const maxRoll = 55.0;

@visibleForTesting
FaceSample sampleFromMediaPipe({
  required List<Offset> landmarks,
  required Map<String, double> blendshapes,
  List<double>? matrix,
}) {
  double? yaw, pitch;
  if (matrix != null && matrix.length == 16) {
    // 4×4 欄優先：(row, col) = data[col * 4 + row]。
    final r20 = matrix[2], r21 = matrix[6], r22 = matrix[10];
    const deg = 180 / math.pi;
    // 臉歪了 55 度以上：通常是畫面方向轉錯（臉躺著也偵測得到），
    // 這時頭的上下、左右會對調。當成沒看到臉，讓鏡頭那邊換方向再試。
    final roll = math.atan2(matrix[1], matrix[0]) * deg;
    if (roll.abs() > maxRoll) return const FaceSample.none();
    pitch = -math.atan2(r21, r22) * deg;
    yaw = math.atan2(-r20, math.sqrt(r21 * r21 + r22 * r22)) * deg;
  }
  double? open(String name) {
    final v = blendshapes[name];
    return v == null ? null : (1 - v).clamp(0.0, 1.0);
  }

  final downL = blendshapes['eyeLookDownLeft'];
  final downR = blendshapes['eyeLookDownRight'];
  var minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0;
  for (final p in landmarks) {
    minX = math.min(minX, p.dx);
    minY = math.min(minY, p.dy);
    maxX = math.max(maxX, p.dx);
    maxY = math.max(maxY, p.dy);
  }
  return FaceSample(
    facePresent: true,
    yaw: yaw,
    pitch: pitch,
    leftEyeOpen: open('eyeBlinkLeft'),
    rightEyeOpen: open('eyeBlinkRight'),
    lookDown: downL == null || downR == null ? null : (downL + downR) / 2,
    box: landmarks.isEmpty
        ? null
        : (
            x: minX.clamp(0.0, 1.0),
            y: minY.clamp(0.0, 1.0),
            w: (maxX - minX).clamp(0.0, 1.0),
            h: (maxY - minY).clamp(0.0, 1.0),
          ),
  );
}

/// 相機畫面轉成「臉朝上」的 RGB（每像素 3 bytes），順便轉正方向。
/// iOS 是 BGRA8888；Android 是 NV21（或三個平面的 YUV_420_888）。
({Uint8List rgb, int width, int height})? uprightRgb(
  CameraImage image,
  int rotationDegrees,
) {
  final w = image.width, h = image.height;
  if (w == 0 || h == 0) return null;
  final r = ((rotationDegrees % 360) + 360) % 360;
  final swap = r == 90 || r == 270;
  final ow = swap ? h : w, oh = swap ? w : h;
  final out = Uint8List(ow * oh * 3);

  final bgra = Platform.isIOS || image.planes.first.bytesPerPixel == 4;
  final p0 = image.planes[0];
  final b0 = p0.bytes, row0 = p0.bytesPerRow;
  final threePlanes = image.planes.length >= 3;
  final up = threePlanes ? image.planes[1] : null;
  final vp = threePlanes ? image.planes[2] : null;
  final uvPx = up?.bytesPerPixel ?? 1;
  final vPx = vp?.bytesPerPixel ?? uvPx;

  var o = 0;
  for (var oy = 0; oy < oh; oy++) {
    for (var ox = 0; ox < ow; ox++) {
      // 輸出 (ox, oy) 對應到原始畫面的哪一點（順時針轉 r 度）。
      final int sx, sy;
      switch (r) {
        case 90:
          sx = oy;
          sy = h - 1 - ox;
        case 180:
          sx = w - 1 - ox;
          sy = h - 1 - oy;
        case 270:
          sx = w - 1 - oy;
          sy = ox;
        default:
          sx = ox;
          sy = oy;
      }
      if (bgra) {
        final i = sy * row0 + sx * 4;
        out[o++] = b0[i + 2];
        out[o++] = b0[i + 1];
        out[o++] = b0[i];
      } else {
        final yy = b0[sy * row0 + sx];
        int u, v;
        if (threePlanes) {
          u = up!.bytes[(sy >> 1) * up.bytesPerRow + (sx >> 1) * uvPx];
          v = vp!.bytes[(sy >> 1) * vp.bytesPerRow + (sx >> 1) * vPx];
        } else {
          final i = w * h + (sy >> 1) * w + (sx >> 1) * 2;
          v = b0[i];
          u = b0[i + 1];
        }
        final c = 298 * (yy - 16), d = u - 128, e = v - 128;
        out[o++] = _clamp((c + 409 * e + 128) >> 8);
        out[o++] = _clamp((c - 100 * d - 208 * e + 128) >> 8);
        out[o++] = _clamp((c + 516 * d + 128) >> 8);
      }
    }
  }
  return (rgb: out, width: ow, height: oh);
}

int _clamp(int v) => v < 0 ? 0 : (v > 255 ? 255 : v);

/// 舊的 ML Kit 偵測（MediaPipe 開不起來時用）。
class MlKitFaceEngine implements FaceEngine {
  final _detector = mlkit.FaceDetector(
    options: mlkit.FaceDetectorOptions(
      enableClassification: true, // 眼睛開合機率
      performanceMode: mlkit.FaceDetectorMode.fast,
      minFaceSize: 0.15,
    ),
  );

  @override
  String get name => 'mlkit';

  @override
  Future<FaceSample> analyse(CameraImage image, int rotationDegrees) async {
    final input = _toInputImage(image, rotationDegrees);
    if (input == null) return const FaceSample.none();
    final faces = await _detector.processImage(input);
    if (faces.isEmpty) return const FaceSample.none();
    final upright = rotationDegrees % 180 == 0;
    final frameW = upright ? image.width : image.height;
    final frameH = upright ? image.height : image.width;
    // 畫面中最大的臉，通常是正在使用的孩子。
    final face = faces.reduce(
      (a, b) =>
          a.boundingBox.width * a.boundingBox.height >=
              b.boundingBox.width * b.boundingBox.height
          ? a
          : b,
    );
    return FaceSample(
      facePresent: true,
      yaw: face.headEulerAngleY,
      pitch: face.headEulerAngleX,
      leftEyeOpen: face.leftEyeOpenProbability,
      rightEyeOpen: face.rightEyeOpenProbability,
      box: (
        x: face.boundingBox.left / frameW,
        y: face.boundingBox.top / frameH,
        w: face.boundingBox.width / frameW,
        h: face.boundingBox.height / frameH,
      ),
    );
  }

  @override
  Future<void> close() => _detector.close();

  mlkit.InputImage? _toInputImage(CameraImage image, int rotationDegrees) {
    final rotation = mlkit.InputImageRotationValue.fromRawValue(
      rotationDegrees,
    );
    if (rotation == null) return null;

    if (Platform.isAndroid) {
      final bytes = image.planes.length == 1
          ? image.planes.first.bytes
          : _yuv420ToNv21(image);
      return mlkit.InputImage.fromBytes(
        bytes: bytes,
        metadata: mlkit.InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: mlkit.InputImageFormat.nv21,
          bytesPerRow: image.width,
        ),
      );
    }
    final format = mlkit.InputImageFormatValue.fromRawValue(image.format.raw);
    if (format != mlkit.InputImageFormat.bgra8888 ||
        image.planes.length != 1) {
      return null;
    }
    final plane = image.planes.first;
    return mlkit.InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: mlkit.InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format!,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  /// 有些 Android 裝置即使要求 NV21，仍給三個平面（YUV_420_888），自己轉。
  static Uint8List _yuv420ToNv21(CameraImage image) {
    final w = image.width, h = image.height;
    final y = image.planes[0], u = image.planes[1], v = image.planes[2];
    final out = Uint8List(w * h * 3 ~/ 2);
    var i = 0;
    for (var row = 0; row < h; row++) {
      out.setRange(i, i + w, y.bytes, row * y.bytesPerRow);
      i += w;
    }
    final uvPixel = u.bytesPerPixel ?? 1;
    for (var row = 0; row < h ~/ 2; row++) {
      for (var col = 0; col < w ~/ 2; col++) {
        final vi = row * v.bytesPerRow + col * (v.bytesPerPixel ?? uvPixel);
        final ui = row * u.bytesPerRow + col * uvPixel;
        out[i++] = v.bytes[vi];
        out[i++] = u.bytes[ui];
      }
    }
    return out;
  }
}

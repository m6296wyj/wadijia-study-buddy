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

  /// 一直看不到臉時用：試 4 個方向，回傳看得到「正的臉」的那個（都沒有就 null）。
  Future<int?> probe(CameraImage image);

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
///
/// video 模式會追蹤上一張的臉，所以：
/// - 畫面方向一改就重建任務，不讓舊方向的追蹤狀態帶到新方向；
/// - 找方向（[probe]）用另一個 image 模式的任務，不碰正在追蹤的那個。
class MediaPipeFaceEngine implements FaceEngine {
  MediaPipeFaceEngine._(this._task);

  FaceLandmarker _task;
  int? _taskRotation;
  FaceLandmarker? _probeTask;
  final _clock = Stopwatch()..start();
  var _lastStamp = -1;

  static FaceLandmarkerOptions _options(RunningMode mode) =>
      FaceLandmarkerOptions(
        model: VisionModels.faceLandmarker,
        runningMode: mode,
        numFaces: 1,
        // 確定有臉的門檻調高：追蹤模式下偵測器不會再跑，假的臉要靠這個掉。
        minFaceDetectionConfidence: 0.5,
        minFacePresenceConfidence: 0.65,
        outputFaceBlendshapes: true,
        outputFacialTransformationMatrixes: true,
      );

  static Future<MediaPipeFaceEngine> create() async => MediaPipeFaceEngine._(
    await FaceLandmarker.create(_options(RunningMode.video)),
  );

  @override
  String get name => 'mediapipe';

  @override
  Future<FaceSample> analyse(CameraImage image, int rotationDegrees) async {
    if (_taskRotation != null && _taskRotation != rotationDegrees) {
      final old = _task;
      _task = await FaceLandmarker.create(_options(RunningMode.video));
      await old.dispose();
    }
    _taskRotation = rotationDegrees;
    final input = visionImage(image, rotationDegrees);
    if (input == null) return const FaceSample.none();
    // 時間戳必須一直變大。
    final now = _clock.elapsedMilliseconds;
    _lastStamp = now > _lastStamp ? now : _lastStamp + 1;
    return _sample(
      await _task.detectForVideo(input, timestampMilliseconds: _lastStamp),
      input,
    );
  }

  @override
  Future<int?> probe(CameraImage image) async {
    final task = _probeTask ??= await FaceLandmarker.create(
      _options(RunningMode.image),
    );
    for (final r in const [0, 90, 270, 180]) {
      final input = visionImage(image, r);
      if (input == null) continue;
      if (_sample(await task.detect(input), input, strict: true).facePresent) {
        return r;
      }
    }
    return null;
  }

  static FaceSample _sample(
    FaceLandmarkerResult result,
    VisionImage input, {
    bool strict = false,
  }) {
    if (result.faceLandmarks.isEmpty) return const FaceSample.none();
    return sampleFromMediaPipe(
      landmarks: [for (final p in result.faceLandmarks.first) Offset(p.x, p.y)],
      blendshapes: {
        if (result.faceBlendshapes.isNotEmpty)
          for (final c in result.faceBlendshapes.first)
            if (c.categoryName != null) c.categoryName!: c.score,
      },
      matrix: result.facialTransformationMatrixes.isEmpty
          ? null
          : result.facialTransformationMatrixes.first.data,
      maxRollDegrees: strict ? probeMaxRoll : maxRoll,
      frameWidth: input.width ?? 0,
      frameHeight: input.height ?? 0,
    );
  }

  @override
  Future<void> close() async {
    await _task.dispose();
    await _probeTask?.dispose();
  }
}

/// 相機畫面轉成 MediaPipe 的輸入，轉到「臉朝上」。
/// iOS 的畫面本來就是正的（camera 套件已經依裝置方向轉好），而且是
/// MediaPipe 直接吃的 BGRA，不用轉換；其他情況轉成縮小過的 RGB。
VisionImage? visionImage(CameraImage image, int rotationDegrees) {
  final p0 = image.planes.first;
  if (rotationDegrees % 360 == 0 &&
      image.planes.length == 1 &&
      p0.bytesPerPixel == 4) {
    return VisionImage.fromPixels(
      pixels: p0.bytes,
      width: image.width,
      height: image.height,
      format: VisionPixelFormat.bgra,
      bytesPerRow: p0.bytesPerRow,
    );
  }
  final frame = uprightRgb(image, rotationDegrees);
  if (frame == null) return null;
  return VisionImage.fromPixels(
    pixels: frame.rgb,
    width: frame.width,
    height: frame.height,
    format: VisionPixelFormat.rgb,
  );
}

/// 把 MediaPipe 的結果換成跟 ML Kit 一樣意思的數字。
///
/// 依據：docs/research/mediapipe/02_face_landmarker_outputs.md
///
/// - 頭的角度相對「臉 → 鏡頭的連線」：pitch 負的是看鏡頭下方（低頭）、
///   yaw 是左右。直接用鏡頭座標軸的角度會受平板傾斜、臉在畫面哪個位置、
///   iPad 廣角鏡頭的視角影響，差到 10～20 度。
/// - 眼睛睜開程度看「上下眼皮的距離 ÷ 黑眼珠直徑」（像素）：低頭看紙時
///   眼皮會跟著眼球往下，eyeBlink 會升到 0.3～0.6，單看它會誤判成閉眼。
///   要眼皮距離很小、而且 eyeBlink 也很高，才算閉眼。
/// - 先檢查這張臉可不可信（夠大、在畫面內、距離合理、沒有躺著），
///   不可信就當成沒看到臉，避免追蹤到不是臉的東西。
/// - lookDown：眼睛往下看（0～1）。
@visibleForTesting
FaceSample sampleFromMediaPipe({
  required List<Offset> landmarks,
  required Map<String, double> blendshapes,
  List<double>? matrix,
  double maxRollDegrees = maxRoll,
  int frameWidth = 0,
  int frameHeight = 0,
}) {
  const deg = 180 / math.pi;
  double? yaw, pitch;
  if (matrix != null && matrix.length == 16) {
    // 4×4 欄優先：(row, col) = data[col * 4 + row]。
    // 臉歪得很厲害：通常是畫面方向轉錯（臉躺著也偵測得到），
    // 這時頭的上下、左右會對調。當成沒看到臉，讓鏡頭那邊換方向再試。
    final roll = math.atan2(matrix[1], matrix[0]) * deg;
    if (roll.abs() > maxRollDegrees) return const FaceSample.none();
    // 臉的正前方（鼻子方向）與「臉 → 鏡頭」方向。
    final fx = matrix[8], fy = matrix[9], fz = matrix[10];
    final tx = matrix[12], ty = matrix[13], tz = matrix[14];
    final fn = math.sqrt(fx * fx + fy * fy + fz * fz);
    final tn = math.sqrt(tx * tx + ty * ty + tz * tz);
    if (fn > 0 && tn > 0 && tz < 0) {
      // 距離不合理（太近或太遠，單位公分）多半是假的臉。
      if (tz > -15 || tz < -200) return const FaceSample.none();
      final f = (x: fx / fn, y: fy / fn, z: fz / fn);
      final d = (x: -tx / tn, y: -ty / tn, z: -tz / tn);
      pitch =
          (math.asin(f.y.clamp(-1.0, 1.0)) - math.asin(d.y.clamp(-1.0, 1.0))) *
          deg;
      yaw = (math.atan2(f.x, f.z) - math.atan2(d.x, d.z)) * deg;
    } else {
      final r20 = matrix[2], r21 = matrix[6], r22 = matrix[10];
      pitch = -math.atan2(r21, r22) * deg;
      yaw = math.atan2(-r20, math.sqrt(r21 * r21 + r22 * r22)) * deg;
    }
  }

  var minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0;
  for (final p in landmarks) {
    minX = math.min(minX, p.dx);
    minY = math.min(minY, p.dy);
    maxX = math.max(maxX, p.dx);
    maxY = math.max(maxY, p.dy);
  }

  // 完整的 478 點（含黑眼珠）才做像素檢查；單元測試只給幾個點。
  final full = landmarks.length >= 478 && frameWidth > 0 && frameHeight > 0;
  Offset px(int i) =>
      Offset(landmarks[i].dx * frameWidth, landmarks[i].dy * frameHeight);
  if (full) {
    // 兩眼外眼角距離太小：臉太小，數字不可靠。
    if ((px(33) - px(263)).distance < minEyeDistancePx) {
      return const FaceSample.none();
    }
    // 臉的框有一大半在畫面外：只看到半張臉。
    final w = maxX - minX, h = maxY - minY;
    final inside =
        (math.min(maxX, 1.0) - math.max(minX, 0.0)).clamp(0.0, 1.0) *
        (math.min(maxY, 1.0) - math.max(minY, 0.0)).clamp(0.0, 1.0);
    if (w > 0 && h > 0 && inside / (w * h) < 0.7) {
      return const FaceSample.none();
    }
  }

  double? blink(String name) => blendshapes[name];
  double? open(int top, int bottom, int irisCenter, String blinkName) {
    final b = blink(blinkName);
    if (!full) return b == null ? null : (1 - b).clamp(0.0, 1.0);
    // 黑眼珠直徑：中心到外圈 4 點的平均距離 × 2。
    final c = px(irisCenter);
    var r = 0.0;
    for (var i = 1; i <= 4; i++) {
      r += (px(irisCenter + i) - c).distance;
    }
    final iris = r / 2;
    if (iris <= 0) return b == null ? null : (1 - b).clamp(0.0, 1.0);
    final aperture = (px(top) - px(bottom)).distance / iris;
    // 張開約 0.7～1.0、看紙約 0.35～0.6、閉上 < 0.15～0.2。
    // 換成 0～1：aperture 0.16 → 0.2（跟 ML Kit 的閉眼門檻同一個意思）。
    var value = (aperture / 0.8).clamp(0.0, 1.0);
    // eyeBlink 不高，眼睛一定沒閉：兩個訊號都說閉著才算閉眼。
    if (b != null && b < 0.6) value = math.max(value, 0.5);
    return value;
  }

  final downL = blendshapes['eyeLookDownLeft'];
  final downR = blendshapes['eyeLookDownRight'];
  return FaceSample(
    facePresent: true,
    yaw: yaw,
    pitch: pitch,
    // 第 159/145 點是畫面中的右眼（孩子的右眼），配黑眼珠 468～472。
    rightEyeOpen: open(159, 145, 468, 'eyeBlinkRight'),
    leftEyeOpen: open(386, 374, 473, 'eyeBlinkLeft'),
    lookDown: downL == null || downR == null ? null : (downL + downR) / 2,
    lookSide: _lookSide(blendshapes),
    jawOpen: blendshapes['jawOpen'],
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

/// 眼睛左右看的程度：兩眼都往畫面同一邊看。
/// 左眼往外看＝右眼往內看＝同一個方向，所以兩眼的「外減內」一正一負。
double? _lookSide(Map<String, double> b) {
  final outL = b['eyeLookOutLeft'], inL = b['eyeLookInLeft'];
  final outR = b['eyeLookOutRight'], inR = b['eyeLookInRight'];
  if (outL == null || inL == null || outR == null || inR == null) return null;
  return ((outL - inL) - (outR - inR)) / 2;
}

/// 臉歪超過這個角度就當成畫面方向錯了（臉躺著，約 90 度）。
/// 孩子手撐著臉寫字會歪 30～45 度，所以不能太小。
const maxRoll = 70.0;

/// 找方向時要求臉要比較正，才確定是這個方向。
const probeMaxRoll = 40.0;

/// 兩眼外眼角至少要差幾個像素，臉才夠大、數字才可靠。
const minEyeDistancePx = 24.0;

/// 相機畫面轉成「臉朝上」的 RGB（每像素 3 bytes），順便轉正方向。
/// iOS 是 BGRA8888；Android 是 NV21（或三個平面的 YUV_420_888）。
({Uint8List rgb, int width, int height})? uprightRgb(
  CameraImage image,
  int rotationDegrees,
) {
  final w = image.width, h = image.height;
  if (w == 0 || h == 0) return null;
  final r = ((rotationDegrees % 360) + 360) % 360;
  // 長邊超過 640 就隔點取樣，省時間（MediaPipe 內部也會縮小）。
  final step = math.max(w, h) > 640 ? 2 : 1;
  final sw = w ~/ step, sh = h ~/ step;
  final swap = r == 90 || r == 270;
  final ow = swap ? sh : sw, oh = swap ? sw : sh;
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
      final int tx, ty;
      switch (r) {
        case 90:
          tx = oy;
          ty = sh - 1 - ox;
        case 180:
          tx = sw - 1 - ox;
          ty = sh - 1 - oy;
        case 270:
          tx = sw - 1 - oy;
          ty = ox;
        default:
          tx = ox;
          ty = oy;
      }
      final sx = tx * step, sy = ty * step;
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
  Future<int?> probe(CameraImage image) async {
    for (final r in const [0, 90, 270, 180]) {
      if ((await analyse(image, r)).facePresent) return r;
    }
    return null;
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
    if (format != mlkit.InputImageFormat.bgra8888 || image.planes.length != 1) {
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

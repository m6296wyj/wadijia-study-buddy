import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart'
    hide
        InputImage,
        InputImageMetadata,
        InputImageRotation,
        InputImageRotationValue,
        InputImageFormat,
        InputImageFormatValue;

import 'hand_sample.dart';

import 'face_reading.dart';

/// 用前鏡頭在手機上做臉部偵測，每張畫面的數值交給 [onSample]。
///
/// - 不拍照、不錄影、不存檔、不上傳；每張畫面分析完就丟掉。
/// - 不做身分辨識，只看臉在不在、頭的角度、眼睛開合。
/// - 本身就是畫面上的鏡頭提示（App Store 要求使用鏡頭時要讓使用者知道）。
/// - 鏡頭打不開（權限被拒等）時顯示提示，其他功能照常運作。
class CameraFaceSensor extends StatefulWidget {
  const CameraFaceSensor({
    super.key,
    required this.onSample,
    this.showPreview = false,
    this.onStatus,
    this.onHands,
  });

  /// 實驗：手腕偵測（看得到手、手的位置）。給了才會跑姿勢偵測，
  /// 每兩張畫面跑一次，耗電較高。
  final void Function(HandSample sample)? onHands;

  final void Function(FaceSample sample) onSample;

  /// true：顯示鏡頭畫面（讀書小幫手用，讓孩子知道鏡頭開著，也方便擺放）；
  /// false：只顯示小標籤。
  final bool showPreview;

  /// 鏡頭是否可用（false = 權限被拒或沒有鏡頭）。
  final void Function(bool available)? onStatus;

  @override
  State<CameraFaceSensor> createState() => _CameraFaceSensorState();
}

enum _Status { starting, running, unavailable }

class _CameraFaceSensorState extends State<CameraFaceSensor>
    with WidgetsBindingObserver {
  /// 每秒分析約 3 張就夠，省電。
  static const _interval = Duration(milliseconds: 333);

  PoseDetector? _poseDetector;
  int _poseTurn = 0;

  final _detector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true, // 眼睛開合機率
      performanceMode: FaceDetectorMode.fast,
      minFaceSize: 0.15,
    ),
  );

  CameraController? _controller;
  CameraDescription? _camera;
  _Status _status = _Status.starting;
  bool _busy = false;
  DateTime _lastRun = DateTime.fromMillisecondsSinceEpoch(0);

  /// 鏡頭同一時間只能給一個畫面用。換頁時（擺放 → 讀書中）新頁面會比舊頁面
  /// 先建立，兩個同時開前鏡頭在 iOS 上會讓新的影像卡住。
  /// 所以每個畫面建立時就排隊，等前一個畫面整個關閉、鏡頭釋放完才開始。
  static Future<void> _queue = Future.value();
  final _released = Completer<void>();
  late final Future<void> _myTurn;

  /// 自己這個畫面上一次關鏡頭（切到背景時）的完成時間點。
  Future<void> _lastClose = Future.value();
  bool _starting = false;

  /// 啟動到一半被打斷（例如第一次跳出「允許使用相機」視窗時 app 會暫時
  /// 離開），回來後要再開一次。
  bool _restartPending = false;

  // 診斷用：長按鏡頭畫面顯示。
  bool _showStats = false;
  int _framesThisSecond = 0;
  int _fps = 0;
  bool _lastFace = false;
  double? _lastYaw;
  double? _lastPitch;
  DateTime _fpsWindow = DateTime.now();

  void _log(String message) {
    if (kDebugMode) {
      debugPrint('[camera#${identityHashCode(this) % 1000}] $message');
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _myTurn = _queue;
    _queue = _released.future;
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _close();
    final closing = _lastClose;
    _detector.close();
    _poseDetector?.close();
    // 鏡頭完全釋放後才讓下一個畫面使用。
    closing.whenComplete(() {
      if (!_released.isCompleted) _released.complete();
    });
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 離開 app 就關鏡頭，回來再開。
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _close();
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      if (_starting) {
        _restartPending = true;
      } else {
        _start();
      }
    }
  }

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      _log('等待鏡頭');
      await _myTurn;
      await _lastClose;
      _log('開始開啟鏡頭');
      if (!mounted || _controller != null) return;
      final cameras = await availableCameras();
      final front = cameras.where(
        (c) => c.lensDirection == CameraLensDirection.front,
      );
      if (front.isEmpty) throw CameraException('noFrontCamera', '沒有前鏡頭');
      _camera = front.first;
      final controller = CameraController(
        _camera!,
        ResolutionPreset.low,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.nv21
            : ImageFormatGroup.bgra8888,
      );
      _controller = controller;
      await controller.initialize();
      _log('鏡頭初始化完成');
      // 初始化期間頁面關了或切到背景：_close 已經負責釋放。
      if (!mounted || _controller != controller) return;
      await controller.startImageStream(_onImage);
      _log('影像串流開始');
      if (!mounted) return;
      setState(() => _status = _Status.running);
      widget.onStatus?.call(true);
    } on CameraException catch (e) {
      _log('鏡頭錯誤 ${e.code} ${e.description}');
      _controller = null;
      if (mounted) setState(() => _status = _Status.unavailable);
      widget.onStatus?.call(false);
    } finally {
      _starting = false;
      if (_restartPending && mounted && _controller == null) {
        _restartPending = false;
        _log('啟動中被打斷，重新開啟');
        _start();
      }
      _restartPending = false;
    }
  }

  /// 關掉鏡頭（停止影像串流再釋放），完成時間記在 [_lastClose]。
  void _close() {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    _log('關閉鏡頭');
    _lastClose = _lastClose.then((_) async {
      try {
        if (controller.value.isStreamingImages) {
          await controller.stopImageStream();
        }
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (_) {}
    });
  }

  Future<void> _onImage(CameraImage image) async {
    final now = DateTime.now();
    _framesThisSecond++;
    if (now.difference(_fpsWindow) >= const Duration(seconds: 1)) {
      _fps = _framesThisSecond;
      _log(
        '畫面 $_fps/秒 臉=$_lastFace 左右=${_lastYaw?.round()}° 上下=${_lastPitch?.round()}°',
      );
      _framesThisSecond = 0;
      _fpsWindow = now;
      if (_showStats && mounted) setState(() {});
    }
    if (_busy || now.difference(_lastRun) < _interval) return;
    _busy = true;
    _lastRun = now;
    try {
      final camera = _camera;
      final controller = _controller;
      if (camera == null || controller == null) return;
      final base = _defaultRotation(controller, camera);
      _lastRotation = _pickRotation(base);
      final input = _toInputImage(image, _lastRotation);
      if (input == null) return;
      final faces = await _detector.processImage(input);
      if (!mounted) return;
      _afterDetect(faces.isNotEmpty, base);
      final sample = _read(faces);
      _lastFace = sample.facePresent;
      _lastYaw = sample.yaw;
      _lastPitch = sample.pitch;
      widget.onSample(sample);

      final onHands = widget.onHands;
      if (onHands != null && (_poseTurn++).isEven) {
        final pose = _poseDetector ??= PoseDetector(
          options: PoseDetectorOptions(),
        );
        final poses = await pose.processImage(input);
        if (!mounted) return;
        onHands(HandSample.fromPoses(poses, image.width, image.height));
      }
    } catch (_) {
      // 單張畫面失敗就跳過。
    } finally {
      _busy = false;
    }
  }

  FaceSample _read(List<Face> faces) {
    if (faces.isEmpty) return const FaceSample.none();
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
    );
  }

  static const _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  /// 送給偵測器的影像要轉幾度才是「臉朝上」。依 ML Kit 官方範例計算預設值；
  /// 但各家平板的鏡頭裝的方向不一樣（橫放、鏡頭在長邊），算錯時臉在影像裡
  /// 是躺著的，會一直偵測不到。所以一陣子偵測不到臉時，輪流試 4 個方向，
  /// 找到偵測得到臉的就記住「差幾度」，之後平板轉向也照這個差值修正。
  int _defaultRotation(CameraController controller, CameraDescription camera) {
    final device = _orientations[controller.value.deviceOrientation] ?? 0;
    if (Platform.isIOS) return camera.sensorOrientation;
    return camera.lensDirection == CameraLensDirection.front
        ? (camera.sensorOrientation + device) % 360
        : (camera.sensorOrientation - device + 360) % 360;
  }

  int? _rotationOffset;
  int _missStreak = 0;
  int _probe = 0;
  int _lastRotation = 0;

  int _pickRotation(int base) {
    final offset = _rotationOffset;
    if (offset != null) return (base + offset) % 360;
    // 預設方向連續偵測不到臉約 2 秒，開始輪流試其他方向。
    if (_missStreak < 6) return base;
    _probe = (_probe + 1) % 4;
    return (base + _probe * 90) % 360;
  }

  void _afterDetect(bool found, int base) {
    if (found) {
      final offset = (_lastRotation - base + 360) % 360;
      if (_rotationOffset != offset) {
        _log('影像方向修正 $offset°（預設 $base°）');
      }
      _rotationOffset = offset;
      _missStreak = 0;
      return;
    }
    _missStreak++;
    // 記住的方向很久都偵測不到臉（可能平板轉了），重新找。
    if (_rotationOffset != null && _missStreak >= 30) {
      _rotationOffset = null;
      _missStreak = 6;
    }
  }

  /// 把相機畫面轉成偵測器的輸入。
  InputImage? _toInputImage(CameraImage image, int rotationDegrees) {
    final rotation = InputImageRotationValue.fromRawValue(rotationDegrees);
    if (rotation == null) return null;

    if (Platform.isAndroid) {
      final bytes = image.planes.length == 1
          ? image.planes.first.bytes
          : _yuv420ToNv21(image);
      return InputImage.fromBytes(
        bytes: bytes,
        metadata: InputImageMetadata(
          size: Size(image.width.toDouble(), image.height.toDouble()),
          rotation: rotation,
          format: InputImageFormat.nv21,
          bytesPerRow: image.width,
        ),
      );
    }
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format != InputImageFormat.bgra8888 || image.planes.length != 1) {
      return null;
    }
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(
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

  static bool _landscape(BuildContext context) =>
      MediaQuery.orientationOf(context) == Orientation.landscape;

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (widget.showPreview) {
      if (_status == _Status.running &&
          controller != null &&
          controller.value.isInitialized) {
        return GestureDetector(
          // 長按顯示診斷資訊（每秒收到幾張畫面、有沒有偵測到臉）。
          onLongPress: () => setState(() => _showStats = !_showStats),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: AspectRatio(
              aspectRatio: _landscape(context) ? 4 / 3 : 3 / 4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: _landscape(context)
                          ? controller.value.previewSize?.width ?? 400
                          : controller.value.previewSize?.height ?? 300,
                      height: _landscape(context)
                          ? controller.value.previewSize?.height ?? 300
                          : controller.value.previewSize?.width ?? 400,
                      child: CameraPreview(controller),
                    ),
                  ),
                  if (_showStats)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: Container(
                        color: Colors.black54,
                        padding: const EdgeInsets.all(4),
                        child: Text(
                          '畫面 $_fps/秒\n臉 ${_lastFace ? '有' : '無'}\n左右 ${_lastYaw?.round() ?? '-'}°',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      }
      return AspectRatio(
        aspectRatio: 3 / 4,
        child: Center(
          child: Text(
            _status == _Status.unavailable ? '鏡頭沒有開啟，請到手機設定允許使用鏡頭' : '鏡頭啟動中…',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final (icon, label) = switch (_status) {
      _Status.starting => (Icons.videocam_outlined, '鏡頭啟動中'),
      _Status.running => (Icons.videocam, '小幫手陪你'),
      _Status.unavailable => (Icons.videocam_off, '鏡頭未開啟'),
    };
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Tooltip(
        message: '鏡頭只在手機上判斷你有沒有在看題目，不會拍照或錄影',
        child: Chip(avatar: Icon(icon, size: 18), label: Text(label)),
      ),
    );
  }
}

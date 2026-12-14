import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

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
  });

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
      _start();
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
      final input = _toInputImage(image);
      if (input == null) return;
      final faces = await _detector.processImage(input);
      if (!mounted) return;
      final sample = _read(faces);
      _lastFace = sample.facePresent;
      _lastYaw = sample.yaw;
      _lastPitch = sample.pitch;
      widget.onSample(sample);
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

  /// 依 ML Kit 官方範例，把相機畫面轉成偵測器的輸入。
  InputImage? _toInputImage(CameraImage image) {
    final camera = _camera;
    final controller = _controller;
    if (camera == null || controller == null) return null;

    InputImageRotation? rotation;
    if (Platform.isIOS) {
      rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    } else {
      final device = _orientations[controller.value.deviceOrientation];
      if (device == null) return null;
      rotation = InputImageRotationValue.fromRawValue(
        (camera.sensorOrientation + device) % 360,
      );
    }
    if (rotation == null) return null;

    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    final expected = Platform.isAndroid
        ? InputImageFormat.nv21
        : InputImageFormat.bgra8888;
    if (format != expected || image.planes.length != 1) return null;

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
              aspectRatio: 3 / 4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: controller.value.previewSize?.height ?? 300,
                      height: controller.value.previewSize?.width ?? 400,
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

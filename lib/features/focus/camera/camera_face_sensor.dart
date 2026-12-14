import 'dart:io';

import 'package:camera/camera.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _detector.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 離開 app 就關鏡頭，回來再開。
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _stop();
    } else if (state == AppLifecycleState.resumed && _controller == null) {
      _start();
    }
  }

  /// 鏡頭同一時間只能給一個畫面用。換頁時（擺放 → 讀書中）新頁面會比舊頁面
  /// 先建立，所以新頁面要等舊頁面的鏡頭完全釋放才開，否則 iOS 上畫面會卡住。
  static Future<void> _released = Future.value();

  bool _starting = false;

  Future<void> _start() async {
    if (_starting) return;
    _starting = true;
    try {
      await _released;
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
      if (!mounted || _controller != controller) return;
      await controller.startImageStream(_onImage);
      setState(() => _status = _Status.running);
      widget.onStatus?.call(true);
    } on CameraException {
      _controller = null;
      if (mounted) setState(() => _status = _Status.unavailable);
      widget.onStatus?.call(false);
    } finally {
      _starting = false;
    }
  }

  void _stop() {
    final controller = _controller;
    _controller = null;
    if (controller == null) return;
    // 排進佇列：下一個要用鏡頭的畫面會等這裡做完。
    _released = _released.then((_) async {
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
    if (_busy || now.difference(_lastRun) < _interval) return;
    _busy = true;
    _lastRun = now;
    try {
      final input = _toInputImage(image);
      if (input == null) return;
      final faces = await _detector.processImage(input);
      if (!mounted) return;
      widget.onSample(_read(faces));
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
        return ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: controller.value.previewSize?.height ?? 300,
                height: controller.value.previewSize?.width ?? 400,
                child: CameraPreview(controller),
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

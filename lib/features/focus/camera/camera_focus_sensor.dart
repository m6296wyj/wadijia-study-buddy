import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import '../focus_monitor.dart';
import 'face_reading.dart';

/// 用前鏡頭在手機上判斷孩子有沒有在看螢幕，結果交給 [FocusMonitor]。
///
/// - 不拍照、不錄影、不存檔、不上傳；每張畫面分析完就丟掉。
/// - 不做身分辨識，只看臉在不在、頭的角度、眼睛開合。
/// - 本身就是畫面上的鏡頭提示（App Store 要求使用鏡頭時要讓使用者知道）。
/// - 鏡頭打不開（權限被拒等）時顯示提示，其他功能照常運作。
class CameraFocusSensor extends StatefulWidget {
  const CameraFocusSensor({super.key, required this.monitor});

  final FocusMonitor monitor;

  @override
  State<CameraFocusSensor> createState() => _CameraFocusSensorState();
}

enum _Status { starting, running, unavailable }

class _CameraFocusSensorState extends State<CameraFocusSensor>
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

  Future<void> _start() async {
    try {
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
    } on CameraException {
      _controller = null;
      if (mounted) setState(() => _status = _Status.unavailable);
    }
  }

  void _stop() {
    final controller = _controller;
    _controller = null;
    controller?.dispose();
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
      final reading = _read(faces);
      widget.monitor.recordFace(
        lookingAtScreen: reading.lookingAtScreen,
        eyesClosed: reading.eyesClosed,
      );
    } catch (_) {
      // 單張畫面失敗就跳過。
    } finally {
      _busy = false;
    }
  }

  FaceReading _read(List<Face> faces) {
    if (faces.isEmpty) return classifyFace(facePresent: false);
    // 畫面中最大的臉，通常是正在使用的孩子。
    final face = faces.reduce(
      (a, b) =>
          a.boundingBox.width * a.boundingBox.height >=
              b.boundingBox.width * b.boundingBox.height
          ? a
          : b,
    );
    return classifyFace(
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

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'face_engine.dart';
import 'face_reading.dart';
import 'snapshot.dart';

/// 用前鏡頭在手機上做臉部偵測，每張畫面的數值交給 [onSample]。
///
/// - 不拍照、不錄影、不存檔、不上傳；每張畫面分析完就丟掉。
///   唯一例外是家長開啟的「測試模式」：提醒播出時存一張小縮圖在裝置上
///   （見 [SnapshotRequest]），給家長匯出來調整判斷用。
/// - 不做身分辨識，只看臉在不在、頭的角度、眼睛開合與往下看。
/// - 偵測用 MediaPipe Face Landmarker（見 [FaceEngine]），失敗時退回 ML Kit。
/// - 本身就是畫面上的鏡頭提示（App Store 要求使用鏡頭時要讓使用者知道）。
/// - 鏡頭打不開（權限被拒等）時顯示提示，其他功能照常運作。
class CameraFaceSensor extends StatefulWidget {
  const CameraFaceSensor({
    super.key,
    required this.onSample,
    this.showPreview = false,
    this.onStatus,
    this.snapshot,
    this.extraStats,
  });

  final void Function(FaceSample sample) onSample;

  /// true：顯示鏡頭畫面（讀書小幫手用，讓孩子知道鏡頭開著，也方便擺放）；
  /// false：只顯示小標籤。
  final bool showPreview;

  /// 鏡頭是否可用（false = 權限被拒或沒有鏡頭）。
  final void Function(bool available)? onStatus;

  /// 測試模式：要一張目前畫面的小縮圖時使用。平常是 null。
  final SnapshotRequest? snapshot;

  /// 診斷資訊多顯示的一行（例如判斷器學到的寫字姿勢）。
  final String Function()? extraStats;

  @override
  State<CameraFaceSensor> createState() => _CameraFaceSensorState();
}

enum _Status { starting, running, unavailable }

class _CameraFaceSensorState extends State<CameraFaceSensor>
    with WidgetsBindingObserver {
  /// 每秒分析約 3 張就夠，省電。
  static const _interval = Duration(milliseconds: 333);

  /// MediaPipe（開不起來時退回 ML Kit），建立好之前的畫面直接跳過。
  FaceEngine? _engine;
  final Future<FaceEngine> _engineReady = FaceEngine.create();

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
  /// 診斷資訊開關。在擺放頁長按鏡頭畫面打開後，讀書倒數頁也會顯示
  /// （整個 app 執行期間記住，關掉 app 就恢復關閉）。
  static final showStats = ValueNotifier<bool>(false);
  bool get _showStats => showStats.value;
  FaceSample? _lastSample;
  int _framesThisSecond = 0;
  int _fps = 0;
  bool _lastFace = false;
  double? _lastYaw;
  double? _lastPitch;
  DateTime _fpsWindow = DateTime.now();

  void _onStatsToggled() {
    if (mounted) setState(() {});
  }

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
    showStats.addListener(_onStatsToggled);
    _engineReady.then((e) {
      if (mounted) {
        _engine = e;
        _log('偵測器：${e.name}');
      } else {
        e.close();
      }
    });
    _start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    showStats.removeListener(_onStatsToggled);
    _close();
    final closing = _lastClose;
    _engineReady.then((e) => e.close());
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
      // 有前置超廣角（iPhone 17 以後的「人物置中」前鏡頭約 95 度、
      // 有人物置中的 iPad）就用它：拍得比較寬，低頭寫字和手比較不會出框。
      _camera = front.firstWhere(
        (c) => c.lensType == CameraLensType.ultraWide,
        orElse: () => front.first,
      );
      _log('鏡頭：${_camera!.lensType.name}（前鏡頭共 ${front.length} 顆）');
      final controller = CameraController(
        _camera!,
        // low 在 iOS 只有 352×288，iPad 廣角前鏡頭下孩子的臉只剩 50～80 像素，
        // MediaPipe 的角度和眼睛數字會很抖。
        // 不用 high（720p）：那是 16:9，會把 4:3 鏡頭的上下（橫放時）或
        // 左右（直放時）切掉約 1/4，低頭和手容易出框。medium 是 640×480 的 4:3。
        ResolutionPreset.medium,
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
    final shot = widget.snapshot;
    if (shot != null && shot.wanted) {
      shot.fulfill(() => thumbnailJpeg(image, _lastRotation));
    }
    if (_busy || now.difference(_lastRun) < _interval) return;
    _busy = true;
    _lastRun = now;
    try {
      final camera = _camera;
      final controller = _controller;
      final engine = _engine;
      if (camera == null || controller == null || engine == null) return;
      final base = _defaultRotation(controller, camera, image);
      _lastRotation = (base + (_rotationOffset ?? 0)) % 360;
      final sample = await engine.analyse(image, _lastRotation);
      if (!mounted) return;
      await _afterDetect(sample.facePresent, base, image, engine, now);
      _lastSample = sample;
      _lastFace = sample.facePresent;
      _lastYaw = sample.yaw;
      _lastPitch = sample.pitch;
      widget.onSample(sample);
    } catch (e) {
      // 單張畫面失敗就跳過。
      _log('分析失敗：$e');
    } finally {
      _busy = false;
    }
  }

  static const _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  /// 送給偵測器的影像要順時針轉幾度才是「臉朝上」（照 Google MediaPipe
  /// 官方範例 app 的算法）。
  ///
  /// - iOS：camera 套件已經依裝置方向把畫面轉正（sensorOrientation 固定回報
  ///   90，不能拿來用），只有裝置直立、畫面卻是橫的時才要轉。
  /// - Android：前鏡頭 (感光元件方向 + 裝置方向) % 360。
  ///
  /// 各家平板的鏡頭裝法、平板平放時的方向偵測都可能出錯，所以一陣子
  /// 看不到臉時，再用 [FaceEngine.probe] 找出差幾度記起來（[_rotationOffset]）。
  int _defaultRotation(
    CameraController controller,
    CameraDescription camera,
    CameraImage image,
  ) {
    final orientation =
        controller.value.lockedCaptureOrientation ??
        controller.value.deviceOrientation;
    if (Platform.isIOS) {
      final portrait =
          orientation == DeviceOrientation.portraitUp ||
          orientation == DeviceOrientation.portraitDown;
      if (!portrait || image.height >= image.width) return 0;
      final s = camera.sensorOrientation;
      return s == 90 || s == 270 ? s : 0;
    }
    final device = _orientations[orientation] ?? 0;
    return camera.lensDirection == CameraLensDirection.front
        ? (camera.sensorOrientation + device) % 360
        : (camera.sensorOrientation - device + 360) % 360;
  }

  int? _rotationOffset;
  int _missStreak = 0;
  DateTime _lastProbe = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastRotation = 0;

  /// 連續約 2 秒看不到臉，就每 4 秒找一次方向（用另一個偵測器試 4 個方向，
  /// 不打斷正在追蹤的那個）。
  Future<void> _afterDetect(
    bool found,
    int base,
    CameraImage image,
    FaceEngine engine,
    DateTime now,
  ) async {
    if (found) {
      _missStreak = 0;
      return;
    }
    _missStreak++;
    if (_missStreak < 6 || now.difference(_lastProbe) < _probeEvery) return;
    _lastProbe = now;
    final r = await engine.probe(image);
    if (r == null) return;
    final offset = (r - base + 360) % 360;
    if (offset != (_rotationOffset ?? 0)) {
      _log('影像方向修正 $offset°（預設 $base°）');
    }
    _rotationOffset = offset;
  }

  static const _probeEvery = Duration(seconds: 4);

  /// 診斷文字：偵測器、每秒幾張、臉、角度、眼睛。
  String _statsText() {
    final s = _lastSample;
    String n(double? v, [int d = 0]) => v == null ? '-' : v.toStringAsFixed(d);
    final eye = s == null || s.leftEyeOpen == null
        ? '-'
        : '${n(s.leftEyeOpen, 2)}/${n(s.rightEyeOpen, 2)}';
    return [
      '${_engine?.name ?? '-'}  $_fps 張/秒  轉$_lastRotation°  '
          '${_camera?.lensType == CameraLensType.ultraWide ? '超廣角' : '一般鏡頭'}',
      '臉 ${_lastFace ? '有' : '無'}',
      '左右 ${n(_lastYaw)}°  上下 ${n(_lastPitch)}°',
      '睜眼 $eye  往下看 ${n(s?.lookDown, 2)}',
      if (widget.extraStats != null) widget.extraStats!(),
    ].join('\n');
  }

  static bool _landscape(BuildContext context) =>
      MediaQuery.orientationOf(context) == Orientation.landscape;

  static double _previewRatio(BuildContext context, CameraController c) {
    final size = c.value.previewSize;
    if (size == null || size.height == 0) {
      return _landscape(context) ? 4 / 3 : 3 / 4;
    }
    final long = size.longestSide, short = size.shortestSide;
    return _landscape(context) ? long / short : short / long;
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
          onLongPress: () => setState(() => showStats.value = !_showStats),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            // 照鏡頭畫面原本的比例顯示，不裁切：看到的就是拿去判斷的範圍。
            child: AspectRatio(
              aspectRatio: _previewRatio(context, controller),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FittedBox(
                    fit: BoxFit.contain,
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
                          _statsText(),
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
    final chip = Tooltip(
      message: '鏡頭只在平板上判斷你有沒有在專心寫作業，不會拍照或錄影',
      child: Chip(avatar: Icon(icon, size: 18), label: Text(label)),
    );
    return Padding(
      padding: const EdgeInsets.only(right: 12),
      child: GestureDetector(
        // 長按小標籤也能開關診斷資訊。
        onLongPress: () => setState(() => showStats.value = !_showStats),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            chip,
            if (_showStats)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _statsText(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    height: 1.35,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

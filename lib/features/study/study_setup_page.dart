import 'package:flutter/material.dart';

import '../focus/camera/camera_face_sensor.dart';
import '../focus/camera/face_reading.dart';
import '../parent/camera_consent.dart';
import '../parent/parent_settings.dart';
import 'study_session_page.dart';
import '../../core/widgets/keep_screen_on.dart';

/// 讀書小幫手：開始前擺好平板、選時間。
class StudySetupPage extends StatefulWidget {
  const StudySetupPage({super.key});

  @override
  State<StudySetupPage> createState() => _StudySetupPageState();
}

class _StudySetupPageState extends State<StudySetupPage> {
  bool? _cameraAllowed;
  bool _seen = false;
  DateTime _lastSeen = DateTime.fromMillisecondsSinceEpoch(0);
  int _minutes = 25;

  /// 最近幾秒頭的左右角度（相對鏡頭），用來判斷平板是不是放太側邊。
  final List<double> _yaws = [];
  bool _tooSide = false;

  /// 超過這個角度，側臉的偵測數值會被壓縮，抬頭、轉頭都比較難判斷。
  static const _sideLimit = 35.0;

  @override
  void initState() {
    super.initState();
    _checkConsent();
  }

  Future<void> _checkConsent() async {
    final on = await ParentSettings.cameraEnabled();
    if (mounted) setState(() => _cameraAllowed = on ?? false);
  }

  Future<void> _askParent() async {
    final decided = await ParentSettings.cameraEnabled() != null;
    if (!mounted) return;
    if (!decided) {
      await showCameraConsent(context);
    } else {
      await showParentSettings(context);
    }
    await _checkConsent();
  }

  void _onSample(FaceSample sample) {
    final now = DateTime.now();
    if (sample.facePresent) _lastSeen = now;
    // 最近 2 秒內看得到臉就算擺好了。
    final seen = now.difference(_lastSeen) < const Duration(seconds: 2);
    final yaw = sample.yaw;
    if (sample.facePresent && yaw != null) {
      _yaws.add(yaw);
      if (_yaws.length > 9) _yaws.removeAt(0); // 約 3 秒
    }
    final sorted = [..._yaws]..sort();
    final tooSide =
        sorted.isNotEmpty && sorted[sorted.length ~/ 2].abs() > _sideLimit;
    if ((seen != _seen || tooSide != _tooSide) && mounted) {
      setState(() {
        _seen = seen;
        _tooSide = tooSide;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return KeepScreenOn(
      child: Scaffold(
        appBar: AppBar(title: const Text('讀書小幫手')),
        body: switch (_cameraAllowed) {
          null => const Center(child: CircularProgressIndicator()),
          false => Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '🦉',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 72),
                ),
                Text(
                  '讀書小幫手需要用鏡頭看著你，\n請爸爸媽媽幫忙開啟。',
                  textAlign: TextAlign.center,
                  style: text.titleLarge,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: _askParent,
                  child: const Text('請家長開啟鏡頭'),
                ),
              ],
            ),
          ),
          true => ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                '把平板立在作業的前面或旁邊（直放、橫放都可以），\n低頭寫字時也要看得到你的臉喔！',
                style: text.titleLarge,
              ),
              const SizedBox(height: 16),
              Center(
                // 橫放時框是扁的，加寬讓預覽和直放時差不多大。
                child: SizedBox(
                  width:
                      MediaQuery.orientationOf(context) == Orientation.landscape
                      ? 420
                      : 280,
                  child: CameraFaceSensor(
                    onSample: _onSample,
                    showPreview: true,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                !_seen
                    ? '❌ 還看不到你，調整一下平板的位置'
                    : _tooSide
                    ? '⚠️ 平板有點太側邊了，往你前面移一點會更準'
                    : '✅ 位置很好！',
                textAlign: TextAlign.center,
                style: text.titleLarge?.copyWith(
                  color: !_seen
                      ? Colors.red
                      : _tooSide
                      ? Colors.orange.shade800
                      : Colors.green,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '小技巧：先低頭寫幾個字，看看是不是還是 ✅',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 24),
              Text('要讀多久？', style: text.titleLarge),
              const SizedBox(height: 8),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 15, label: Text('15 分鐘')),
                  ButtonSegment(value: 25, label: Text('25 分鐘')),
                  ButtonSegment(value: 40, label: Text('40 分鐘')),
                ],
                selected: {_minutes},
                onSelectionChanged: (v) => setState(() => _minutes = v.first),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                icon: const Icon(Icons.play_arrow, size: 32),
                label: const Text('開始讀書'),
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        StudySessionPage(duration: Duration(minutes: _minutes)),
                  ),
                ),
              ),
            ],
          ),
        },
      ),
    );
  }
}

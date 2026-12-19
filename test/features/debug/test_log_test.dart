import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kids_ai_learn/features/debug/test_log.dart';
import 'package:kids_ai_learn/features/focus/camera/face_reading.dart';
import 'package:kids_ai_learn/features/focus/camera/snapshot.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

class _FakePaths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePaths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async => '${root.path}/docs';
  @override
  Future<String?> getTemporaryPath() async => '${root.path}/tmp';
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('testlog');
    await Directory('${root.path}/tmp').create();
    PathProviderPlatform.instance = _FakePaths(root);
  });
  tearDown(() => root.delete(recursive: true));

  test('記錄畫面數字和提醒縮圖，打包成 zip，再刪除', () async {
    final log = await TestLog.start(plannedMinutes: 25, device: 'test');
    log.frame(
      const FaceSample(
        facePresent: true,
        yaw: 3.24,
        pitch: -10.5,
        leftEyeOpen: 0.123,
        rightEyeOpen: 0.9,
        box: (x: 0.3, y: 0.2, w: 0.25, h: 0.33),
      ),
      status: '寫作業中',
      baseYaw: 2,
      basePitch: -11,
    );
    log.frame(const FaceSample.none(), status: '寫作業中');
    await log.event('left_seat', jpeg: Uint8List.fromList([1, 2, 3]));
    await log.event('end');
    await log.close();

    final csv = await File('${log.dir.path}/frames.csv').readAsLines();
    expect(csv[1], startsWith('sec,clock,face,yaw'));
    expect(
      csv[2],
      contains(
        ',1,3.2,-10.5,0.12,0.90,,0.300,0.200,0.250,0.330,寫作業中,2.0,-11.0,',
      ),
    );
    expect(csv[3], contains(',0,,,,,,,,,,寫作業中,,,'));
    expect(csv[4], matches(RegExp(r'left_seat:shot_.*_left_seat\.jpg$')));
    final shots = log.dir.listSync().where((f) => f.path.endsWith('.jpg'));
    expect(shots.length, 1);

    expect(await TestLog.count(), 1);
    final zip = await TestLog.exportZip();
    final names = ZipDecoder()
        .decodeBytes(await zip!.readAsBytes())
        .files
        .map((f) => f.name)
        .toList();
    expect(names.any((n) => n.endsWith('frames.csv')), isTrue);
    expect(names.any((n) => n.endsWith('_left_seat.jpg')), isTrue);

    await TestLog.clear();
    expect(await TestLog.count(), 0);
  });

  test('縮圖：鏡頭給畫面就完成，沒給就 2 秒後放棄', () async {
    final req = SnapshotRequest();
    expect(req.wanted, isFalse);
    final f = req.take();
    expect(req.wanted, isTrue);
    req.fulfill(() => Uint8List.fromList([9]));
    expect(await f, [9]);
    expect(req.wanted, isFalse);

    final g = req.take();
    expect(await g, isNull); // 逾時
    expect(req.wanted, isFalse);
  });
}

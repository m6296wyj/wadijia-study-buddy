import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:path_provider/path_provider.dart';

import '../focus/camera/face_reading.dart';

/// 測試模式的紀錄：家長開啟後，讀書時每張畫面記一行數字，
/// 每次提醒時存一張小縮圖。只存在裝置上，家長自己匯出、自己刪除。
///
/// 用途是調整誤判；正式上架前要拿掉測試模式。
class TestLog {
  TestLog._(this.dir, this._csv, this._start);

  final Directory dir;
  final IOSink _csv;
  final DateTime _start;
  var _closed = false;

  static Future<Directory> _root() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}/testlog');
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  static Future<TestLog> start({
    required int plannedMinutes,
    required String device,
  }) async {
    final now = DateTime.now();
    final dir = Directory('${(await _root()).path}/${_stamp(now)}');
    await dir.create(recursive: true);
    final csv = File('${dir.path}/frames.csv').openWrite();
    csv.writeln('# 開始 ${now.toIso8601String()} 設定 $plannedMinutes 分鐘 $device');
    csv.writeln(
      'sec,clock,face,yaw,pitch,eye_l,eye_r,look_down,box_x,box_y,box_w,box_h,'
      'status,base_yaw,base_pitch,look_side,jaw,drift,drift_rules,event',
    );
    return TestLog._(dir, csv, now);
  }

  String _sec(DateTime t) =>
      (t.difference(_start).inMilliseconds / 1000).toStringAsFixed(1);

  static String _clock(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}:'
      '${t.second.toString().padLeft(2, '0')}';

  static String _n(double? v, [int digits = 1]) =>
      v == null ? '' : v.toStringAsFixed(digits);

  /// 每張畫面一行。
  void frame(
    FaceSample s, {
    required String status,
    double? baseYaw,
    double? basePitch,
    double? drift,
    Set<String> driftRules = const {},
  }) {
    if (_closed) return;
    final now = DateTime.now();
    final b = s.box;
    _csv.writeln(
      [
        _sec(now),
        _clock(now),
        s.facePresent ? 1 : 0,
        _n(s.yaw),
        _n(s.pitch),
        _n(s.leftEyeOpen, 2),
        _n(s.rightEyeOpen, 2),
        _n(s.lookDown, 2),
        _n(b?.x, 3),
        _n(b?.y, 3),
        _n(b?.w, 3),
        _n(b?.h, 3),
        status,
        _n(baseYaw),
        _n(basePitch),
        _n(s.lookSide, 2),
        _n(s.jawOpen, 2),
        _n(drift),
        driftRules.join('+'),
        '',
      ].join(','),
    );
  }

  /// 提醒、休息、結束等事件。有縮圖就存成 JPEG，檔名寫在這一行。
  Future<void> event(String name, {Uint8List? jpeg}) async {
    if (_closed) return;
    final now = DateTime.now();
    var note = name;
    if (jpeg != null) {
      final file = 'shot_${_sec(now).replaceAll('.', '_')}_$name.jpg';
      await File('${dir.path}/$file').writeAsBytes(jpeg);
      note = '$name:$file';
    }
    // 跟畫面那一行一樣多欄，事件寫在最後一欄。
    _csv.writeln('${_sec(now)},${_clock(now)},${',' * 17}$note');
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _csv.flush();
    await _csv.close();
  }

  /// 存了幾次讀書的測試紀錄。
  static Future<int> count() async {
    final root = await _root();
    if (!await root.exists()) return 0;
    return root.list().where((e) => e is Directory).length;
  }

  /// 把全部測試紀錄打包成一個 zip（放在暫存資料夾），給家長分享出去。
  static Future<File?> exportZip() async {
    final root = await _root();
    if (!await root.exists()) return null;
    final tmp = await getTemporaryDirectory();
    final zip = File('${tmp.path}/讀書小幫手測試紀錄_${_stamp(DateTime.now())}.zip');
    final encoder = ZipFileEncoder()..create(zip.path);
    await encoder.addDirectory(root, includeDirName: false);
    await encoder.close();
    return zip;
  }

  /// 刪除全部測試紀錄（包含縮圖）。
  static Future<void> clear() async {
    final root = await _root();
    if (await root.exists()) await root.delete(recursive: true);
  }
}

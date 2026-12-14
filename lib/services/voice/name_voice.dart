import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 家裡的語音合成主機（粟01）。只在同一個 Wi-Fi 才連得到，不需要金鑰。
const nameVoiceHost = 'http://192.168.168.66:8080/v1/audio/speech';
const nameVoice = '粟01';
const nameVoiceSpeed = 0.9;

/// 有名字的提醒句。{n} 換成孩子的暱稱；沒列出的句子沿用內建語音。
const namedLines = <String, String>{
  'start': '{n}，開始讀書囉！先寫第一題給小幫手看看吧，加油！',
  'looking_around': '{n}要專心一點喔！我們回來寫作業吧！',
  'left_seat': '{n}，你去哪裡了呢？要回來繼續寫作業喔！',
  'sleepy': '{n}，是不是有點累了？伸個懶腰，再繼續加油！',
  'still_away': '{n}，小幫手還在等你喔，快回來吧！',
  'welcome_back': '{n}太棒了，繼續加油！',
  'finish': '時間到！{n}今天好認真，真棒！',
};

String namedText(String id, String name) =>
    namedLines[id]!.replaceAll('{n}', name);

/// 暱稱只能是 1～6 個中文字或英文字母；不合格回傳 null。
String? cleanNickname(String raw) {
  final s = raw.trim();
  if (s.isEmpty || s.length > 6) return null;
  if (!RegExp(r'^[一-鿿A-Za-z]+$').hasMatch(s)) return null;
  return s;
}

class NameVoiceException implements Exception {
  NameVoiceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 用孩子的暱稱即時產生提醒語音，存在平板上（離線播放）。
///
/// 只把「暱稱＋提醒句」送到家裡的語音主機，不送到網路上其他地方。
/// 家長清除暱稱時，語音檔一起刪除。
class NameVoice {
  static Future<Directory> _dir() async {
    final base = await getApplicationSupportDirectory();
    return Directory('${base.path}/name_voice');
  }

  /// 已錄好的提醒句檔案（id → 檔案路徑）。
  static Future<Map<String, String>> files() async {
    final dir = await _dir();
    final out = <String, String>{};
    for (final id in namedLines.keys) {
      final f = File('${dir.path}/$id.wav');
      if (await f.exists()) out[id] = f.path;
    }
    return out;
  }

  /// 產生全部提醒句。先錄到暫存資料夾，全部成功才換掉舊的。
  static Future<void> generate(
    String name, {
    void Function(int done, int total)? onProgress,
  }) async {
    final dir = await _dir();
    final tmp = Directory('${dir.path}_new');
    if (await tmp.exists()) await tmp.delete(recursive: true);
    await tmp.create(recursive: true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    var done = 0;
    final total = namedLines.length;
    onProgress?.call(0, total);
    try {
      // 兩句兩句同時錄，比一句一句快。
      final ids = namedLines.keys.toList();
      for (var i = 0; i < ids.length; i += 2) {
        await Future.wait(
          ids.skip(i).take(2).map((id) async {
            final wav = await _speak(client, namedText(id, name));
            await File('${tmp.path}/$id.wav').writeAsBytes(wav);
            onProgress?.call(++done, total);
          }),
        );
      }
      if (await dir.exists()) await dir.delete(recursive: true);
      await tmp.rename(dir.path);
    } on SocketException {
      throw NameVoiceException('連不到家裡的語音主機，請在家裡的 Wi-Fi 再試一次');
    } on TimeoutException {
      throw NameVoiceException('語音主機太久沒回應，請稍後再試');
    } finally {
      client.close(force: true);
      if (await tmp.exists()) await tmp.delete(recursive: true);
    }
  }

  static Future<List<int>> _speak(HttpClient client, String text) async {
    final req = await client.postUrl(Uri.parse(nameVoiceHost));
    req.headers.contentType = ContentType.json;
    req.add(
      utf8.encode(
        jsonEncode({
          'input': text,
          'voice': nameVoice,
          'speed': nameVoiceSpeed,
        }),
      ),
    );
    final res = await req.close().timeout(const Duration(seconds: 90));
    final bytes = await res
        .fold<List<int>>(<int>[], (a, b) => a..addAll(b))
        .timeout(const Duration(seconds: 90));
    if (res.statusCode != 200 || bytes.length < 1000) {
      throw NameVoiceException('語音主機出了點問題（${res.statusCode}），請稍後再試');
    }
    return bytes;
  }

  static Future<void> clear() async {
    final dir = await _dir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}

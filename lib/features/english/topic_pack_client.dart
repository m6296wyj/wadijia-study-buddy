import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/config/app_config.dart';
import 'topic_pack.dart';

/// 給孩子看的錯誤訊息。
class TopicPackError implements Exception {
  const TopicPackError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// 呼叫自己的後端產生主題包。只送出主題文字，不送任何孩子的資料。
class TopicPackClient {
  TopicPackClient({String? baseUrl, String? token})
    : _base = baseUrl ?? AppConfig.kidsApiUrl,
      _token = token ?? AppConfig.kidsAppToken;

  final String _base;
  final String _token;

  /// 孩子打字的主題。
  Future<TopicPack> fetch(String text) => _post({'text': text});

  /// 孩子說的話（WAV）。後端理解後產生主題包，錄音不保存。
  Future<TopicPack> fetchVoice(Uint8List wav) =>
      _post({'audio': base64Encode(wav), 'format': 'wav'});

  Future<TopicPack> _post(Map<String, Object> payload) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.postUrl(Uri.parse('$_base/v1/kids/topic-pack'));
      req.headers
        ..contentType = ContentType.json
        ..set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      req.add(utf8.encode(jsonEncode(payload)));
      final res = await req.close().timeout(const Duration(seconds: 160));
      final body = await res.transform(utf8.decoder).join();
      final Object? data;
      try {
        data = jsonDecode(body);
      } on FormatException {
        throw const TopicPackError('小幫手現在有點忙，等一下再試試看');
      }
      if (data is! Map<String, dynamic>) {
        throw const TopicPackError('小幫手現在有點忙，等一下再試試看');
      }
      if (res.statusCode == 200) {
        try {
          return TopicPack.fromJson(data);
        } on Object {
          throw const TopicPackError('小幫手準備的內容怪怪的，換一個主題試試看');
        }
      }
      throw TopicPackError(switch (data['error']) {
        'unsuitable' => '這個主題不太適合，換一個生活中的地方或活動吧！',
        'too_long' => '說短一點，例如「圖書館」「動物園」',
        'empty' => '先說說看你想學什麼',
        'daily_limit' => '今天學了好多新主題，明天再來吧！',
        'no_speech' => '小幫手沒聽清楚，再說一次好嗎？',
        'voice_unavailable' => '小幫手的耳朵還在準備中，先用打字的喔',
        _ => '小幫手現在有點忙，等一下再試試看',
      });
    } on TopicPackError {
      rethrow;
    } on Object {
      throw const TopicPackError('連不上小幫手，請家長檢查一下網路');
    } finally {
      client.close(force: true);
    }
  }
}

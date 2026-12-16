import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 寫完作業後的海洋小獎勵：可以餵魚、看四個表演。
///
/// 畫面是 `assets/ocean/` 裡的 2.5D 網頁（Canvas，圖片都在 app 裡，不連網），
/// 用 WebView 從 app 內建檔案載入。只在結束畫面進來，讀書中不會出現。
///
/// WebView 上面不疊任何 Flutter 元件：iPhone 實機上，Flutter 元件疊在
/// WebView 上會讓畫面一直閃。返回鍵畫在網頁裡，按下時經由 `OceanApp`
/// 通道通知這裡關掉頁面。
class OceanPage extends StatefulWidget {
  const OceanPage({super.key});

  @override
  State<OceanPage> createState() => _OceanPageState();
}

class _OceanPageState extends State<OceanPage> {
  late final WebViewController _web;

  @override
  void initState() {
    super.initState();
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFF6EFE2))
      ..addJavaScriptChannel(
        'OceanApp',
        onMessageReceived: (m) {
          if (m.message == 'back' && mounted) Navigator.maybePop(context);
        },
      )
      // 只開 app 自己的檔案，不讓頁面跳到任何外部網址。
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (r) => r.url.startsWith('file:')
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
        ),
      )
      ..loadFlutterAsset('assets/ocean/index.html');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6EFE2),
      body: WebViewWidget(controller: _web),
    );
  }
}

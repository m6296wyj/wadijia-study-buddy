import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

/// 測試模式：向鏡頭要「下一張畫面」的小縮圖。
///
/// 只在家長開啟測試模式時使用；平常鏡頭畫面分析完就丟掉，不會走到這裡。
class SnapshotRequest {
  Completer<Uint8List?>? _pending;

  bool get wanted => _pending != null;

  /// 要一張縮圖。鏡頭 2 秒內沒給就回 null。
  Future<Uint8List?> take() {
    final c = _pending ??= Completer<Uint8List?>();
    return c.future.timeout(
      const Duration(seconds: 2),
      onTimeout: () {
        if (identical(_pending, c)) _pending = null;
        return null;
      },
    );
  }

  /// 鏡頭收到畫面時呼叫：在相機緩衝區被重用前就轉成 JPEG。
  void fulfill(Uint8List? Function() make) {
    final c = _pending;
    if (c == null) return;
    _pending = null;
    Uint8List? jpg;
    try {
      jpg = make();
    } catch (_) {
      jpg = null;
    }
    if (!c.isCompleted) c.complete(jpg);
  }
}

/// 縮圖的長邊（像素）。小到只看得出姿勢，不是清楚的照片。
const thumbnailLongSide = 160;

/// 把相機畫面縮成長邊 [thumbnailLongSide] 的 JPEG，轉到臉朝上的方向。
Uint8List? thumbnailJpeg(CameraImage image, int rotationDegrees) {
  final w = image.width, h = image.height;
  if (w == 0 || h == 0) return null;
  final step = (w > h ? w : h) / thumbnailLongSide;
  final tw = (w / step).floor(), th = (h / step).floor();
  final out = img.Image(width: tw, height: th);

  if (Platform.isIOS) {
    // BGRA8888，一個平面。
    final p = image.planes.first;
    final b = p.bytes, row = p.bytesPerRow;
    for (var y = 0; y < th; y++) {
      final sy = (y * step).floor();
      for (var x = 0; x < tw; x++) {
        final i = sy * row + (x * step).floor() * 4;
        out.setPixelRgb(x, y, b[i + 2], b[i + 1], b[i]);
      }
    }
  } else {
    // NV21（或 YUV_420_888 三個平面）。
    final yp = image.planes[0];
    for (var y = 0; y < th; y++) {
      final sy = (y * step).floor();
      for (var x = 0; x < tw; x++) {
        final sx = (x * step).floor();
        final yy = yp.bytes[sy * yp.bytesPerRow + sx];
        int u, v;
        if (image.planes.length == 1) {
          final i = w * h + (sy ~/ 2) * w + (sx ~/ 2) * 2;
          v = yp.bytes[i];
          u = yp.bytes[i + 1];
        } else {
          final up = image.planes[1], vp = image.planes[2];
          final px = up.bytesPerPixel ?? 1;
          u = up.bytes[(sy ~/ 2) * up.bytesPerRow + (sx ~/ 2) * px];
          v =
              vp.bytes[(sy ~/ 2) * vp.bytesPerRow +
                  (sx ~/ 2) * (vp.bytesPerPixel ?? px)];
        }
        final c = yy - 16, d = u - 128, e = v - 128;
        int clamp(num n) => n < 0 ? 0 : (n > 255 ? 255 : n.round());
        out.setPixelRgb(
          x,
          y,
          clamp(1.164 * c + 1.596 * e),
          clamp(1.164 * c - 0.392 * d - 0.813 * e),
          clamp(1.164 * c + 2.017 * d),
        );
      }
    }
  }
  final upright = rotationDegrees % 360 == 0
      ? out
      : img.copyRotate(out, angle: rotationDegrees);
  return img.encodeJpg(upright, quality: 70);
}

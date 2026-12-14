import 'dart:math';

import 'package:flutter/material.dart';

/// 還剩幾分鐘（無條件進位：還剩 30 秒也算 1 分）。
int minutesLeft(Duration left) =>
    left <= Duration.zero ? 0 : (left.inSeconds + 59) ~/ 60;

/// 還剩的比例（1 = 剛開始，0 = 時間到）。
double remainingFraction(Duration total, Duration left) {
  if (total <= Duration.zero) return 0;
  return (left.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
}

/// 讀書中的計時：單色圓環慢慢變短，中間只寫「幾分」。
///
/// 依研究報告：看得到時間流逝的計時器能降低焦慮；不顯示跳動的秒數，
/// 最後幾分鐘也不變紅、不閃爍。
class CalmTimer extends StatelessWidget {
  const CalmTimer({
    super.key,
    required this.total,
    required this.left,
    this.paused = false,
    this.size = 260,
  });

  final Duration total;
  final Duration left;
  final bool paused;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ring = paused
        ? scheme.outline
        : scheme.primary.withValues(alpha: 0.75);
    final textColor = scheme.onSurface.withValues(alpha: 0.7);
    final minutes = minutesLeft(left);
    return Semantics(
      label: paused ? '休息中，還剩 $minutes 分鐘' : '還剩 $minutes 分鐘',
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _RingPainter(
            fraction: remainingFraction(total, left),
            color: ring,
            track: scheme.onSurface.withValues(alpha: 0.08),
          ),
          child: Center(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$minutes',
                    style: TextStyle(
                      fontSize: size * 0.26,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  TextSpan(
                    text: ' 分',
                    style: TextStyle(fontSize: size * 0.1),
                  ),
                ],
              ),
              style: TextStyle(color: textColor),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.track,
  });

  final double fraction;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.07;
    final rect = Offset.zero & size;
    final arc = rect.deflate(stroke / 2);
    canvas.drawArc(
      arc,
      0,
      2 * pi,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );
    if (fraction <= 0) return;
    canvas.drawArc(
      arc,
      -pi / 2,
      2 * pi * fraction,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fraction != fraction || old.color != color || old.track != track;
}

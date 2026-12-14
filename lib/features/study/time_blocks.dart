import 'package:flutter/material.dart';

/// 每一塊代表幾分鐘。
const blockMinutes = 5;

/// 每一塊還剩多少（1 = 滿，0 = 用完）。用完的在左邊，還沒用的在右邊。
///
/// 兒童對「還剩 12:34」這種數字比較難感受；看到「還剩幾塊」比較具體
/// （研究顯示看得到時間流逝的計時器能降低焦慮、減少分心行為）。
List<double> blockFills(Duration total, Duration left) {
  const block = Duration(minutes: blockMinutes);
  final count = (total.inSeconds / block.inSeconds).ceil();
  final used = total - left;
  return [
    for (var i = 0; i < count; i++)
      (1 - (used.inSeconds - i * block.inSeconds) / block.inSeconds).clamp(
        0.0,
        1.0,
      ),
  ];
}

/// 用區塊顯示剩下的時間：每 5 分鐘一塊，時間到一塊就消失一塊。
class TimeBlocks extends StatelessWidget {
  const TimeBlocks({
    super.key,
    required this.total,
    required this.left,
    this.paused = false,
  });

  final Duration total;
  final Duration left;
  final bool paused;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fills = blockFills(total, left);
    final color = paused ? scheme.outline : scheme.primary;
    return Semantics(
      label: '還剩 ${left.inMinutes + (left.inSeconds % 60 > 0 ? 1 : 0)} 分鐘',
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final fill in fills)
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.bottomCenter,
              // 正在用的這一塊從上往下慢慢變少。
              child: FractionallySizedBox(
                heightFactor: fill,
                widthFactor: 1,
                child: ColoredBox(color: color),
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'ui.dart';

/// 달마다 쓴 양 — 보고 있는 달만 진하게. 막대를 누르면 그달 숫자를 보인다.
class UsageBars extends StatefulWidget {
  final String title;
  final String unit;
  final List<({String month, double value})> data; // 옛 달부터
  final String month;
  const UsageBars({super.key, required this.title, required this.unit, required this.data, required this.month});

  @override
  State<UsageBars> createState() => _UsageBarsState();
}

class _UsageBarsState extends State<UsageBars> {
  static const _height = 96.0;
  String? _picked;

  @override
  void didUpdateWidget(covariant UsageBars old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final top = data.fold(0.0, (m, d) => d.value > m ? d.value : m);
    final at = data.indexWhere((d) => d.month == (_picked ?? widget.month));
    if (top <= 0 || at < 0) return const SizedBox.shrink();
    final now = data[at];
    final before = at > 0 ? data[at - 1].value : null;
    final diff = before == null ? null : now.value - before;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(child: Text('${widget.title} · ${shortMonth(now.month)}', style: BillyText.body.copyWith(color: BillyColors.textSecondary))),
        Text('${num2(now.value)}${widget.unit}', style: BillyText.money(17)),
      ]),
      if (diff != null)
        Text(diff.abs() < 0.01 ? '전달과 같음' : '전달보다 ${num2(diff.abs())}${widget.unit} ${diff > 0 ? '많음' : '적음'}',
            textAlign: TextAlign.right, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
      const SizedBox(height: BillySpace.md),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (final d in data)
          Expanded(
            child: Semantics(
              button: true,
              label: '${monthLabel(d.month)} ${num2(d.value)}${widget.unit}',
              excludeSemantics: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _picked = d.month),
                child: MouseRegion(
                  onEnter: (_) => setState(() => _picked = d.month),
                  onExit: (_) => setState(() => _picked = null),
                  child: Column(children: [
                    SizedBox(
                      height: _height,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 20,
                          height: d.value <= 0 ? 2 : (_height * d.value / top).clamp(3, _height),
                          decoration: BoxDecoration(
                            color: d.month == now.month ? BillyColors.primary : BillyColors.barMuted,
                            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: BillySpace.xs),
                    Text('${int.parse(d.month.substring(4))}월',
                        maxLines: 1, softWrap: false, overflow: TextOverflow.visible,
                        style: BillyText.tiny.copyWith(
                            fontWeight: d.month == now.month ? FontWeight.w700 : FontWeight.w400,
                            color: d.month == now.month ? BillyColors.textPrimary : BillyColors.textHint)),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    ]);
  }
}

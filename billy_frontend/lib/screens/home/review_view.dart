import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/format.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// 금액 확인·확정. 서버가 요금표대로 계산한 호실별 금액(쓰기 없음)을 보고 확정한다.
/// 확정하면 그 금액이 명세서로 저장된다(앱에서 보는 금액 = 명세서 금액).
class ReviewView extends StatefulWidget {
  final String month;
  final double? legacyTotal; // 예전 앱에서 저장한 달의 합계
  final VoidCallback onIssued;
  const ReviewView({super.key, required this.month, this.legacyTotal, required this.onIssued});

  @override
  State<ReviewView> createState() => _ReviewViewState();
}

class _ReviewViewState extends State<ReviewView> {
  PreviewV2? _preview;
  Object? _error;
  bool _loading = true;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant ReviewView old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _load();
  }

  Future<void> _load() async {
    final p = context.read<AppProvider>();
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await p.api.previewMonth(p.buildingId!, widget.month);
      if (!mounted || seq != _seq) return;
      setState(() {
        _preview = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e;
        _loading = false;
      });
    }
  }

  bool _issuing = false;

  /// 확정할 수 있는지 — 다시 계산 중이거나 계산이 실패했으면 화면의 옛 금액으로 확정하지 않게 막는다.
  bool get _canIssue {
    final pv = _preview;
    return !_issuing && !_loading && _error == null && pv != null && !pv.hasErrors && pv.units.isNotEmpty;
  }

  Future<void> _issue() async {
    final pv = _preview;
    if (!_canIssue || pv == null) return;
    final again = pv.issuedCount > 0;
    final ok = await confirmAction(
      context,
      title: again ? '다시 확정할까요?' : '${shortMonth(widget.month)}을 확정할까요?',
      message: again
          ? '이미 확정된 달입니다. 다시 확정하면 명세서 금액이 지금 계산으로 바뀝니다(입금 기록은 남습니다).'
          : '호실 ${pv.units.length}곳, 합계 ${wonText(pv.total)}을 명세서로 저장합니다. 나중에 다시 확정할 수 있습니다.',
      ok: again ? '다시 확정' : '확정',
    );
    if (!ok || !mounted) return;
    final p = context.read<AppProvider>();
    setState(() => _issuing = true);
    try {
      await p.api.issueMonth(p.buildingId!, widget.month);
      if (!mounted) return;
      showSnack(context, '${shortMonth(widget.month)} 명세서 ${pv.units.length}장을 확정했습니다');
      widget.onIssued();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    } finally {
      if (mounted) setState(() => _issuing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pv = _preview;
    final last = pv == null || pv.lastTotals.isEmpty ? null : pv.lastTotals.values.fold(0.0, (s, v) => s + v);
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.xl, BillySpace.gutter, BillySpace.xl),
              children: [
                ContentWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_loading && pv == null)
                        const LoadingView()
                      else if (_error != null)
                        ErrorBanner(message: '계산하지 못했습니다: ${errorText(_error!)}', onRetry: _load)
                      else if (pv != null) ...[
                        if (pv.units.isNotEmpty)
                          BigTotal(
                            amount: pv.total,
                            caption: [
                              if (last != null) '지난달보다 ${pv.total - last >= 0 ? '+' : ''}${wonText(pv.total - last)}',
                              if (widget.legacyTotal != null) '예전 앱에 저장한 합계 ${wonText(widget.legacyTotal!)}',
                              if (pv.issuedCount > 0) '이미 확정한 달입니다',
                            ],
                          ),
                        IssueList(pv.issues),
                        for (final u in pv.units) UnitBillCard(bill: u, lastTotal: pv.lastTotals[u.unitNumber]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        BottomAction(label: pv != null && pv.issuedCount > 0 ? '다시 확정하기' : '확정하기', onPressed: _canIssue ? _issue : null),
      ],
    );
  }
}

/// 화면 맨 위 합계 한 줄 — 금액·명세서 화면이 같이 쓴다.
class BigTotal extends StatelessWidget {
  final double amount;
  final List<String> caption;
  const BigTotal({super.key, required this.amount, this.caption = const []});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: BillySpace.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          MoneyText(amount, size: 36),
          for (final c in caption) Text(keepAll(c), style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
        ]),
      );
}

/// 호실 하나의 금액 줄 — 펼치면 묶음별 항목·소계. 미리보기·확정 명세서에서 같이 쓴다.
class UnitBillCard extends StatelessWidget {
  final UnitBill bill;
  final double? lastTotal;
  final Widget? trailing;
  final Widget? footer; // 펼친 내역 맨 아래(명세서: 입금 기록 단추)
  final List<String>? info; // 이름 아래 줄. 없으면 면적·사용량
  const UnitBillCard({super.key, required this.bill, this.lastTotal, this.trailing, this.footer, this.info});

  @override
  Widget build(BuildContext context) {
    final delta = lastTotal == null ? null : bill.total - lastTotal!;
    final under = info ??
        [
          if (bill.usageElectricity > 0) '전기 ${num2(bill.usageElectricity)}kWh',
          if (bill.usageWater > 0) '수도 ${num2(bill.usageWater)}m³',
          if (delta != null) '지난달보다 ${delta >= 0 ? '+' : ''}${wonText(delta)}',
        ];
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: BillyColors.surface),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(vertical: 2),
          childrenPadding: const EdgeInsets.only(bottom: BillySpace.lg),
          title: Text(bill.title, style: BillyText.bodyStrong, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: under.isEmpty ? null : DotLine(under),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 112, child: MoneyText(bill.total, size: 17)),
            if (trailing != null) ...[const SizedBox(width: BillySpace.sm), trailing!],
          ]),
          children: [
            for (final g in bill.groups) ...[
              Padding(
                padding: const EdgeInsets.only(top: BillySpace.sm, bottom: BillySpace.xs),
                child: Row(children: [
                  Expanded(child: Text(g.label, style: BillyText.captionStrong)),
                  SizedBox(width: 110, child: MoneyText(g.amount, size: 15)),
                ]),
              ),
              for (final l in bill.lines.where((l) => l.group == g.group))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Expanded(
                      child: Text(l.hidden ? '${l.label} (명세서에 안 보임)' : l.label,
                          style: BillyText.caption.copyWith(color: l.hidden ? BillyColors.textHint : BillyColors.textPrimary)),
                    ),
                    SizedBox(width: 110, child: MoneyText(l.amount, size: 15, weight: FontWeight.w400, color: l.hidden ? BillyColors.textHint : BillyColors.textPrimary)),
                  ]),
                ),
            ],
            if (footer != null) Padding(padding: const EdgeInsets.only(top: BillySpace.md), child: footer!),
          ],
        ),
      ),
    );
  }
}

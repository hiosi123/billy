import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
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
  Map<int, UnitBill> _last = {}; // 지난달 명세서 — 무엇이 달라졌는지 견준다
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
      final (r, last) = await (
        p.api.previewMonth(p.buildingId!, widget.month),
        // 지난달을 못 불러와도 이번 달 금액은 본다
        p.api.getStatements(p.buildingId!, MonthStepper.shift(widget.month, -1)).catchError((_) => <UnitBill>[]),
      ).wait;
      if (!mounted || seq != _seq) return;
      setState(() {
        _preview = r;
        _last = {for (final u in last) u.unitNumber: u};
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() {
        _error = e is ParallelWaitError ? ((e.errors as (AsyncError?, AsyncError?)).$1?.error ?? e) : e;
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
          : '호실 ${pv.units.length}곳, 합계 ${wonText(pv.due)}을 명세서로 저장합니다. 나중에 다시 확정할 수 있습니다.',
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
    final last = pv == null || _last.isEmpty ? null : _last.values.fold(0.0, (s, v) => s + v.due);
    final odd = pv == null ? 0 : pv.units.where((u) => BillChange.of(u, _last[u.unitNumber])?.big ?? false).length;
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
                            amount: pv.due,
                            caption: [
                              if (last != null) '지난달보다 ${moreOrLess(pv.due - last)}',
                              if (last != null) odd > 0 ? '$odd곳이 지난달과 많이 다릅니다. 확정하기 전에 봐 주세요' : '지난달과 많이 다른 곳은 없습니다',
                              if (widget.legacyTotal != null) '예전 앱에 저장한 합계 ${wonText(widget.legacyTotal!)}',
                              if (pv.issuedCount > 0) '이미 확정한 달입니다',
                            ],
                          ),
                        IssueList(pv.issues),
                        for (final u in pv.units) UnitBillCard(bill: u, last: _last[u.unitNumber]),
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

/// 지난달과 견준 변화 — 금액 차이와, 그 차이를 가장 크게 만든 묶음.
class BillChange {
  final double amount;
  final (String, double)? cause;
  final bool big;
  const BillChange._(this.amount, this.cause, this.big);

  /// 이만큼(비율과 금액 둘 다) 달라지면 한 번 더 보게 한다.
  static const _ratio = 0.15;
  static const _least = 50000;

  static BillChange? of(UnitBill now, UnitBill? last) {
    if (last == null) return null;
    final d = now.due - last.due;
    final before = {for (final g in last.groups) g.group: g.amount};
    (String, double)? cause;
    for (final g in now.groups) {
      final diff = g.amount - (before[g.group] ?? 0);
      if (diff.sign == d.sign && diff.abs() > (cause?.$2.abs() ?? 0)) cause = (g.label.replaceFirst(RegExp(r'[료비]$'), ''), diff);
    }
    return BillChange._(d, cause, d.abs() >= _least && d.abs() >= last.due * _ratio);
  }
}

/// '91,000원 더' · '3,000원 덜' · '그대로'
String moreOrLess(double d) => d.round() == 0 ? '그대로' : '${wonText(d.abs())} ${d > 0 ? '많음' : '적음'}';

/// 확정 전 호실 한 줄 — 지난달과의 차이와 까닭. 펼치면 항목별 금액.
class UnitBillCard extends StatelessWidget {
  final UnitBill bill;
  final UnitBill? last;
  const UnitBillCard({super.key, required this.bill, this.last});

  @override
  Widget build(BuildContext context) {
    final change = BillChange.of(bill, last);
    final cause = change?.cause;
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: BillyColors.surface),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(vertical: 2),
          childrenPadding: const EdgeInsets.only(bottom: BillySpace.lg),
          title: Row(children: [
            Expanded(child: Text(bill.title, style: BillyText.body, maxLines: 1, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: BillySpace.sm),
            MoneyText(bill.due, size: 18),
          ]),
          subtitle: change == null
              ? null
              : Text(
                  keepAll('지난달보다 ${moreOrLess(change.amount)}${change.big && cause != null ? ' (${cause.$1} ${moreOrLess(cause.$2)})' : ''}'),
                  style: BillyText.caption.copyWith(color: change.big ? BillyColors.warning : BillyColors.textSecondary)),
          children: [BillLines(bill)],
        ),
      ),
    );
  }
}

/// 묶음별 항목과 소계. 확정 전 금액과 호실 화면이 같이 쓴다.
class BillLines extends StatelessWidget {
  final UnitBill bill;
  const BillLines(this.bill, {super.key});

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final g in bill.groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: BillySpace.md, bottom: BillySpace.xs),
            child: Row(children: [
              Expanded(child: Text(g.label, style: BillyText.bodyStrong)),
              MoneyText(g.amount, size: 16),
            ]),
          ),
          for (final l in bill.lines.where((l) => l.group == g.group))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(
                  child: Text(l.hidden ? '${l.label} (명세서에 안 보임)' : l.label,
                      style: BillyText.caption.copyWith(color: l.hidden ? BillyColors.textHint : BillyColors.textSecondary)),
                ),
                MoneyText(l.amount, size: 15, weight: FontWeight.w400, color: l.hidden ? BillyColors.textHint : BillyColors.textPrimary),
              ]),
            ),
        ],
      ]);
}

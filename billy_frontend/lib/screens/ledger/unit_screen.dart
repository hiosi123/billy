import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/shell.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/payment_sheet.dart';
import '../../widgets/ui.dart';
import '../../widgets/usage_bars.dart';
import '../home/review_view.dart' show BillChange, BillLines, moreOrLess;

/// 호실 하나 — '이번 달 왜 이렇게 나왔어요?' 에 답하는 화면. 낼 돈, 지난달과의 차이, 쓴 양, 항목, 지난 달들.
class UnitScreen extends StatefulWidget {
  final int unitNumber;
  final String? month;
  const UnitScreen({super.key, required this.unitNumber, this.month});

  @override
  State<UnitScreen> createState() => _UnitScreenState();
}

class _UnitScreenState extends State<UnitScreen> {
  static const _months = 12;
  LedgerV2? _ledger;
  UnitBill? _bill; // 항목 줄까지 있는 그달 명세서
  late String? _month = widget.month;
  Object? _error;
  int _seq = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant UnitScreen old) {
    super.didUpdateWidget(old);
    if (old.unitNumber != widget.unitNumber || old.month != widget.month) {
      _month = widget.month;
      _load();
    }
  }

  Future<void> _load() async {
    final p = context.read<AppProvider>();
    final bid = p.buildingId!;
    final seq = ++_seq;
    setState(() => _error = null);
    try {
      final ledger = await p.api.getLedger(bid);
      final month = _month ?? ledger.statements.where((s) => s.unitNumber == widget.unitNumber).firstOrNull?.month;
      final bill = month == null ? null : (await p.api.getStatements(bid, month)).where((s) => s.unitNumber == widget.unitNumber).firstOrNull;
      if (!mounted || seq != _seq) return;
      setState(() {
        _ledger = ledger;
        _month = month;
        _bill = bill;
      });
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    }
  }

  Future<void> _pay() async {
    if (await openPayment(context, _bill!) != null && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final bid = context.watch<AppProvider>().buildingId;
    final b = _bill;
    final ledger = _ledger;
    return Scaffold(
      appBar: buildingAppBar(context, b?.title ?? '${widget.unitNumber}호', back: '/b/$bid'),
      body: _error != null
          ? Padding(
              padding: const EdgeInsets.all(BillySpace.gutter),
              child: Align(alignment: Alignment.topCenter, child: ErrorBanner(message: '불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load)))
          : ledger == null
              ? const LoadingView()
              : b == null
                  ? const EmptyView(icon: Icons.receipt_long_outlined, message: '아직 확정한 명세서가 없습니다.')
                  : Column(children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.md, BillySpace.gutter, BillySpace.xl),
                          children: [ContentWidth(child: _body(b, ledger))],
                        ),
                      ),
                      BottomAction(label: b.paidAmount > 0 ? '입금 기록 고치기' : '입금 기록하기', onPressed: _pay),
                    ]),
    );
  }

  Widget _body(UnitBill b, LedgerV2 ledger) {
    final mine = [for (final s in ledger.statements) if (s.unitNumber == widget.unitNumber) s];
    final last = mine.where((s) => s.month == MonthStepper.shift(b.month, -1)).firstOrNull;
    final change = BillChange.of(b, last);
    // 맨 처음 달은 견줄 지침이 없어 사용량이 0 이다 — 빼고 보인다
    final used = [for (final u in ledger.usage) if (u.unitNumber == widget.unitNumber && u.month.compareTo(b.month) <= 0) u]
        .skipWhile((u) => u.electricity <= 0 && u.water <= 0)
        .toList();
    final recent = used.length > _months ? used.sublist(used.length - _months) : used;
    final others = [for (final s in mine) if (s.month != b.month) s];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(monthLabel(b.month), style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
      Align(alignment: Alignment.centerLeft, child: MoneyText(b.due, size: 36)),
      const SizedBox(height: BillySpace.xs),
      Text(
        b.paid
            ? '받음${b.paidAt == null ? '' : ' · ${_day(b.paidAt!)}'}'
            : b.partlyPaid
                ? '${wonText(b.unpaid)} 남음 · ${wonText(b.paidAmount)} 받음'
                : '아직 받지 못함${b.dueOn == null ? '' : b.overdue ? ' · 기한 ${_day(b.dueOn!)} 지남' : ' · 기한 ${_day(b.dueOn!)}'}',
        style: BillyText.bodyStrong.copyWith(color: b.paid ? BillyColors.success : b.overdue ? BillyColors.error : BillyColors.textPrimary),
      ),
      if ((b.memo ?? '').isNotEmpty) Text(b.memo!, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
      if (b.slips.isNotEmpty) ...[
        const SizedBox(height: BillySpace.lg),
        BillyCard(
          child: Column(children: [
            for (final (label, amount) in b.slips)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [Expanded(child: Text('$label 고지서', style: BillyText.body)), MoneyText(amount, size: 16)]),
              ),
          ]),
        ),
      ],
      if (change != null) ...[
        SectionTitle('지난달보다 ${moreOrLess(change.amount)}'),
        for (final g in b.groups)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(child: Text(g.label, style: BillyText.body.copyWith(color: BillyColors.textSecondary))),
              Text(moreOrLess(g.amount - (last!.groups.where((x) => x.group == g.group).firstOrNull?.amount ?? 0)), style: BillyText.body),
            ]),
          ),
      ],
      if (recent.any((u) => u.electricity > 0 || u.water > 0)) const SectionTitle('쓴 양'),
      UsageBars(title: '전기', unit: 'kWh', month: b.month, data: [for (final u in recent) (month: u.month, value: u.electricity)]),
      const SizedBox(height: BillySpace.xl),
      UsageBars(title: '수도', unit: 'm³', month: b.month, data: [for (final u in recent) (month: u.month, value: u.water)]),
      const SizedBox(height: BillySpace.md),
      const SectionTitle('항목별 금액'),
      BillLines(b),
      if (b.total.round() != b.due.round())
        Padding(
          padding: const EdgeInsets.only(top: BillySpace.sm),
          child: Text(keepAll('고지서에는 끝자리를 버린 금액이 찍힙니다.'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
        ),
      if (others.isNotEmpty) ...[
        const SizedBox(height: BillySpace.md),
        const SectionTitle('다른 달'),
        for (final s in others)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(monthLabel(s.month), style: BillyText.body),
            subtitle: s.paid ? null : Text(s.partlyPaid ? '${wonText(s.unpaid)} 남음' : '아직 받지 못함', style: BillyText.caption.copyWith(color: BillyColors.warning)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              MoneyText(s.due, size: 16),
              const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
            ]),
            onTap: () => context.replace('/b/${context.read<AppProvider>().buildingId}/unit/${widget.unitNumber}?m=${s.month}'),
          ),
      ],
    ]);
  }

  static String _day(String d) {
    final t = DateTime.parse(d);
    return '${t.month}월 ${t.day}일';
  }
}

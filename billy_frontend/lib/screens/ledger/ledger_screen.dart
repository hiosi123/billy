import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/shell.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/ui.dart';

/// 지난 달들 — 아직 못 받은 돈을 호실별로 모아 보고, 달을 골라 들어간다.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  LedgerV2? _ledger;
  Object? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final p = context.read<AppProvider>();
    setState(() => _error = null);
    try {
      final r = await p.api.getLedger(p.buildingId!);
      if (mounted) setState(() => _ledger = r);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bid = context.watch<AppProvider>().buildingId;
    final all = _ledger?.statements ?? const <UnitBill>[];
    final byUnit = <int, List<UnitBill>>{};
    for (final s in _ledger?.owing ?? const <UnitBill>[]) {
      (byUnit[s.unitNumber] ??= []).add(s);
    }
    double sum(List<UnitBill> l) => l.fold(0.0, (a, s) => a + s.unpaid);
    // 기한이 지난 호실부터, 그다음은 많이 남은 순
    int late(List<UnitBill> l) => l.any((s) => s.overdue) ? 0 : 1;
    final owing = byUnit.values.toList()..sort((a, b) => late(a) != late(b) ? late(a) - late(b) : sum(b).compareTo(sum(a)));
    final tracking = _ledger?.trackedFrom != null;
    final months = <String, List<UnitBill>>{};
    for (final s in all) {
      (months[s.month] ??= []).add(s);
    }
    return Scaffold(
      appBar: buildingAppBar(context, '지난 달들', back: '/b/$bid', content: BillySpace.wideContent),
      body: _error != null
          ? Padding(
              padding: const EdgeInsets.all(BillySpace.gutter),
              child: Align(alignment: Alignment.topCenter, child: ErrorBanner(message: '불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load)))
          : _ledger == null
              ? const LoadingView()
              : all.isEmpty
                  ? const EmptyView(icon: Icons.receipt_long_outlined, message: '아직 확정한 달이 없습니다.')
                  : SplitPage(
                      lead: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (tracking) ...[
                          Text('아직 못 받은 돈', style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
                          Align(
                              alignment: Alignment.centerLeft,
                              child: owing.isEmpty ? Text('없습니다', style: BillyText.display) : MoneyText(sum([for (final l in owing) ...l]), size: 36)),
                          const SizedBox(height: BillySpace.sm),
                          for (final l in owing)
                            _Row(
                              title: l.first.title,
                              // 오래된 달부터 — 먼저 받아야 할 것
                              detail: [
                                if (l.any((s) => s.overdue)) '${_names(l.where((s) => s.overdue))} 기한 지남',
                                if (l.any((s) => !s.overdue)) _names(l.where((s) => !s.overdue)),
                              ].join(' · '),
                              amount: sum(l),
                              warn: l.any((s) => s.overdue),
                              onTap: () => context.push('/b/$bid/unit/${l.first.unitNumber}?m=${l.last.month}'),
                            ),
                          if (!isWide(context)) const SizedBox(height: BillySpace.lg),
                        ] else
                          // 한 번도 안 적었으면 전부 '기한 지남'으로 보인다 — 사실이 아닐 수 있으니 말하지 않는다
                          Text(keepAll('달을 열어 「입금 확인」을 누르면, 못 받은 돈을 여기에 호실별로 모아 보여 드립니다.'),
                              style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
                      ]),
                      leadWidth: tracking ? 500 : 360,
                      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        if (tracking) const SectionTitle('달마다') else const SizedBox(height: BillySpace.sm),
                        for (final MapEntry(key: m, value: l) in months.entries)
                          _Row(
                            title: monthLabel(m),
                            detail: !_ledger!.tracked(m) ? null : l.every((s) => s.paid) ? '모두 받음' : '${l.where((s) => !s.paid).length}곳 남음',
                            amount: l.fold(0.0, (a, s) => a + s.due),
                            warn: _ledger!.tracked(m) && l.any((s) => s.overdue),
                            onTap: () => context.go('/b/$bid?m=$m'),
                          ),
                      ]),
                    ),
    );
  }
}

/// '10월분, 11월분' — 옛 달부터. 세 달 넘게 이어지면 '3월분~10월분'.
String _names(Iterable<UnitBill> l) {
  final m = [for (final s in l.toList().reversed) s.month];
  final run = m.length > 2 && MonthStepper.shift(m.first, m.length - 1) == m.last;
  return run ? '${shortMonth(m.first)}~${shortMonth(m.last)}' : m.map(shortMonth).join(', ');
}

class _Row extends StatelessWidget {
  final String title;
  final String? detail;
  final double amount;
  final bool warn;
  final VoidCallback onTap;
  const _Row({required this.title, required this.detail, required this.amount, required this.warn, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 68),
          padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(title, style: BillyText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                if (detail != null) Text(keepAll(detail!), style: BillyText.caption.copyWith(color: warn ? BillyColors.warning : BillyColors.textSecondary)),
              ]),
            ),
            const SizedBox(width: BillySpace.sm),
            MoneyText(amount, size: 17),
            const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
          ]),
        ),
      );
}

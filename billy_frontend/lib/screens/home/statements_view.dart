import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../models/v2.dart';
import '../../providers/app_provider.dart';
import '../../services/file_saver.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/payment_sheet.dart';
import '../../widgets/ui.dart';

/// 확정한 달 — 누가 냈고 누가 남았나. 받은 돈은 한 번 눌러 적고, 엑셀은 확정본 그대로 받는다.
class StatementsView extends StatefulWidget {
  final String month;
  const StatementsView({super.key, required this.month});

  @override
  State<StatementsView> createState() => _StatementsViewState();
}

class _StatementsViewState extends State<StatementsView> {
  List<UnitBill>? _items;
  Object? _error;
  int _seq = 0;
  final _busy = <int>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant StatementsView old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _load();
  }

  Future<void> _load() async {
    final p = context.read<AppProvider>();
    final seq = ++_seq;
    setState(() => _error = null);
    try {
      final r = await p.api.getStatements(p.buildingId!, widget.month);
      if (mounted && seq == _seq) setState(() => _items = r);
    } catch (e) {
      if (mounted && seq == _seq) setState(() => _error = e);
    }
  }

  Future<void> _excel() async {
    final p = context.read<AppProvider>();
    try {
      final bytes = await p.api.statementsXlsx(p.buildingId!, widget.month);
      final name = await saveXlsx(bytes, '명세서_${p.building?.buildingName ?? ''}_${widget.month}.xlsx');
      if (mounted) showSnack(context, '엑셀 명세서를 저장했습니다 ($name)');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    }
  }

  void _replace(UnitBill u) => setState(() => _items = [for (final x in _items ?? <UnitBill>[]) x.statementId == u.statementId ? u : x]);

  /// 오늘 다 받은 것으로 적는다. 잘못 눌렀으면 바로 되돌린다(메모와 먼저 받은 금액은 그대로 남는다).
  Future<void> _received(UnitBill s) async {
    final p = context.read<AppProvider>();
    final bid = p.buildingId!;
    if (!_busy.add(s.statementId!)) return;
    setState(() {});
    try {
      final done = await p.api.recordPayment(bid, s.statementId!, paidAmount: s.due, paidAt: todayText(), memo: s.memo);
      if (!mounted) return;
      _replace(done);
      showSnack(context, '${s.title} ${wonText(s.due)} 받음', action: (
        label: '되돌리기',
        run: () async {
          try {
            final back = await p.api.recordPayment(bid, s.statementId!, paidAmount: s.paidAmount, paidAt: s.paidAt, memo: s.memo);
            if (mounted) _replace(back);
          } catch (e) {
            if (mounted) showSnack(context, errorText(e), error: true);
          }
        },
      ));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    } finally {
      _busy.remove(s.statementId);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <UnitBill>[];
    final due = items.fold(0.0, (s, x) => s + x.due);
    final left = items.fold(0.0, (s, x) => s + x.unpaid);
    final waiting = items.where((x) => !x.paid).length;
    return Column(children: [
      Expanded(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.xl, BillySpace.gutter, BillySpace.xl),
            children: [
              ContentWidth(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_error != null)
                    ErrorBanner(message: '명세서를 불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load)
                  else if (_items == null)
                    const LoadingView()
                  else ...[
                    Text(waiting == 0 ? '모두 받았습니다' : '받을 돈 · $waiting곳', style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
                    Align(alignment: Alignment.centerLeft, child: MoneyText(waiting == 0 ? due : left, size: 36)),
                    const SizedBox(height: BillySpace.md),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: due <= 0 ? 1 : (due - left) / due,
                        minHeight: 8,
                        color: BillyColors.success,
                        backgroundColor: BillyColors.border,
                        semanticsLabel: '받은 비율',
                      ),
                    ),
                    const SizedBox(height: BillySpace.sm),
                    Text(keepAll('전체 ${wonText(due)} 중 ${wonText(due - left)} 받음'), style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
                    const SizedBox(height: BillySpace.lg),
                    for (final s in items)
                      _ReceiveRow(
                        s,
                        busy: _busy.contains(s.statementId),
                        onOpen: () => context.go('/b/${context.read<AppProvider>().buildingId}/unit/${s.unitNumber}?m=${widget.month}'),
                        onReceived: () => _received(s),
                      ),
                  ],
                ]),
              ),
            ],
          ),
        ),
      ),
      if (items.isNotEmpty) BottomAction(label: '엑셀 명세서 받기', onPressed: _excel),
    ]);
  }
}

/// 호실 한 줄 — 이름·금액, 오른쪽에 '받음' 단추(다 받았으면 날짜).
class _ReceiveRow extends StatelessWidget {
  final UnitBill bill;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onReceived;
  const _ReceiveRow(this.bill, {required this.busy, required this.onOpen, required this.onReceived});

  @override
  Widget build(BuildContext context) {
    final day = DateTime.tryParse(bill.paidAt ?? '');
    return InkWell(
      onTap: onOpen,
      child: Container(
        constraints: const BoxConstraints(minHeight: 76),
        padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(bill.title, style: BillyText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(wonText(bill.due), style: BillyText.money(18)),
              if (bill.partlyPaid)
                Text('${wonText(bill.paidAmount)} 받고 ${wonText(bill.unpaid)} 남음', style: BillyText.caption.copyWith(color: BillyColors.warning)),
              if ((bill.memo ?? '').isNotEmpty) Text(bill.memo!, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            ]),
          ),
          const SizedBox(width: BillySpace.md),
          if (bill.paid)
            Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.check_rounded, size: 20, color: BillyColors.success),
              const SizedBox(width: BillySpace.xs),
              Text(day == null ? '받음' : '${day.month}월 ${day.day}일', style: BillyText.body.copyWith(color: BillyColors.success)),
            ])
          else
            OutlinedButton(
              onPressed: busy ? null : onReceived,
              style: OutlinedButton.styleFrom(minimumSize: const Size(76, 48), padding: const EdgeInsets.symmetric(horizontal: BillySpace.lg)),
              child: Text('받음', semanticsLabel: '${bill.title} 받음'),
            ),
          const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
        ]),
      ),
    );
  }
}

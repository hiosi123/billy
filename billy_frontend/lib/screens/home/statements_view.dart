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
      showSnack(context, '${s.title} ${wonText(s.due)} 입금을 적었습니다', action: (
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

  /// 남은 곳을 한꺼번에 — 통장을 보고 다 들어온 달에. 되돌리면 이번에 적은 것만 돌아간다.
  Future<void> _receivedAll() async {
    final left = [for (final s in _items ?? <UnitBill>[]) if (!s.paid) s];
    final ok = await confirmAction(context,
        title: '${left.length}곳 모두 입금됐나요?', message: '${wonText(left.fold(0.0, (a, s) => a + s.unpaid))}을 오늘 받은 것으로 적습니다.', ok: '입금 확인');
    if (!ok || !mounted) return;
    final done = await _recordAll(left, (s) => (s.due, todayText()));
    if (!mounted || done.isEmpty) return;
    showSnack(context, '${done.length}곳 입금을 적었습니다', action: (label: '되돌리기', run: () => _recordAll(done, (s) => (s.paidAmount, s.paidAt))));
  }

  /// 여러 곳을 차례로 적고, 적은 것의 옛 모습을 돌려준다. 하나가 안 되면 거기서 멈춘다.
  Future<List<UnitBill>> _recordAll(List<UnitBill> bills, (double, String?) Function(UnitBill) to) async {
    final p = context.read<AppProvider>();
    final bid = p.buildingId!;
    final done = <UnitBill>[];
    setState(() => _busy.addAll([for (final s in bills) s.statementId!]));
    try {
      for (final s in bills) {
        final (amount, at) = to(s);
        final r = await p.api.recordPayment(bid, s.statementId!, paidAmount: amount, paidAt: at, memo: s.memo);
        done.add(s);
        if (mounted) _replace(r);
      }
    } catch (e) {
      if (mounted) showSnack(context, errorText(e), error: true);
    } finally {
      _busy.removeAll([for (final s in bills) s.statementId]);
      if (mounted) setState(() {});
    }
    return done;
  }

  @override
  Widget build(BuildContext context) {
    final items = _items ?? const <UnitBill>[];
    final due = items.fold(0.0, (s, x) => s + x.due);
    final left = items.fold(0.0, (s, x) => s + x.unpaid);
    final waiting = items.where((x) => !x.paid).length;
    if (_error != null || _items == null) {
      return SplitPage(
        onRefresh: _load,
        lead: _error != null ? ErrorBanner(message: '명세서를 불러오지 못했습니다: ${errorText(_error!)}', onRetry: _load) : const LoadingView(),
        body: const SizedBox.shrink(),
      );
    }
    final wide = isWide(context);
    return SplitPage(
      onRefresh: _load,
      label: items.isEmpty ? null : '엑셀 명세서 받기',
      onPressed: _excel,
      leadWidth: 320,
      lead: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(waiting == 0 ? '모두 받았습니다' : '받을 돈 · $waiting곳', style: BillyText.body.copyWith(color: BillyColors.textSecondary)),
        Align(alignment: Alignment.centerLeft, child: MoneyText(waiting == 0 ? due : left, size: 36)),
        // 아직 하나도 안 적었으면 빈 막대는 말해 주는 것이 없다
        if (left < due) ...[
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
        ],
        if (waiting > 1)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: BillySpace.md),
              child: OutlinedButton(onPressed: _busy.isEmpty ? _receivedAll : null, child: Text('$waiting곳 모두 입금 확인')),
            ),
          ),
        if (!wide) const SizedBox(height: BillySpace.sm),
      ]),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (wide && items.any((s) => s.slips.isNotEmpty)) _WideHead([for (final (label, _) in items.first.slips) label]),
        for (final s in items)
          _ReceiveRow(
            s,
            wide: wide,
            busy: _busy.contains(s.statementId),
            onOpen: () => context.go('/b/${context.read<AppProvider>().buildingId}/unit/${s.unitNumber}?m=${widget.month}'),
            onReceived: () => _received(s),
          ),
      ]),
    );
  }
}

/// 넓은 창의 표 머리 — 고지서 두 장의 금액이 어느 것인지.
class _WideHead extends StatelessWidget {
  final List<String> slips;
  const _WideHead(this.slips);

  @override
  Widget build(BuildContext context) {
    final style = BillyText.caption.copyWith(color: BillyColors.textSecondary);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: BillySpace.sm),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: BillyColors.border))),
      child: Row(children: [
        Expanded(flex: 4, child: Text('호실', style: style)),
        for (final s in slips) Expanded(flex: 2, child: Text(s, style: style, textAlign: TextAlign.right)),
        Expanded(flex: 3, child: Text('합계', style: style, textAlign: TextAlign.right)),
        const SizedBox(width: _ReceiveRow.actionWidth),
      ]),
    );
  }
}

/// 호실 한 줄 — 이름·금액, 오른쪽에 '입금 확인' 단추(다 받았으면 날짜).
class _ReceiveRow extends StatelessWidget {
  final UnitBill bill;
  final bool busy;
  final bool wide;
  final VoidCallback onOpen;
  final VoidCallback onReceived;

  /// 넓은 창에서 입금 칸의 폭 — 표 머리와 줄을 맞춘다.
  static const actionWidth = 190.0;
  const _ReceiveRow(this.bill, {required this.busy, required this.wide, required this.onOpen, required this.onReceived});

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
            flex: 4,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(bill.title, style: BillyText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (!wide) Text(wonText(bill.due), style: BillyText.money(18)),
              if (bill.partlyPaid)
                Text(keepAll('${wonText(bill.paidAmount)} 받고 ${wonText(bill.unpaid)} 남음'), style: BillyText.caption.copyWith(color: BillyColors.warning)),
              if ((bill.memo ?? '').isNotEmpty) Text(bill.memo!, style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            ]),
          ),
          if (wide) ...[
            for (final (_, amount) in bill.slips) Expanded(flex: 2, child: _cell(MoneyText(amount, size: 16, weight: FontWeight.w400, suffix: ''))),
            Expanded(flex: 3, child: _cell(MoneyText(bill.due, size: 17))),
            SizedBox(width: actionWidth, child: Row(mainAxisAlignment: MainAxisAlignment.end, children: _action(day))),
          ] else ...[
            const SizedBox(width: BillySpace.md),
            ..._action(day),
          ],
        ]),
      ),
    );
  }

  static Widget _cell(Widget child) => Align(alignment: Alignment.centerRight, child: Padding(padding: const EdgeInsets.only(left: BillySpace.md), child: child));

  List<Widget> _action(DateTime? day) => [
        if (bill.paid) ...[
          const Icon(Icons.check_rounded, size: 20, color: BillyColors.success),
          const SizedBox(width: BillySpace.xs),
          Text(day == null ? '받음' : '${day.month}월 ${day.day}일 받음', style: BillyText.body.copyWith(color: BillyColors.success)),
        ] else
          OutlinedButton(
            onPressed: busy ? null : onReceived,
            style: OutlinedButton.styleFrom(minimumSize: const Size(76, 48), padding: const EdgeInsets.symmetric(horizontal: BillySpace.lg)),
            child: Text('입금 확인', semanticsLabel: '${bill.title} 입금 확인'),
          ),
        const Icon(Icons.chevron_right_rounded, color: BillyColors.textHint),
      ];
}

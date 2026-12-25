import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/v2.dart';
import '../providers/app_provider.dart';
import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'ui.dart';

/// 입금 기록 창을 띄운다. 저장했으면 고친 명세서, 그냥 닫으면 null.
Future<UnitBill?> openPayment(BuildContext context, UnitBill bill) => showModalBottomSheet<UnitBill>(
      context: context,
      isScrollControlled: true,
      useRootNavigator: true,
      builder: (_) => PaymentSheet(bill: bill),
    );

String todayText() {
  final d = DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class PaymentSheet extends StatefulWidget {
  final UnitBill bill;
  const PaymentSheet({super.key, required this.bill});

  @override
  State<PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<PaymentSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _memo;
  DateTime? _date;

  @override
  void initState() {
    super.initState();
    final b = widget.bill;
    _amount = TextEditingController(text: money(b.paidAmount > 0 ? b.paidAmount : b.due));
    _memo = TextEditingController(text: b.memo ?? '');
    _date = b.paidAt != null ? DateTime.tryParse(b.paidAt!) : null;
  }

  @override
  void dispose() {
    _amount.dispose();
    _memo.dispose();
    super.dispose();
  }

  String? get _dateText => _date == null ? null : '${_date!.year}-${_date!.month.toString().padLeft(2, '0')}-${_date!.day.toString().padLeft(2, '0')}';

  bool _busy = false;
  String? _error; // 창 안에 보인다 — 스낵바는 이 창 뒤에 깔려 안 보였다

  Future<void> _save({double? amount}) async {
    if (_busy) return;
    final p = context.read<AppProvider>();
    final text = _amount.text.replaceAll(',', '').replaceAll('원', '').trim();
    final v = amount ?? (text.isEmpty ? 0 : double.tryParse(text));
    // 예전엔 숫자가 아닌 글자를 넣고 저장하면 0원으로 저장돼 입금 기록이 지워졌다
    if (v == null || v < 0) {
      setState(() => _error = '입금액은 0 이상의 숫자로 넣어 주세요');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final d = (v > 0 && _date == null) ? DateTime.now() : _date;
      final updated = await p.api.recordPayment(p.buildingId!, widget.bill.statementId!,
          paidAmount: v,
          paidAt: v > 0 ? '${d!.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}' : null,
          memo: _memo.text.trim());
      if (mounted) Navigator.pop(context, updated);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _clear() async {
    final ok = await confirmAction(context, title: '입금 기록을 지울까요?', message: '받은 금액·입금일·메모가 지워지고 미납으로 돌아갑니다.', ok: '지우기');
    if (ok && mounted) await _save(amount: 0);
  }

  @override
  Widget build(BuildContext context) {
    final b = widget.bill;
    // 작은 폰 + 키보드면 창이 화면보다 길다 — 스크롤되게, 아래 시스템 단추에 가리지 않게
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(BillySpace.xl, 0, BillySpace.xl, MediaQuery.of(context).viewInsets.bottom + BillySpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${b.title} ${shortMonth(b.month)} 입금', style: BillyText.title),
          const SizedBox(height: BillySpace.xs),
          Row(children: [
            Text('청구 ', style: BillyText.caption.copyWith(color: BillyColors.textSecondary)),
            MoneyText(b.due, size: 14),
          ]),
          const SizedBox(height: BillySpace.lg),
          TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            style: BillyText.money(16, weight: FontWeight.w400),
            decoration: InputDecoration(labelText: b.paidAmount > 0 ? '지금까지 받은 돈' : '받은 돈', suffixText: '원', helperText: '일부만 받았으면 받은 만큼으로 고쳐 주세요'),
          ),
          const SizedBox(height: BillySpace.md),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                useRootNavigator: true,
                initialDate: _date ?? DateTime.now(),
                firstDate: DateTime(2020),
                lastDate: DateTime.now().add(const Duration(days: 365)),
              );
              if (d != null) setState(() => _date = d);
            },
            icon: const Icon(Icons.event_rounded),
            label: Text(_dateText == null ? '받은 날 · 오늘' : '받은 날 · $_dateText'),
          ),
          const SizedBox(height: BillySpace.md),
          TextField(controller: _memo, decoration: const InputDecoration(labelText: '메모(선택)')),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: BillySpace.md),
              child: Text(keepAll(_error!), style: BillyText.caption.copyWith(color: BillyColors.error)),
            ),
          const SizedBox(height: BillySpace.lg),
          Row(children: [
            if (b.partlyPaid) ...[
              Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _save(amount: b.due), child: const Text('나머지도 받음'))),
              const SizedBox(width: BillySpace.sm),
            ],
            Expanded(
              child: SizedBox(
                height: 56,
                child: FilledButton(
                  onPressed: _busy ? null : () => _save(),
                  child: _busy
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: BillyColors.onDark))
                      : const Text('저장'),
                ),
              ),
            ),
          ]),
          if (b.paidAmount > 0 || b.paidAt != null) ...[
            const SizedBox(height: BillySpace.xs),
            TextButton(
              onPressed: _busy ? null : _clear,
              style: TextButton.styleFrom(foregroundColor: BillyColors.error),
              child: const Text('입금 기록 지우기'),
            ),
          ],
        ],
      ),
      ),
    );
  }
}

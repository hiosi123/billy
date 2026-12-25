import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../app/shell.dart';
import '../../providers/app_provider.dart';
import '../../services/auth_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/ui.dart';
import 'readings_step.dart';
import 'invoice_step.dart';

/// 정산 단계의 '저장 안 한 입력' — 검침·고지서 단계가 맡겨 두고, 단계·달·아래 탭을 옮기기 전에 묻는다.
/// (예전엔 검침 11곳을 넣고 '2 고지서'를 누르면 말없이 다 사라졌다.)
class SettleDraft {
  SettleDraft._();
  static Object? _owner;
  static String? Function()? _pending;
  static Future<bool> Function()? _save;
  static void Function()? _discard;

  /// [pending] 저장 안 한 것의 이름(없으면 null) · [save] 저장하고 남은 게 없으면 true · [discard] 입력을 저장된 값으로 되돌린다.
  static void claim(Object owner,
      {required String? Function() pending, required Future<bool> Function() save, required void Function() discard}) {
    _owner = owner;
    _pending = pending;
    _save = save;
    _discard = discard;
  }

  static void release(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _pending = null;
    _save = null;
    _discard = null;
  }

  static String? get pending => _pending?.call();
}

/// 저장 안 한 입력이 있으면 묻는다(저장하고 이동 · 버리기 · 취소). 옮겨도 되면 true.
Future<bool> confirmLeaveSettle(BuildContext context) async {
  // 세션이 끝나 로그인으로 보낼 때는 묻지 않는다(묻는 사이 토큰이 없어 저장도 못 한다)
  if (!AuthService.isLoggedIn) return true;
  final what = SettleDraft.pending;
  if (what == null) return true;
  final r = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (ctx) => AlertDialog(
      title: const Text('저장하지 않은 입력이 있습니다'),
      content: Text(keepAll('$what을 아직 저장하지 않았습니다. 그냥 옮기면 사라집니다.'), style: BillyText.body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('취소')),
        TextButton(
          onPressed: () => Navigator.pop(ctx, 'discard'),
          style: TextButton.styleFrom(foregroundColor: BillyColors.error),
          child: const Text('버리기'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('저장하고 이동')),
      ],
    ),
  );
  if (r == 'discard') {
    SettleDraft._discard?.call();
    return true;
  }
  if (r == 'save') return await SettleDraft._save?.call() ?? true;
  return false;
}

/// 직접 입력 — 사진 대신(또는 사진에서 읽은 값을 고치러) 숫자를 넣는 곳. 검침과 고지서 둘뿐이고, 금액은 첫 화면에서 본다.
class SettleScreen extends StatelessWidget {
  final String month;
  final String? step;
  const SettleScreen({super.key, required this.month, this.step});

  @override
  Widget build(BuildContext context) {
    final bid = context.watch<AppProvider>().buildingId;
    final at = const {'water', 'invoice'}.contains(step) ? step! : 'electricity';
    final invoice = at == 'invoice';
    Future<void> go(String path) async {
      if (!await confirmLeaveSettle(context) || !context.mounted) return;
      context.go(path);
    }

    if (!RegExp(r'^\d{4}(0[1-9]|1[0-2])$').hasMatch(month)) {
      return Scaffold(appBar: buildingAppBar(context, '직접 입력', back: '/b/$bid'), body: const Center(child: Text('달이 올바르지 않습니다')));
    }
    return Scaffold(
      appBar: buildingAppBar(context, '${shortMonth(month)} 직접 입력', back: '/b/$bid'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(BillySpace.gutter, BillySpace.xs, BillySpace.gutter, BillySpace.sm),
          child: ContentWidth(
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'electricity', label: Text('전기 검침')),
                  ButtonSegment(value: 'water', label: Text('수도 검침')),
                  ButtonSegment(value: 'invoice', label: Text('고지서')),
                ],
                selected: {at},
                onSelectionChanged: (v) {
                  final path = '/b/$bid/settle/$month?step=${v.first}';
                  // 전기 ↔ 수도는 같은 화면이라 넣던 숫자가 그대로 남는다
                  at != 'invoice' && v.first != 'invoice' ? context.go(path) : go(path);
                },
              ),
            ),
          ),
        ),
        Expanded(
          child: invoice
              ? InvoiceStep(key: ValueKey('i$month'), month: month, onNext: () => go('/b/$bid?m=$month&view=review'))
              : ReadingsStep(key: ValueKey('r$month'), month: month, water: at == 'water', onNext: () => go('/b/$bid?m=$month&view=review')),
        ),
      ]),
    );
  }
}

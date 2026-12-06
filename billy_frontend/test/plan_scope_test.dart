import 'package:billy_frontend/models/plan.dart';
import 'package:billy_frontend/screens/settings/plan_explain.dart';
import 'package:flutter_test/flutter_test.dart';

/// 대상 호실 켜고 끄기 — 끈 호실이 계산에서도 빠지는지(마지막 호실을 끄면 전 호실에 붙던 사고).
void main() {
  const all = [101, 102, 201];
  PlanItem item({List<int>? only, List<int>? exclude}) =>
      PlanItem(code: 'parking', label: '주차비', group: 'fee', method: ChargeMethod.fixedPerUnit, amount: 60000, scopeOnly: only, scopeExclude: exclude);
  List<int> targets(PlanItem i) => all.where((n) => inScope(i, n)).toList();

  test("'이 호실만'에서 마지막 호실을 끄면 아무 호실에도 받지 않는다(전 호실이 되지 않는다)", () {
    final i = item(only: [101]);
    i.setInScope(101, false, all);
    expect(targets(i), isEmpty);
    expect(i.scopeOnly, isEmpty);
    expect(i.scopeExclude, [101, 102, 201]);
  });

  test("'이 호실만'에서 하나 끄고 켜기", () {
    final i = item(only: [101, 102]);
    i.setInScope(102, false, all);
    expect(targets(i), [101]);
    i.setInScope(201, true, all);
    expect(targets(i), [101, 201]);
    i.setInScope(201, true, all); // 두 번 켜도 한 번만
    expect(i.scopeOnly, [101, 201]);
  });

  test('모든 호실에서 끄고 켜기 — 끈 호실만 빠진다', () {
    final i = item();
    i.setInScope(102, false, all);
    i.setInScope(102, false, all);
    expect(i.scopeExclude, [102]);
    expect(targets(i), [101, 201]);
    i.setInScope(102, true, all);
    expect(targets(i), all);
  });

  test('모두 끈 뒤 하나 켜면 그 호실만', () {
    final i = item(only: [101]);
    i.setInScope(101, false, all);
    i.setInScope(201, true, all);
    expect(targets(i), [201]);
  });
}

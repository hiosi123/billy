import 'package:billy_frontend/models/plan.dart';
import 'package:billy_frontend/models/v2.dart';
import 'package:billy_frontend/screens/settings/plan_explain.dart';
import 'package:flutter_test/flutter_test.dart';

/// 관리비 항목 풀이 — 서버 미리보기 숫자로 '왜 그 금액인지'를 맞게 설명하는지.
void main() {
  UnitV2 unit(int no, String name, double area, {double baseCost = 0}) =>
      UnitV2(unitId: no, unitNumber: no, name: name, area: area, baseCost: baseCost, floorId: null, floor: null, meters: const []);
  final units = [unit(101, '약국', 100, baseCost: 5000), unit(102, '안과', 300), unit(201, '공실', 100)];

  final plan = PlanDef(groups: [PlanGroup('electricity', '전기료'), PlanGroup('fee', '관리비')], items: [
    PlanItem(code: 'elec_usage', label: '전기료', group: 'electricity', method: ChargeMethod.unitPrice, utility: 'electricity', cost: AmountSource(input: 'E_COST'), usageInput: 'E_USAGE'),
    PlanItem(code: 'elec_common', label: '공동전기료', group: 'electricity', method: ChargeMethod.remainder, of: 'elec_usage', cost: AmountSource(input: 'E_COST'), split: 'area'),
    PlanItem(code: 'elec_vat', label: '부가가치세', group: 'electricity', method: ChargeMethod.percentOf, refs: ['elec_usage', 'elec_common'], rate: 0.1),
    PlanItem(code: 'tv', label: 'TV 수신료', group: 'electricity', method: ChargeMethod.fixedPerUnit, amount: 2500, perUnitQty: {'101': 2, '102': 1}, scopeExclude: [201]),
    PlanItem(code: 'general', label: '일반관리비', group: 'fee', method: ChargeMethod.areaSplit, amount: 500000),
  ]);

  // 101·102 만 그달 청구(201 은 검침 없음). 전기 10,000원 ÷ 50kWh = 1kWh당 200원.
  Map<String, dynamic> line(String code, double raw, {int? qty}) => {'code': code, 'label': code, 'group': 'x', 'raw': raw, 'amount': raw.round(), 'qty': qty};
  final preview = PreviewV2.fromJson({
    'month': '202610',
    'plan': {'source': 'draft', 'groups': []},
    'inputs': {
      'required': [
        {'key': 'E_COST', 'label': '전체 전기요금', 'unit': '원', 'value': 10000},
        {'key': 'E_USAGE', 'label': '전체 전기 사용량', 'unit': 'kWh', 'value': 50},
      ],
    },
    'readings': {'total': 3, 'entered': 2, 'missing': []},
    'result': {
      'units': [
        {
          'unitNumber': 101, 'name': '약국', 'area': 100, 'usage': {'electricity': 10, 'water': 0},
          'lines': [line('elec_usage', 2000), line('elec_common', 1200), line('elec_vat', 320), line('tv', 5000, qty: 2), line('general', 100000)],
          'groups': [], 'total': {'amount': 108520},
        },
        {
          'unitNumber': 102, 'name': '안과', 'area': 300, 'usage': {'electricity': 30, 'water': 0},
          'lines': [line('elec_usage', 6000), line('elec_common', 3600), line('elec_vat', 960), line('tv', 2500, qty: 1), line('general', 300000)],
          'groups': [], 'total': {'amount': 313060},
        },
      ],
      'itemTotals': [
        {'code': 'elec_usage', 'allocated': 8000, 'pool': null},
        {'code': 'elec_common', 'allocated': 4800, 'pool': 2000},
        {'code': 'elec_vat', 'allocated': 1280, 'pool': null},
        {'code': 'tv', 'allocated': 7500, 'pool': null},
        {'code': 'general', 'allocated': 400000, 'pool': 500000},
      ],
      'warnings': [],
    },
    'issues': [],
    'compare': {},
    'issued': {'count': 0},
  });

  PlanItem item(String code) => plan.items.firstWhere((i) => i.code == code);

  test('사용량 × 단가 — 단가를 고지서 금액 ÷ 사용량으로 풀어 보인다', () {
    final c = explainItem(item('elec_usage'), plan, preview, units);
    expect(c.formula, '호실 사용량 × 1kWh당 200원');
    expect(c.steps.first, '단가 = 10,000원 ÷ 50kWh = 1kWh당 200원');
    expect(c.total, 8000);
    expect(c.rows.map((r) => r.basis).toList(), ['10kWh', '30kWh', '-']);
    expect(c.rows.last.status, RowStatus.notBilled); // 201 은 그달 청구 안 함
  });

  test('남는 금액 — 전체 − 사용분 = 공용분을 면적으로', () {
    final c = explainItem(item('elec_common'), plan, preview, units);
    expect(c.formula, '10,000원 − 사용분 8,000원 = 2,000원 → 면적 비율로');
    expect(c.steps, contains('전체 면적: 500m²(모든 호실)'));
    expect(c.rows.first.basis, '100m²');
  });

  test('다른 항목의 % — 기준 금액은 호실마다 반올림 전 금액의 합', () {
    final c = explainItem(item('elec_vat'), plan, preview, units);
    expect(c.formula, '(전기료 + 공동전기료) × 10%');
    expect(c.rows[0].basis, '3,200원');
    expect(c.rows[1].basis, '9,600원');
  });

  test('호실별 대수 — 1대가 아닌 호실을 요약하고, 대상 아닌 호실은 따로 표시', () {
    final c = explainItem(item('tv'), plan, preview, units);
    expect(c.chip, '대수 × 금액');
    expect(c.formula, '1대당 2,500원 × 대수 (2대: 101호)');
    expect(c.rows[0].basis, '2대');
    expect(c.rows[0].amount, 5000);
    expect(c.rows[2].status, RowStatus.outOfScope);
    expect(scopeText(item('tv')), '201호 빼고');
  });

  test('예시 달 계산이 없으면 숫자 없이 식만', () {
    final c = explainItem(item('general'), plan, null, units);
    expect(c.formula, '500,000원 × 호실 면적 ÷ 전체 면적');
    expect(c.total, isNull);
    expect(c.rows.every((r) => r.status == RowStatus.unknown), isTrue);
  });

  test('면적 비율 — 숫자가 있으면 나눌 금액과 전체 면적을 보인다', () {
    final c = explainItem(item('general'), plan, preview, units);
    expect(c.formula, '500,000원 × 호실 면적 ÷ 전체 500m²');
    expect(c.total, 400000);
    // 10만 원 차이는 반올림이 아니다(청구 안 한 호실 몫) — 반올림 안내를 붙이지 않는다
    expect(c.steps.any((s) => s.contains('반올림')), isFalse);
  });

  test('나눌 금액과 합계가 몇 원 다르면 반올림 때문이라고 적는다', () {
    final p2 = PreviewV2.fromJson({
      'month': '202610',
      'plan': {'source': 'draft', 'groups': []},
      'inputs': {'required': []},
      'readings': {'total': 3, 'entered': 3, 'missing': []},
      'result': {
        'units': [
          for (final u in units)
            {
              'unitNumber': u.unitNumber, 'name': u.name, 'area': u.area, 'usage': {'electricity': 0, 'water': 0},
              'lines': [line('general', 100000.4)], 'groups': [], 'total': {'amount': 100000},
            },
        ],
        'itemTotals': [{'code': 'general', 'allocated': 300000, 'pool': 300001}],
        'warnings': [],
      },
      'issues': [],
      'compare': {},
      'issued': {'count': 0},
    });
    final c = explainItem(item('general'), plan, p2, units);
    expect(c.steps.last, '호실 금액을 원 단위로 반올림해서 합계가 나눌 금액보다 1원 적어요(정상)');
  });
}

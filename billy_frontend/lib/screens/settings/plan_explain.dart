import 'package:intl/intl.dart';
import '../../models/plan.dart';
import '../../models/v2.dart';
import '../../utils/format.dart' show won;

/// 관리비 항목 하나가 '어떻게 계산되는지'를 사람이 읽는 말과 실제 숫자로 풀어 준다.
///
/// 숫자는 서버 미리보기(엔진 계산 결과)에서 가져오고, 화면에서 다시 계산하지 않는다 — 앱에서 보는 금액 = 명세서 금액.
/// 여기서 만드는 것은 '왜 그 금액인지'를 보여 주는 설명(나눌 금액·단가·면적 합계 등)뿐이다.
/// 엔진 규칙(billy_backend/src/billing/engine/engine.ts)과 같은 기준으로 설명한다:
///  - 면적 분모 = 대상 호실 전체 면적(그달 청구 여부와 무관), 사용량 분모 = 대상 호실 사용량 합계
///  - 호실 대수는 적어 두지 않으면 1대, 0대면 안 냄

final _dec = NumberFormat('#,##0.##', 'ko_KR');

String dec(num v) => _dec.format(v);

/// 호실 한 줄의 상태.
enum RowStatus {
  billed, // 계산됨
  outOfScope, // 이 항목 대상이 아님
  notBilled, // 그달 청구하지 않는 호실(검침 없음 등)
  unknown, // 예시 달 계산이 없어 금액을 모름
}

class UnitCalcRow {
  final int unitNumber;
  final String title;
  final String basis; // 면적·사용량·대수 등 그 호실의 기준값
  final double? amount;
  final RowStatus status;
  const UnitCalcRow({required this.unitNumber, required this.title, required this.basis, required this.amount, required this.status});
}

class ItemCalc {
  /// 목록에 보일 짧은 방식 이름.
  final String chip;
  /// 한 줄 계산식 — 예시 달 숫자가 있으면 숫자로.
  final String formula;
  /// 단계별 풀이(상세 화면).
  final List<String> steps;
  /// 호실 표의 기준 칸 이름(면적·사용량·대수…).
  final String basisLabel;
  /// 건물 합계(예시 달). 계산이 없으면 null.
  final double? total;
  final List<UnitCalcRow> rows;
  const ItemCalc({required this.chip, required this.formula, required this.steps, required this.basisLabel, required this.total, required this.rows});
}

bool inScope(PlanItem i, int unitNumber) =>
    (i.scopeOnly.isEmpty || i.scopeOnly.contains(unitNumber)) && !i.scopeExclude.contains(unitNumber);

String _utilName(String? u) => u == 'water' ? '수도' : '전기';
String _utilUnit(String? u) => u == 'water' ? 'm³' : 'kWh';

/// 월 입력 키의 이름. 'IN_…'(항목 전용 입력)은 그 항목 이름으로 부른다.
String inputName(String? key, PlanItem item) {
  if (key == null) return '';
  return inputLabels[key]?.$1 ?? (key.startsWith('IN_') ? '${item.label} 금액' : key);
}

/// 목록에 보일 짧은 방식 이름.
String methodChip(PlanItem i) => switch (i.method) {
      ChargeMethod.areaSplit => '면적 비율',
      ChargeMethod.equalSplit => '호실 수로 똑같이',
      ChargeMethod.usageSplit => '${_utilName(i.utility)} 사용량 비율',
      ChargeMethod.unitPrice => '${_utilName(i.utility)} 사용량 × 단가',
      ChargeMethod.remainder => '남는 금액 나눔',
      ChargeMethod.fixedPerUnit => i.perUnitQty.isNotEmpty ? '대수 × 금액' : '호실마다 같은 금액',
      ChargeMethod.percentOf => '다른 항목의 ${dec((i.rate ?? 0) * 100)}%',
      ChargeMethod.unitAttr => '호실별 정해 둔 금액',
      ChargeMethod.direct => '그달 직접 입력',
    };

/// 대상 호실 설명('101·102호만', '401호 빼고'). 전체면 null.
String? scopeText(PlanItem i) {
  final parts = [
    if (i.scopeOnly.isNotEmpty) '${(i.scopeOnly.toList()..sort()).join('·')}호만',
    if (i.scopeExclude.isNotEmpty) '${(i.scopeExclude.toList()..sort()).join('·')}호 빼고',
  ];
  return parts.isEmpty ? null : parts.join(', ');
}

/// 호실별 대수 중 1대가 아닌 호실 요약('2대: 101·301호 · 0대: 401호'). 다 1대면 null.
String? qtySummary(PlanItem i, List<UnitV2> units) {
  if (i.perUnitQty.isEmpty) return null;
  final byCount = <int, List<int>>{};
  for (final u in units) {
    if (!inScope(i, u.unitNumber)) continue;
    final q = i.perUnitQty['${u.unitNumber}'] ?? 1;
    if (q != 1) byCount.putIfAbsent(q, () => []).add(u.unitNumber);
  }
  if (byCount.isEmpty) return null;
  final keys = byCount.keys.toList()..sort((a, b) => b.compareTo(a));
  return keys.map((q) => '$q대: ${byCount[q]!.join('·')}호').join(' · ');
}

/// 금액 출처를 말로('전체 수도요금 − (상수도 요금 + 하수도 요금)', '매달 300,000원').
String _sourceText(PlanItem item) {
  final c = item.cost;
  if (c?.input != null) {
    final base = inputName(c!.input, item);
    if (c.minusInputs.isEmpty) return base;
    return '$base − (${c.minusInputs.map((k) => inputName(k, item)).join(' + ')})';
  }
  return '매달 ${won(c?.amount ?? item.amount ?? 0)}';
}

/// 금액 출처 → 숫자(엔진 resolveAmount 와 같은 식). 필요한 입력이 없으면 null.
double? _resolve(PlanItem item, Map<String, double> inputs) {
  final c = item.cost;
  if (c == null) return item.amount ?? 0;
  double? base;
  if (c.input != null) {
    base = inputs[c.input!];
    if (base == null) return null;
  } else {
    base = c.amount ?? 0;
  }
  var minus = 0.0;
  for (final k in c.minusInputs) {
    final v = inputs[k];
    if (v == null) return null;
    minus += v;
  }
  return base - minus;
}

/// 항목 하나의 계산 풀이. [preview] 는 이 요금표(고친 것 포함)로 계산한 예시 달 결과, 없으면 숫자 없이 식만.
ItemCalc explainItem(PlanItem item, PlanDef plan, PreviewV2? preview, List<UnitV2> units) {
  final c = _explain(item, plan, preview, units);
  // 나눌 금액과 합계가 몇 원 다르면 이유를 적는다(호실마다 원 단위 반올림). 차이가 크면 서버 경고가 따로 뜬다.
  final pool = (preview != null && preview.units.isNotEmpty) ? preview.itemTotal(item.code)?.pool : null;
  final total = c.total;
  if (pool == null || total == null) return c;
  final gap = (pool - total).round();
  final billed = c.rows.where((r) => r.status == RowStatus.billed).length;
  if (gap == 0 || gap.abs() > (billed < 1 ? 1 : billed)) return c;
  final note = '호실 금액을 원 단위로 반올림해서 합계가 나눌 금액보다 ${won(gap.abs())} ${gap > 0 ? '적어요' : '많아요'}(정상)';
  return ItemCalc(chip: c.chip, formula: c.formula, steps: [...c.steps, note], basisLabel: c.basisLabel, total: c.total, rows: c.rows);
}

ItemCalc _explain(PlanItem item, PlanDef plan, PreviewV2? preview, List<UnitV2> units) {
  final p = (preview != null && preview.units.isNotEmpty) ? preview : null;
  final inputs = p?.inputValues ?? const <String, double>{};
  final byNo = {for (final u in p?.units ?? const <UnitBill>[]) u.unitNumber: u};
  EngineLineV2? lineOf(UnitBill? u) => u?.lines.where((l) => l.code == item.code).firstOrNull;
  final scoped = units.where((u) => inScope(item, u.unitNumber)).toList();
  final scope = scopeText(item);
  final scopeStep = scope == null ? null : '대상 호실: $scope';

  // 호실 표 — basis 는 그 호실의 기준값(방식마다 다르다).
  List<UnitCalcRow> rows(String Function(UnitV2 u, UnitBill? b) basis) => [
        for (final u in units)
          () {
            final b = byNo[u.unitNumber];
            if (!inScope(item, u.unitNumber)) {
              return UnitCalcRow(unitNumber: u.unitNumber, title: u.title, basis: '-', amount: null, status: RowStatus.outOfScope);
            }
            if (p == null) return UnitCalcRow(unitNumber: u.unitNumber, title: u.title, basis: basis(u, null), amount: null, status: RowStatus.unknown);
            if (b == null) return UnitCalcRow(unitNumber: u.unitNumber, title: u.title, basis: basis(u, null), amount: null, status: RowStatus.notBilled);
            return UnitCalcRow(unitNumber: u.unitNumber, title: u.title, basis: basis(u, b), amount: lineOf(b)?.amount ?? 0, status: RowStatus.billed);
          }(),
      ];

  final total = p == null
      ? null
      : (p.itemTotal(item.code)?.allocated ?? byNo.values.fold<double>(0, (s, b) => s + (lineOf(b)?.amount ?? 0)));
  final pool = p?.itemTotal(item.code)?.pool;

  double usageOf(UnitBill? b, String? util) => b == null ? 0 : (util == 'water' ? b.usageWater : b.usageElectricity);
  String usageBasis(UnitBill? b, String? util) => b == null ? '-' : '${dec(usageOf(b, util))}${_utilUnit(util)}';
  final totalArea = scoped.fold<double>(0, (s, u) => s + u.area);
  double totalUsage(String? util) => byNo.values.where((b) => inScope(item, b.unitNumber)).fold<double>(0, (s, b) => s + usageOf(b, util));
  final billedCount = byNo.values.where((b) => inScope(item, b.unitNumber)).length;

  // 나눈 원금을 호실에 나누는 단계(면적·사용량·똑같이) — 나눌 금액 이름은 [what].
  ({String formula, List<String> steps, String basisLabel, String Function(UnitV2, UnitBill?) basis}) split(
      String how, String what, double? amount, String? util) {
    final a = amount == null ? what : won(amount);
    switch (how) {
      case 'usage':
        final t = totalUsage(util);
        final unit = _utilUnit(util);
        return (
          formula: p == null ? '$what × 호실 ${_utilName(util)} 사용량 ÷ 사용량 합계' : '$a × 호실 사용량 ÷ 합계 ${dec(t)}$unit',
          steps: [
            if (p != null) '대상 호실 ${_utilName(util)} 사용량 합계: ${dec(t)}$unit',
            '호실 금액 = $what × 호실 사용량 ÷ 사용량 합계',
          ],
          basisLabel: '${_utilName(util)} 사용량',
          basis: (u, b) => usageBasis(b, util),
        );
      case 'equal':
        return (
          formula: p == null || billedCount == 0 ? '$what ÷ 호실 수' : '$a ÷ $billedCount호실 = ${won((amount ?? 0) / billedCount)}',
          steps: [
            if (p != null) '나눌 호실: $billedCount곳(그달 청구하는 대상 호실)',
            '호실 금액 = $what ÷ 호실 수',
          ],
          basisLabel: '나누는 몫',
          basis: (u, b) => billedCount == 0 ? '-' : '1/$billedCount',
        );
      default: // area
        return (
          formula: p == null ? '$what × 호실 면적 ÷ 전체 면적' : '$a × 호실 면적 ÷ 전체 ${dec(totalArea)}m²',
          steps: [
            '전체 면적: ${dec(totalArea)}m²${scope == null ? '(모든 호실)' : '(대상 호실)'}',
            '호실 금액 = $what × 호실 면적 ÷ 전체 면적',
          ],
          basisLabel: '면적',
          basis: (u, b) => '${dec(u.area)}m²',
        );
    }
  }

  switch (item.method) {
    case ChargeMethod.areaSplit:
    case ChargeMethod.equalSplit:
      final amount = pool ?? _resolve(item, inputs);
      final src = _sourceText(item);
      final s = split(item.method == ChargeMethod.areaSplit ? 'area' : 'equal', '나눌 금액', p == null ? null : amount, null);
      return ItemCalc(
        chip: methodChip(item),
        formula: s.formula.replaceFirst('나눌 금액', item.cost?.input != null ? '매달 입력한 금액' : (amount == null ? src : won(amount))),
        steps: [
          '나눌 금액: $src${item.cost?.input != null && amount != null && p != null ? ' = ${won(amount)}' : ''}',
          if (scopeStep != null) scopeStep,
          ...s.steps,
        ],
        basisLabel: s.basisLabel,
        total: total,
        rows: rows(s.basis),
      );

    case ChargeMethod.usageSplit:
      final amount = pool ?? _resolve(item, inputs);
      final src = _sourceText(item);
      final s = split('usage', '나눌 금액', p == null ? null : amount, item.utility);
      return ItemCalc(
        chip: methodChip(item),
        formula: p == null ? '$src × 호실 ${_utilName(item.utility)} 사용량 ÷ 사용량 합계' : s.formula,
        steps: [
          '나눌 금액: $src${amount != null && p != null ? ' = ${won(amount)}' : ''}',
          if (scopeStep != null) scopeStep,
          ...s.steps,
        ],
        basisLabel: s.basisLabel,
        total: total,
        rows: rows(s.basis),
      );

    case ChargeMethod.unitPrice:
      final cost = _resolve(item, inputs);
      final usage = inputs[item.usageInput ?? ''];
      final unit = _utilUnit(item.utility);
      final rate = (p != null && cost != null && usage != null && usage > 0) ? cost / usage : null;
      final src = _sourceText(item);
      final usageName = inputName(item.usageInput, item);
      return ItemCalc(
        chip: methodChip(item),
        formula: rate == null ? '호실 ${_utilName(item.utility)} 사용량 × 단가($src ÷ $usageName)' : '호실 사용량 × 1$unit당 ${dec(rate)}원',
        steps: [
          rate == null ? '단가 = $src ÷ $usageName' : '단가 = ${won(cost!)} ÷ ${dec(usage!)}$unit = 1$unit당 ${dec(rate)}원',
          if (scopeStep != null) scopeStep,
          '호실 금액 = 호실 ${_utilName(item.utility)} 사용량 × 단가',
        ],
        basisLabel: '${_utilName(item.utility)} 사용량',
        total: total,
        rows: rows((u, b) => usageBasis(b, item.utility)),
      );

    case ChargeMethod.remainder:
      final of = plan.items.where((x) => x.code == item.of).firstOrNull;
      final cost = _resolve(item, inputs);
      final used = (pool != null && cost != null) ? cost - pool : null;
      final ofUtil = of?.utility;
      final s = split(item.split ?? 'area', '남는 금액', p == null ? null : pool, ofUtil);
      final howName = switch (item.split) { 'usage' => '사용량 비율로', 'equal' => '똑같이', _ => '면적 비율로' };
      return ItemCalc(
        chip: methodChip(item),
        formula: (p == null || pool == null)
            ? '${_sourceText(item)} − 호실 사용분 → $howName 나눔'
            : '${won(cost ?? 0)} − 사용분 ${won(used ?? 0)} = ${won(pool)} → $howName',
        steps: [
          '전체 금액: ${_sourceText(item)}${cost != null && p != null ? ' = ${won(cost)}' : ''}',
          '호실 사용분 합계(${of?.label ?? '사용분 항목'})${used != null ? ': ${won(used)}' : ''}',
          '남는 금액(공용분) = 전체 금액 − 호실 사용분${pool != null ? ' = ${won(pool)}' : ''}',
          if (scopeStep != null) scopeStep,
          ...s.steps,
        ],
        basisLabel: s.basisLabel,
        total: total,
        rows: rows(s.basis),
      );

    case ChargeMethod.fixedPerUnit:
      final amount = item.amount ?? 0;
      if (item.perUnitQty.isNotEmpty) {
        int qtyOf(UnitV2 u) => item.perUnitQty['${u.unitNumber}'] ?? 1;
        final count = scoped.fold<int>(0, (s, u) => s + qtyOf(u));
        final summary = qtySummary(item, units);
        return ItemCalc(
          chip: methodChip(item),
          formula: '1대당 ${won(amount)} × 대수${summary == null ? ' (모두 1대)' : ' ($summary)'}',
          steps: [
            '1대당 금액: ${won(amount)}',
            '호실 금액 = 1대당 금액 × 그 호실 대수 — 대상 호실 대수 합계 $count대',
            if (scopeStep != null) scopeStep,
            '0대인 호실은 내지 않습니다. 명세서에는 \'${item.label}(2대)\'처럼 보입니다',
          ],
          basisLabel: '대수',
          total: total,
          rows: rows((u, b) => '${qtyOf(u)}대'),
        );
      }
      final own = item.perUnit.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
      return ItemCalc(
        chip: methodChip(item),
        formula: '호실마다 ${won(amount)}${own.isEmpty ? '' : ' · ${own.length}곳은 따로 정함'}',
        steps: [
          '호실마다 ${won(amount)}',
          if (own.isNotEmpty) '따로 정한 호실: ${own.map((e) => '${e.key}호 ${won(e.value)}').join(', ')}',
          if (scopeStep != null) scopeStep,
        ],
        basisLabel: '기준',
        total: total,
        rows: rows((u, b) => item.perUnit.containsKey('${u.unitNumber}') ? '따로 정함' : '기본'),
      );

    case ChargeMethod.percentOf:
      final refs = item.refs.map((r) => plan.items.where((x) => x.code == r).map((x) => x.label).firstOrNull ?? '없는 항목').toList();
      final rate = dec((item.rate ?? 0) * 100);
      final refsText = refs.length == 1 ? refs.first : '(${refs.join(' + ')})';
      return ItemCalc(
        chip: methodChip(item),
        formula: '$refsText × $rate%',
        steps: [
          '기준 금액 = ${refs.join(' + ')} (호실마다, 반올림 전 금액)',
          if (scopeStep != null) scopeStep,
          '호실 금액 = 기준 금액 × $rate%',
        ],
        basisLabel: '기준 금액',
        total: total,
        rows: rows((u, b) {
          if (b == null) return '-';
          final base = b.lines.where((l) => item.refs.contains(l.code)).fold<double>(0, (s, l) => s + l.raw);
          return won(base);
        }),
      );

    case ChargeMethod.unitAttr:
      return ItemCalc(
        chip: methodChip(item),
        formula: '호실 화면에서 호실마다 정해 둔 금액',
        steps: ['호실 화면 › 호실 › \'고정 금액\'을 그대로 받습니다', if (scopeStep != null) scopeStep],
        basisLabel: '정해 둔 금액',
        total: total,
        rows: rows((u, b) => won(u.baseCost)),
      );

    case ChargeMethod.direct:
      return ItemCalc(
        chip: methodChip(item),
        formula: '정산 2단계(고지서)에서 그달 호실마다 넣은 금액',
        steps: ['정산 2단계(고지서) 화면에서 그달 호실별 금액을 직접 넣습니다', if (scopeStep != null) scopeStep],
        basisLabel: '입력',
        total: total,
        rows: rows((u, b) => '직접 입력'),
      );
  }
}

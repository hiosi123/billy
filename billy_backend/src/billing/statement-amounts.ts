import type { LegacySheetRow } from '../bills/excel.service';
import { EngineGroupTotal, EngineLine } from './engine/types';
import { StatementSettings } from './entities/building-setting.entity';

/** 명세서 금액 계산에 쓰는 확정 명세서 한 장(months.service statements() 의 부분). */
export interface StatementAmounts {
  chargeMonth: string;
  unitName: string;
  area: number;
  lines: unknown;
  groups: unknown;
  total: number;
  plan: { roundingMode: 'end' | 'item' } | null;
}

/** 기존 양식 칸에 들어가는 항목 코드(legacy-v1). 이 코드만으로 된 명세서는 기존 양식으로 낸다. */
const LEGACY_FEE_CODES = ['general', 'inspection', 'fire_mgmt', 'elevator', 'septic', 'elec_mgmt', 'parking'];
const LEGACY_CODES = new Set([
  ...LEGACY_FEE_CODES,
  'fire_insurance',
  'elec_usage',
  'elec_common',
  'elec_vat',
  'elec_fund',
  'tv',
  'water_supply',
  'water_sewer',
  'water_common',
]);

export function isLegacyCompatible(lines: EngineLine[], groups: EngineGroupTotal[]): boolean {
  const codes = new Set(lines.map((l) => l.code));
  for (const c of codes) if (!LEGACY_CODES.has(c)) return false;
  for (const c of [...LEGACY_FEE_CODES, 'elec_usage', 'elec_common', 'elec_vat', 'elec_fund', 'water_supply', 'water_sewer', 'water_common']) {
    if (!codes.has(c)) return false;
  }
  const g = new Set(groups.map((x) => x.group));
  return g.has('fee') && g.has('electricity') && g.has('water');
}

/**
 * 원 단위 줄 값 — 각 줄은 자기 금액(raw)의 내림이나 올림이고, 줄의 합은 정확히 target 이 되게 끝전 1원을
 * 소수점 아래가 큰 줄부터 붙인다(최대 잉여 방식).
 */
export function apportionWon(raws: number[], target: number): number[] {
  const out = raws.map((r) => Math.floor(r));
  let rest = target - out.reduce((s, v) => s + v, 0);
  const order = raws.map((r, i) => ({ i, frac: r - Math.floor(r) })).sort((a, b) => b.frac - a.frac || a.i - b.i);
  for (let k = 0; rest > 0 && k < order.length; k++, rest--) out[order[k].i]++;
  for (let k = order.length - 1; rest < 0 && k >= 0; k--, rest++) out[order[k].i]--;
  return out;
}

/**
 * 명세서에 찍는 줄 금액(원 단위). 사장님 결정(2026-12-01): 소계·합계·납부 금액은 예전 그대로 두고, 줄만 10원 아래를
 * 버리지 않고 원 단위로 보여 준다 — 묶음마다 줄의 합 = 그 묶음 원 단위 합계(group.amount)라서, 줄을 더해 10원 아래를
 * 버리면 소계와 똑같다. item 모드는 저장된 금액이 곧 청구 금액이라 그대로. 숨긴 줄도 합에는 들어간다.
 */
export function wonLines(lines: EngineLine[], groups: EngineGroupTotal[], mode?: string, targets: Record<string, { codes: string[]; target: number }> = {}): Map<string, number> {
  const out = new Map<string, number>();
  if (mode === 'item') {
    for (const l of lines) out.set(l.code, l.amount);
    return out;
  }
  const sets = [
    ...Object.values(targets),
    ...groups
      .filter((g) => !targets[g.group])
      .map((g) => ({ codes: lines.filter((l) => l.group === g.group).map((l) => l.code), target: g.amount })),
  ];
  for (const { codes, target } of sets) {
    const ls = codes.map((c) => lines.find((l) => l.code === c)).filter((l): l is EngineLine => !!l);
    apportionWon(ls.map((l) => l.raw), target).forEach((v, i) => out.set(ls[i].code, v));
  }
  return out;
}

/**
 * 확정 명세서 → 기존 양식 값.
 * - values(소계·총계·납기 내/후 금액·연체료): 예전 식 그대로 — 끝자리 단위 아래를 버려 찍는다. 금액은 한 칸도 안 바뀐다.
 * - exactValues(줄): 원 단위(wonLines). 관리비 7줄의 합 = 반올림 전 7항목 합의 원 단위(예전 소계가 버린 자리까지),
 *   전기·수도 줄의 합 = 그 묶음 원 단위 합계. 줄을 더해 10원 아래를 버리면 소계와 같다.
 * - TV 수신료 줄을 보여 준다(양식에 칸이 없어 전기 소계에만 숨어 있었다).
 * item 모드(줄마다 잘라 더함)는 저장된 금액·합이 곧 명세서 값이라 그대로 쓰고 연체료만 따로 자른다.
 */
export function toLegacyRow(st: StatementAmounts, lateRate: number, unit = 10): LegacySheetRow {
  const lines = st.lines as EngineLine[];
  const groups = st.groups as EngineGroupTotal[];
  const raw = (c: string) => lines.find((l) => l.code === c)?.raw ?? 0;
  const amount = (c: string) => lines.find((l) => l.code === c)?.amount ?? 0;
  const group = (g: string) => groups.find((x) => x.group === g)!;
  const tv = lines.find((l) => l.code === 'tv' && !l.hidden);
  const item = st.plan?.roundingMode === 'item';

  let values: Record<string, number>;
  if (item) {
    const cut = (v: number) => Math.floor(v / unit) * unit;
    const totalFee = group('fee').amount;
    const eTotal = group('electricity').amount;
    const wTotal = group('water').amount;
    const eLate = cut(eTotal * lateRate);
    const wLate = cut(wTotal * lateRate);
    const lateFee = cut(totalFee * lateRate);
    values = {
      totalFeeWI: LEGACY_FEE_CODES.reduce((s, c) => s + amount(c), 0),
      totalFee,
      lateFee,
      totalLateFee: totalFee + lateFee,
      ElectricityCostTotal: eTotal,
      WaterCostTotal: wTotal,
      TotalCost: eTotal + wTotal,
      ElectricityLateCost: eLate,
      WaterLateCost: wLate,
      TotalLateCost: eTotal + wTotal + eLate + wLate,
    };
  } else {
    // 예전 식 그대로(excel.service makeBillExcel 과 같다)
    const totalFeeWI = LEGACY_FEE_CODES.reduce((s, c) => s + raw(c), 0);
    const totalFee = group('fee').raw;
    const lateFee = totalFee * lateRate;
    const eTotal = group('electricity').amount;
    const wTotal = group('water').amount;
    const totalCost = Math.round(group('electricity').raw + group('water').raw);
    const eLate = eTotal * lateRate;
    const wLate = wTotal * lateRate;
    values = {
      totalFeeWI,
      totalFee,
      lateFee,
      totalLateFee: totalFee + lateFee,
      ElectricityCostTotal: eTotal,
      WaterCostTotal: wTotal,
      TotalCost: totalCost,
      ElectricityLateCost: eLate,
      WaterLateCost: wLate,
      TotalLateCost: eLate + wLate + totalCost,
    };
  }

  // 관리비 7줄은 예전 소계(반올림 전 7항목 합의 10원 아래 버림)와 맞게 '반올림 전 합의 원 단위 내림'에 맞춘다
  const fee7 = { codes: LEGACY_FEE_CODES, target: Math.floor(LEGACY_FEE_CODES.reduce((s, c) => s + raw(c), 0)) };
  const won = wonLines(lines, groups, st.plan?.roundingMode, {
    fee: fee7,
    fire: { codes: ['fire_insurance'], target: Math.round(raw('fire_insurance')) },
  });
  const w = (c: string) => won.get(c) ?? amount(c);
  return {
    name: st.unitName,
    area: st.area,
    chargeMonth: st.chargeMonth,
    extraElectricityLine: tv ? { label: tv.label, amount: w('tv') } : undefined,
    values,
    exactValues: {
      GeneralManagementFee: w('general'),
      PublicInspectionFee: w('inspection'),
      FireManagementFee: w('fire_mgmt'),
      ElevatorMaintenanceFee: w('elevator'),
      SepticTankManagementFee: w('septic'),
      ElectricalManagementFee: w('elec_mgmt'),
      ParkingManagementFee: w('parking'),
      fireInsuranceFee: w('fire_insurance'),
      ElectricityCost: w('elec_usage'),
      ElectricityCostCommon: w('elec_common'),
      ElectricityCostTax: w('elec_vat'),
      ElectricityCostFund: w('elec_fund'),
      WaterCostSupply: w('water_supply'),
      WaterCostSewer: w('water_sewer'),
      WaterCostCommon: w('water_common'),
    },
  };
}

/** 납부 기한: dueDay 가 있으면 고지월의 그날, 없으면 고지월 말일(기존 양식: 사용월 다음 달 말일). */
export function dueDate(month: string, dueDay?: number): string {
  const y = parseInt(month.slice(0, 4), 10);
  const m = parseInt(month.slice(4, 6), 10); // 사용월
  const invoiceLast = new Date(Date.UTC(y, m + 1, 0)).getUTCDate(); // 고지월(사용월+1) 말일
  const day = Math.min(dueDay ?? invoiceLast, invoiceLast);
  const inv = new Date(Date.UTC(y, m, 1));
  return `${inv.getUTCFullYear()}-${String(inv.getUTCMonth() + 1).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

/** 명세서에 찍히는 납부 금액 — 앱과 입금 기록도 이 금액을 쓴다(반올림 전 합계와 몇 원씩 다르다). */
export interface Payable {
  due: number;
  dueOn: string;
  /** 기존 양식은 고지서가 두 장(관리비 · 징수대행)이라 따로 낸다. 한 장이면 비어 있다. */
  slips: { label: string; amount: number }[];
}

export function payables(statements: StatementAmounts[], s: StatementSettings): Payable[] {
  const legacy = statements.every((x) => isLegacyCompatible(x.lines as EngineLine[], x.groups as EngineGroupTotal[]));
  const unit = s.truncateUnit ?? (legacy ? 10 : 1);
  // 엑셀에 찍는 방식과 같다(excel.service money)
  const cut = (v: number) => (unit === 1 ? Math.round(v) : Math.floor(v / unit) * unit);
  return statements.map((x) => {
    if (!legacy) return { due: cut(x.total), dueOn: dueDate(x.chargeMonth, s.dueDay ?? undefined), slips: [] };
    const v = toLegacyRow(x, s.lateFeeRate ?? 0.02, unit).values;
    const slips = [
      { label: '관리비', amount: cut(v.totalFee) },
      { label: '전기·수도', amount: cut(v.TotalCost) },
    ];
    // 기존 양식의 납부 기한은 늘 고지월 말일이다
    return { due: slips[0].amount + slips[1].amount, dueOn: dueDate(x.chargeMonth), slips };
  });
}

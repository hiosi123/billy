import * as ExcelJS from 'exceljs';
import { computePlan } from './engine/engine';
import { EngineUnitResult } from './engine/types';
import { basicV1Plan, legacyV1Plan } from './presets';
import { apportionWon, payables, toLegacyRow } from './statement-amounts';
import { StatementExcelService } from './statement-excel.service';
import { ExcelService, LEGACY_TEMPLATE_TEXT } from '../bills/excel.service';
import { BUILDING_ROOMS, MONTHS } from './testing/golden-2026';
import { GOLDEN_BASE_COST, GOLDEN_FEES, toEngineInput } from './testing/engine-input';

const FEE_CODES = ['general', 'inspection', 'fire_mgmt', 'elevator', 'septic', 'elec_mgmt', 'parking'];
const floor10 = (v: number) => Math.floor(v / 10) * 10;

/** 엔진 결과 한 호실 → 확정 명세서 모양(months.service statements() 가 돌려주는 값). */
function asStatement(u: EngineUnitResult, roundingMode: 'end' | 'item') {
  return {
    statementId: u.unitNumber,
    unitId: u.unitId,
    chargeMonth: '202609',
    unitNumber: u.unitNumber,
    unitName: `${u.unitNumber}호`,
    area: u.area,
    usage: u.usage,
    lines: u.lines,
    groups: u.groups,
    total: u.total.amount,
    status: 'issued',
    issuedAt: null,
    paidAmount: 0,
    paidAt: null,
    memo: null,
    plan: { preset: 'legacy-v1', groups: [], roundingMode },
  };
}

/** 운영 2026-09 숫자로 확정했다고 치고 기존 양식 엑셀을 만든 뒤 다시 읽는다. */
async function renderGolden(roundingMode: 'end' | 'item') {
  const { bills, input } = MONTHS['202609'];
  const plan = { ...legacyV1Plan(GOLDEN_FEES), roundingMode };
  const result = computePlan(plan, toEngineInput(BUILDING_ROOMS, bills, input, GOLDEN_BASE_COST));
  const rows = result.units.map((u) => toLegacyRow(asStatement(u, roundingMode) as any, 0.02, 10));
  const excel = new ExcelService(null as any, null as any);
  const { buffer } = await excel.renderLegacyTemplate(rows, LEGACY_TEMPLATE_TEXT);
  const wb = new ExcelJS.Workbook();
  await wb.xlsx.load(buffer as any);
  return { wb, result };
}

const won = (ws: ExcelJS.Worksheet, ref: string) => {
  const v = ws.getCell(ref).value;
  return typeof v === 'string' ? Number(v.replace(/,/g, '')) : NaN;
};
const sum = (ws: ExcelJS.Worksheet, col: string, from: number, to: number) => {
  let s = 0;
  for (let r = from; r <= to; r++) s += won(ws, `${col}${r}`);
  return s;
};

describe('명세서 — 금액 칸은 예전 그대로, 줄만 원 단위(사장님 결정 2026-12-01)', () => {
  it('기존 방식 요금표의 기본 반올림은 end', () => {
    expect(legacyV1Plan().roundingMode).toBe('end');
  });

  it('apportionWon: 각 값은 내림·올림 중 하나, 합은 정확히 target', () => {
    expect(apportionWon([1.6, 2.6, 3.2], 7)).toEqual([2, 2, 3]);
    expect(apportionWon([1.6, 2.6, 3.2], 8)).toEqual([2, 3, 3]);
    expect(apportionWon([10, 20.4, 2500], 2530)).toEqual([10, 20, 2500]);
    expect(apportionWon([0.5, 0.5], 1)).toEqual([1, 0]);
  });

  it('기존 양식: 소계·총계·납기 금액은 예전 식 그대로, 줄은 원 단위이고 더해서 10원 아래를 버리면 소계와 같다', async () => {
    const { wb, result } = await renderGolden('end');
    expect(wb.worksheets).toHaveLength(result.units.length);
    result.units.forEach((u, i) => {
      const ws = wb.worksheets[i];
      const line = (code: string) => u.lines.find((l) => l.code === code)!;
      const group = (g: string) => u.groups.find((x) => x.group === g)!;
      const at = (ref: string) => [ws.name, ref, won(ws, ref)];
      const want = (ref: string, v: number) => [ws.name, ref, v];
      const raw7 = FEE_CODES.reduce((s, c) => s + line(c).raw, 0);
      const e = group('electricity');
      const w = group('water');

      // 금액 칸 — 예전 식(excel.service makeBillExcel)과 한 칸도 다르지 않다
      expect(at('G12')).toEqual(want('G12', floor10(raw7)));
      expect(at('G14')).toEqual(want('G14', floor10(group('fee').raw)));
      expect(at('G31')).toEqual(want('G31', floor10(e.amount)));
      expect(at('G35')).toEqual(want('G35', floor10(w.amount)));
      expect(at('G36')).toEqual(want('G36', floor10(Math.round(e.raw + w.raw))));
      expect(at('AD5')).toEqual(want('AD5', floor10(group('fee').raw * 0.02)));
      expect(at('AB7')).toEqual(want('AB7', floor10(group('fee').raw * 1.02)));
      expect(at('AD26')).toEqual(want('AD26', floor10(e.amount * 0.02)));
      expect(at('AD27')).toEqual(want('AD27', floor10(w.amount * 0.02)));
      expect(at('AB29')).toEqual(want('AB29', floor10(e.amount * 0.02 + w.amount * 0.02 + Math.round(e.raw + w.raw))));

      // 줄 — 원 단위(자기 금액의 내림이나 올림), TV 수신료 줄이 보인다
      FEE_CODES.forEach((c, k) => expect(Math.abs(won(ws, `G${5 + k}`) - line(c).raw)).toBeLessThan(1));
      ['elec_usage', 'elec_common', 'elec_vat', 'elec_fund', 'tv'].forEach((c, k) => expect(Math.abs(won(ws, `G${26 + k}`) - line(c).raw)).toBeLessThan(1));
      ['water_supply', 'water_sewer', 'water_common'].forEach((c, k) => expect(Math.abs(won(ws, `G${32 + k}`) - line(c).raw)).toBeLessThan(1));
      expect(ws.getCell('B30').value).toBe('TV 수신료');
      expect(won(ws, 'G30')).toBe(2500);

      // 줄을 더해 10원 아래를 버리면 소계·총계가 나온다 — 입점주가 계산기로 더해 봐도 맞는다
      expect(at('G12')).toEqual(want('G12', floor10(sum(ws, 'G', 5, 11))));
      expect(at('G14')).toEqual(want('G14', floor10(sum(ws, 'G', 5, 11) + won(ws, 'G13'))));
      expect(at('G31')).toEqual(want('G31', floor10(sum(ws, 'G', 26, 30))));
      expect(at('G35')).toEqual(want('G35', floor10(sum(ws, 'G', 32, 34))));
      expect(at('G36')).toEqual(want('G36', floor10(sum(ws, 'G', 26, 30) + sum(ws, 'G', 32, 34))));
      expect(ws.getCell('B31').value).toBe('소계');
      expect(ws.getCell('A36').value).toBe('징수대행 총계');
      expect(ws.getCell('A40').value).toBe('당월납기내금액');
      expect(won(ws, 'G40')).toBe(won(ws, 'G36'));

      // 가운데·오른쪽 칸은 줄을 내리지 않았고, 전기료 세로 제목이 TV 줄까지 덮는다
      expect(ws.getCell('W30').value).toContain('징수대행 체납금현황');
      expect(ws.getCell('L31').value).toContain('영수하였습니다');
      expect((ws.model as any).merges).toEqual(expect.arrayContaining(['A26:A31', 'B30:F30', 'G30:K30', 'A41:F41', 'G41:K41']));
      expect(ws.getCell('A41').value).toBe('납부기한일자');
    });
  });

  it('일반 양식(요금표를 바꾼 건물): 소계·합계는 예전 그대로, 줄은 원 단위이고 묶음 줄의 합 = 그 묶음 원 단위 합계', async () => {
    const units = [
      { unitId: 1, unitNumber: 101, name: 'A', area: 33.3, baseCost: 0 },
      { unitId: 2, unitNumber: 102, name: 'B', area: 66.7, baseCost: 0 },
    ];
    const plan = { ...basicV1Plan(), roundingMode: 'end' as const };
    plan.items = plan.items.map((i) => (i.group === 'fee' ? { ...i, amount: 123457 } : i));
    const r = computePlan(plan, {
      units,
      meters: [
        { unitId: 1, electricity: 123.4, water: 7 },
        { unitId: 2, electricity: 345.6, water: 11 },
      ],
      inputs: { E_COST: 98765, E_USAGE: 500, W_TOTAL: 54321 },
    });
    const statements = r.units.map((u) => ({ ...asStatement(u, 'end'), statementId: u.unitId, unitName: u.name }));
    const svc = new StatementExcelService(
      { statements: async () => statements } as any,
      { get: async () => ({ truncateUnit: 10, lateFeeRate: 0.02, payPlace: '', bankAccount: '', notice: '', managerTitle: '' }) } as any,
      new ExcelService(null as any, null as any),
      { query: async () => [{ building_name: '시험' }] } as any,
    );
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load((await svc.build(1, '202609')).buffer as any);
    for (const u of r.units) {
      const ws = wb.getWorksheet(`${u.unitNumber}호 ${u.name}`)!;
      const rows: { a: string; b: string; c: number }[] = [];
      ws.eachRow((row) => rows.push({ a: String(row.getCell(1).value ?? ''), b: String(row.getCell(2).value ?? ''), c: row.getCell(3).value as number }));
      let lineSum = 0;
      let gi = 0;
      for (const x of rows) {
        if (x.b.endsWith(' 소계')) {
          const g = u.groups[gi++];
          expect([x.b, lineSum]).toEqual([x.b, g.amount]); // 줄의 합 = 묶음 원 단위 합계
          expect([x.b, x.c]).toEqual([x.b, floor10(g.amount)]); // 소계 = 예전 그대로
          lineSum = 0;
        } else if (x.b && typeof x.c === 'number' && x.a !== '합계' && x.a !== '납기 후 금액') {
          expect(Number.isInteger(x.c)).toBe(true);
          lineSum += x.c;
        }
      }
      expect(rows.find((x) => x.a === '합계')!.c).toBe(floor10(u.total.amount));
      expect(rows.find((x) => x.a === '납기 후 금액')!.c).toBe(floor10(u.total.amount * 1.02));
    }
  });
});

describe('명세서 — TV 수신료 호실별 대수', () => {
  it('기존 양식: TV 줄 이름에 대수가 붙고 금액 = 2,500 × 대수, 소계는 줄의 합에서 10원 절삭', async () => {
    const { bills, input } = MONTHS['202609'];
    const plan = legacyV1Plan(GOLDEN_FEES);
    plan.items = plan.items.map((i) => (i.code === 'tv' ? { ...i, perUnitQty: { '101': 2, '102': 0, '301': 3 } } : i));
    const result = computePlan(plan, toEngineInput(BUILDING_ROOMS, bills, input, GOLDEN_BASE_COST));
    const rows = result.units.map((u) => toLegacyRow(asStatement(u, 'end') as any, 0.02, 10));
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load((await new ExcelService(null as any, null as any).renderLegacyTemplate(rows, LEGACY_TEMPLATE_TEXT)).buffer as any);
    const want: Record<number, [string, number]> = { 101: ['TV 수신료(2대)', 5000], 102: ['TV 수신료(0대)', 0], 103: ['TV 수신료(1대)', 2500], 301: ['TV 수신료(3대)', 7500] };
    result.units.forEach((u, i) => {
      const ws = wb.worksheets[i];
      const [label, amount] = want[u.unitNumber] ?? ['TV 수신료(1대)', 2500];
      expect([u.unitNumber, ws.getCell('B30').value, won(ws, 'G30')]).toEqual([u.unitNumber, label, amount]);
      expect(won(ws, 'G31')).toBe(floor10(sum(ws, 'G', 26, 30)));
      expect(won(ws, 'G31')).toBe(floor10(u.groups.find((g) => g.group === 'electricity')!.amount));
    });
  });
});

describe('명세서 — 항목마다(item) 요금표', () => {
  it('엔진: 소계 = 줄 금액의 합, 합계 = 소계의 합(원 단위 — 끝자리는 명세서에서만 버린다)', () => {
    const { bills, input } = MONTHS['202609'];
    const plan = { ...legacyV1Plan(GOLDEN_FEES), roundingMode: 'item' as const };
    const r = computePlan(plan, toEngineInput(BUILDING_ROOMS, bills, input, GOLDEN_BASE_COST));
    expect(r.units).toHaveLength(7);
    for (const u of r.units) {
      for (const l of u.lines) expect(Number.isInteger(l.amount)).toBe(true);
      for (const g of u.groups) expect(g.amount).toBe(u.lines.filter((l) => l.group === g.group).reduce((s, l) => s + l.amount, 0));
      expect(u.total.amount).toBe(u.groups.reduce((s, g) => s + g.amount, 0));
    }
    expect(r.warnings).toEqual([]);
  });

  it('엑셀: 줄은 원 단위, 줄을 더해 10원 아래를 버리면 소계·총계, 납기 후 = 납기 내 + 연체료', async () => {
    const { wb } = await renderGolden('item');
    for (const ws of wb.worksheets) {
      const at = (ref: string) => [ws.name, ref, won(ws, ref)];
      const want = (ref: string, v: number) => [ws.name, ref, v];
      expect(at('G12')).toEqual(want('G12', floor10(sum(ws, 'G', 5, 11))));
      expect(at('G14')).toEqual(want('G14', floor10(sum(ws, 'G', 5, 11) + won(ws, 'G13'))));
      expect(at('G31')).toEqual(want('G31', floor10(sum(ws, 'G', 26, 30))));
      expect(at('G35')).toEqual(want('G35', floor10(sum(ws, 'G', 32, 34))));
      expect(at('G36')).toEqual(want('G36', floor10(sum(ws, 'G', 26, 30) + sum(ws, 'G', 32, 34))));
      expect(won(ws, 'AB6') + won(ws, 'AD5')).toBe(won(ws, 'AB7'));
    }
  });
});

describe('payables — 앱이 보여 주는 납부 금액', () => {
  it('기존 양식: 엑셀에 찍힌 관리비 총계와 징수대행 총계를 더한 값과 같다', async () => {
    const { wb, result } = await renderGolden('end');
    const due = payables(result.units.map((u) => asStatement(u, 'end') as any), { truncateUnit: 10, lateFeeRate: 0.02 });
    due.forEach((d, i) => {
      const ws = wb.worksheets[i];
      expect(d.slips.map((s) => s.amount)).toEqual([won(ws, 'AB6'), won(ws, 'AB28')]);
      expect(d.due).toBe(won(ws, 'AB6') + won(ws, 'AB28'));
      expect(d.dueOn).toBe(ws.getCell('G19').value);
    });
  });
});

describe('명세서 — 검침현황 칸', () => {
  const render = async (meters?: any) => {
    const { bills, input } = MONTHS['202609'];
    const result = computePlan(legacyV1Plan(GOLDEN_FEES), toEngineInput(BUILDING_ROOMS, bills, input, GOLDEN_BASE_COST));
    const row = { ...toLegacyRow(asStatement(result.units[0], 'end') as any, 0.02, 10), meters };
    const { buffer } = await new ExcelService(null as any, null as any).renderLegacyTemplate([row], LEGACY_TEMPLATE_TEXT);
    const wb = new ExcelJS.Workbook();
    await wb.xlsx.load(buffer as any);
    return ['N24', 'P24', 'R24', 'N25', 'P25', 'R25'].map((c) => wb.worksheets[0].getCell(c).value);
  };

  it('지침과 사용량을 적고, 계량기가 여럿이면 한 줄에 하나씩, 고정 사용량은 사용량만 적는다', async () => {
    const cells = await render({
      electricity: { now: [12127, 43074], before: [12097.9, 41009.2], usage: 2093.9 },
      water: { now: [], before: [], usage: 4 },
    });
    expect(cells).toEqual(['12,127\n43,074', '12,097.9\n41,009.2', '2,093.9', null, null, '4']);
  });

  it('값을 모르면 0 이 아니라 빈칸', async () => {
    expect(await render()).toEqual([null, null, null, null, null, null]);
  });
});

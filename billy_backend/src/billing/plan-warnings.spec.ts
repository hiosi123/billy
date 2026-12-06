import { planWarnings } from './plan-warnings';
import { basicV1Plan, legacyV1Plan } from './presets';
import { GOLDEN_FEES } from './testing/engine-input';
import { EngineLine } from './engine/types';

const line = (code: string, label: string): EngineLine => ({ code, label, group: 'x', raw: 1, amount: 1 });
/** 10월 확정 명세서(기존 방식)의 줄 — 호실마다 같은 항목. */
const october: EngineLine[][] = [
  [
    line('general', '일반관리비'),
    line('inspection', '공용점검비'),
    line('fire_insurance', '화재보험료'),
    line('elec_vat', '부가가치세'),
    line('tv', 'TV 수신료(2대)'),
  ],
  [line('general', '일반관리비'), line('tv', 'TV 수신료')],
];

describe('요금표 경고(확정은 막지 않음)', () => {
  it('기존 방식 그대로면 경고 없음', () => {
    expect(planWarnings(legacyV1Plan(GOLDEN_FEES), october)).toEqual([]);
  });

  it("11월분 사고: '기본 상가형 · 관리비 0원'이면 0원 항목과 빠진 항목을 둘 다 알린다", () => {
    const w = planWarnings(basicV1Plan(), october);
    expect(w).toHaveLength(2);
    expect(w[0]).toContain('금액이 0원인 항목이 있습니다: 일반관리비, 청소비, 승강기유지비');
    expect(w[1]).toContain('지난달 명세서에 있던 항목이 이번 요금표에 없습니다: 공용점검비, 화재보험료, 부가가치세, TV 수신료');
  });

  it('매달 입력하는 금액(IN_…)과 고지서 금액으로 나누는 항목은 0원 경고 대상이 아니다', () => {
    const plan = basicV1Plan();
    plan.items = plan.items.map((i) => (i.code === 'general' ? { ...i, cost: { input: 'IN_GENERAL' } } : i.group === 'fee' ? { ...i, amount: 1000 } : i));
    expect(planWarnings(plan)).toEqual([]);
  });

  it('호실마다 같은 금액이 0원이어도 호실별 금액이 있으면 경고하지 않는다', () => {
    const plan = legacyV1Plan(GOLDEN_FEES);
    plan.items = plan.items.map((i) => (i.code === 'tv' ? { ...i, amount: 0, perUnit: { '101': 2500 } } : i));
    expect(planWarnings(plan)).toEqual([]);
    plan.items = plan.items.map((i) => (i.code === 'tv' ? { ...i, amount: 0, perUnit: {} } : i));
    expect(planWarnings(plan)[0]).toContain('TV 수신료');
  });

  it('지난달 명세서가 없으면 빠진 항목 검사는 하지 않는다', () => {
    expect(planWarnings(legacyV1Plan(GOLDEN_FEES), [])).toEqual([]);
  });
});

import { checkReading } from './read-checks';

/** 2026년 10월분 고지서에 적힌 숫자. */
const water = {
  values: { W_SUPPLY: 425020, W_SEWER: 569530, W_TOTAL: 1033360, W_USAGE: 269 },
  evidence: { base: 3400, fund: 40290, adjust: 0, relief: 0, discount: 4880, late: 0, fee: null, readingNow: 6405, readingBefore: 6136 },
};
const electricity = {
  values: { E_COST: 2545425, E_USAGE: 13124 },
  evidence: { vat: 254543, fund: 68720, rounding: -8, tv: 27500, billed: 2896180, usageLight: 5340, usageMid: 5266, usagePeak: 2518 },
};

describe('고지서 읽은 값 검산', () => {
  it('고지서대로 읽었으면 통과', () => {
    expect(checkReading('water', water.values, water.evidence)).toEqual({ ok: true, problems: [], skipped: [] });
    expect(checkReading('electricity', electricity.values, electricity.evidence)).toEqual({ ok: true, problems: [], skipped: [] });
  });

  it('하수도 요금 한 자리(569,530 → 569,630)를 잘못 읽으면 잡는다', () => {
    const r = checkReading('water', { ...water.values, W_SEWER: 569630 }, water.evidence);
    expect(r.ok).toBe(false);
    expect(r.problems).toEqual(['수도요금 합계가 맞지 않습니다: 계산한 값 1,033,460, 고지서 1,033,360']);
  });

  it("상수도를 '사용요금'이 아니라 맨 아래 '계' 행에서 읽으면 잡는다", () => {
    expect(checkReading('water', { ...water.values, W_SUPPLY: 423940 }, water.evidence).problems).toHaveLength(1);
  });

  it('사용량이 지침 차이·부하별 합과 다르면 잡는다', () => {
    expect(checkReading('water', { ...water.values, W_USAGE: 296 }, water.evidence).problems[0]).toContain('수도 지침 차이');
    expect(checkReading('electricity', { ...electricity.values, E_USAGE: 13142 }, electricity.evidence).problems[0]).toContain('전기 사용량 합계');
  });

  it('전기요금계 자리에 당월요금계를 읽으면 잡는다', () => {
    expect(checkReading('electricity', { ...electricity.values, E_COST: 2868680 }, electricity.evidence).ok).toBe(false);
  });

  it('못 읽은 칸은 문제로, 근거 칸이 없으면 건너뛴 검산으로 — 둘 다 통과는 아니다', () => {
    const missing = checkReading('electricity', { E_COST: null, E_USAGE: 13124 }, electricity.evidence);
    expect(missing.problems).toEqual(['전기요금계을(를) 읽지 못했습니다']);
    expect(checkReading('water', water.values, {})).toEqual({ ok: false, problems: [], skipped: ['수도요금 합계', '수도 지침 차이'] });
  });
});

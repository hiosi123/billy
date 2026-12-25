import { InvoiceMonth, invoiceWarnings } from './invoice-warnings';

const m = (month: string, W_TOTAL: number, W_SUPPLY: number, W_SEWER: number, W_USAGE: number, E_COST: number): InvoiceMonth => ({
  month,
  values: { W_TOTAL, W_SUPPLY, W_SEWER, W_USAGE, E_COST },
});
/** 2026년에 저장된 값 그대로(6월 사용량·8월 합계가 고지서와 다르다). */
const saved = [
  m('202605', 865980, 360240, 472360, 228, 2668095),
  m('202606', 812900, 339470, 441550, 236, 2963531),
  m('202607', 914980, 378580, 500800, 240, 3722590),
  m('202608', 914980, 374460, 493690, 237, 4877469),
  m('202609', 682770, 289420, 365710, 183, 3796266),
  m('202610', 1033360, 425020, 569630, 269, 2545425),
  m('202611', 792490, 331650, 429700, 210, 3019386),
];
const warn = (i: number) => invoiceWarnings(saved[i], saved.slice(Math.max(0, i - 6), i).reverse(), saved[i - 1]?.month ?? '');

describe('고지서 입력값 경고(확정은 막지 않음)', () => {
  it('8월에 7월 수도 합계가 남은 것과, 그래서 어긋난 나머지 금액을 알린다', () => {
    const w = warn(3);
    expect(w).toHaveLength(2);
    expect(w[0]).toContain('전체 수도요금이 지난달과 똑같은 914,980원');
    expect(w[1]).toContain('평소');
  });

  it('6월 수도 사용량이 틀린 것을 알린다', () => {
    expect(warn(1)).toHaveLength(1);
  });

  it('멀쩡한 달과 첫 달은 조용하다', () => {
    for (const i of [0, 2, 6]) expect(warn(i)).toEqual([]);
  });

  it('상수도 + 하수도가 전체보다 크면 알린다', () => {
    expect(invoiceWarnings(m('202612', 700000, 400000, 400000, 200, 0), [], '202611')[0]).toContain('보다 큽니다');
  });

  it('아직 안 넣은 칸(0)과 사용량이 적은 건물은 견주지 않는다', () => {
    expect(invoiceWarnings(m('202612', 0, 0, 0, 0, 0), [m('202611', 0, 0, 0, 0, 0)], '202611')).toEqual([]);
    expect(invoiceWarnings(m('202612', 30000, 9000, 9000, 10, 0), [m('202611', 40000, 9000, 9000, 10, 0)], '202611')).toEqual([]);
  });
});

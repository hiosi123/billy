import { checkAnswer, MeterInfo, parseAnswer, suggestReading } from './read-answer';

/** 2026년 8~10월분 저장값(행복마당 9월분 전기는 다른 줄 값이 잘못 들어간 실제 값). */
const meters: MeterInfo[] = [
  {
    meterId: 1, name: '고려신경-1', unitNumber: 301,
    history: [{ month: '202609', water: 6473, electricity: 7430.86 }, { month: '202610', water: 6483, electricity: 7502.16 }],
  },
  {
    meterId: 2, name: '행복마당', unitNumber: 103,
    history: [{ month: '202608', water: 777, electricity: 108347.5 }, { month: '202609', water: 781, electricity: 112073.7 }],
  },
  { meterId: 3, name: '천리안안과-3', unitNumber: 201, history: [{ month: '202610', water: 2633, electricity: 0 }] },
];
const check = (readings: object[]) => checkAnswer(parseAnswer({ readings }, meters, 1), meters);

describe('사진에서 읽은 답', () => {
  it('값이 적힌 자리를 받고, 틀린 자리는 답을 물리지 않고 버린다', () => {
    const a = parseAnswer(
      {
        readings: [
          { meterId: 1, type: 'electricity', value: 7628.71, photo: 1, box: [0.2, 0.2, 0.3, 0.05] },
          { meterId: 1, type: 'water', value: 6494, photo: 1, box: [0.9, 0.2, 0.3, 0.05] },
        ],
        invoices: { water: { values: { W_TOTAL: 10 }, areas: { W_TOTAL: { photo: 1, box: [0, 0, 1, 1] }, W_SEWER: { photo: 2, box: [0, 0, 1, 1] }, x: 1 } } },
      },
      meters,
      1,
    );
    expect(a.readings.map((r) => r.box)).toEqual([[0.2, 0.2, 0.3, 0.05], null]);
    expect(a.invoices.water!.areas).toEqual({ W_TOTAL: { photo: 1, box: [0, 0, 1, 1] } });
  });

  it('검침표대로 읽었으면 통과', () => {
    const c = check([
      { meterId: 1, type: 'electricity', value: 7628.71, before: 7502.16 },
      { meterId: 1, type: 'water', value: 6494, before: 6483 },
    ]);
    expect(c).toMatchObject({ ok: true, problems: [], warnings: [] });
  });

  it('맨 앞자리를 안 적은 지침과 소수점이 빠진 지침을 되짚는다', () => {
    expect(suggestReading(14765.4, 112073.7)).toBe(114765.4);
    expect(suggestReading(762871, 7502.16)).toBe(7628.71);
    expect(suggestReading(7628.71, 7502.16)).toBeNull();
    expect(suggestReading(2630, 2633)).toBeNull();
    expect(check([{ meterId: 2, type: 'electricity', value: 14765.4 }]).problems[0]).toContain('114,765.4');
  });

  it('검침표의 지난달 칸과 저장값이 다르면 사람에게 알린다', () => {
    const c = check([{ meterId: 2, type: 'electricity', value: 114765.4, before: 112643.9 }]);
    expect(c.ok).toBe(true);
    expect(c.warnings).toEqual(['행복마당 전기: 지난달 지침이 다릅니다 — 저장값 112,073.7, 검침표 112,643.9']);
  });

  it('지난달보다 작은 지침은 문제, 0 으로 저장된 빈칸은 견주지 않는다', () => {
    expect(check([{ meterId: 3, type: 'water', value: 2632 }]).problems).toHaveLength(1);
    expect(check([{ meterId: 3, type: 'electricity', value: 50, before: 40 }])).toMatchObject({ ok: true, warnings: [] });
  });

  it('흐린 칸과 갑자기 뛴 사용량은 알림', () => {
    const c = check([{ meterId: 1, type: 'water', value: 6600, unsure: true, note: '덧쓴 글씨' }]);
    expect(c.ok).toBe(true);
    expect(c.warnings).toHaveLength(2);
  });

  it('모양이 틀린 답은 받지 않는다', () => {
    const bad = (raw: Record<string, unknown>) => () => parseAnswer(raw, meters, 1);
    expect(bad({})).toThrow('읽은 값이 없습니다');
    expect(bad({ readings: [{ meterId: 9, type: 'water', value: 1 }] })).toThrow('이 건물 계량기가 아닙니다');
    expect(bad({ readings: [{ meterId: 1, type: 'gas', value: 1 }] })).toThrow('type');
    expect(bad({ readings: [{ meterId: 1, type: 'water', value: '6494' }] })).toThrow('숫자');
    expect(bad({ readings: [{ meterId: 1, type: 'water', value: 1 }, { meterId: 1, type: 'water', value: 2 }] })).toThrow('두 번');
    expect(bad({ invoices: { water: { values: { W_TOTAL: -1 } } } })).toThrow('W_TOTAL');
    expect(bad({ readings: [{ meterId: 1, type: 'water', value: 1, photo: 2 }] })).toThrow('사진 번호');
  });

  it('고지서와 검침이 섞여 와도 한 답에 담는다', () => {
    const a = parseAnswer({ invoices: { electricity: { values: { E_COST: 2545425, E_USAGE: 13124 }, photos: [1, 2] } }, readings: [{ meterId: 1, type: 'water', value: 6494, photo: 3 }] }, meters, 3);
    expect(a.invoices.electricity?.photos).toEqual([1, 2]);
    expect(a.readings[0].photo).toBe(3);
    expect(a.invoices.water).toBeNull();
    expect(checkAnswer(a, meters).skipped).toEqual(['전기 청구금액 합계', '전기 사용량 합계']);
  });
});

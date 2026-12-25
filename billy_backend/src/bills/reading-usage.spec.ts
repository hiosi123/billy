import { readingUsage } from './bill-calc';

describe('readingUsage — 전기와 수도는 따로 들어온다', () => {
  it('앞선 지침과의 차이에 배수를 곱한다', () => {
    expect(readingUsage(120, 100, 25, 0)).toEqual({ measure: 120, usage: 500 });
  });
  it('아직 읽지 않은 쪽(지침 0)을 한 바퀴 돈 것으로 보지 않는다', () => {
    expect(readingUsage(0, 9990, 1, 0)).toEqual({ measure: 0, usage: 0 });
  });
  it('앞선 기록이 없는 새 계량기는 이번 지침이 기준이라 사용량이 0 이다', () => {
    expect(readingUsage(500, null, 1, 0)).toEqual({ measure: 500, usage: 0 });
  });
  it('고정 사용량은 지침과 상관없이 그 값이다', () => {
    expect(readingUsage(0, 80, 1, 4)).toEqual({ measure: 0, usage: 4 });
  });
  it('지침이 줄었으면 한 바퀴 돈 것으로 본다(예전 그대로)', () => {
    expect(readingUsage(5, 9990, 25, 0)).toEqual({ measure: 5, usage: 375 });
  });
});

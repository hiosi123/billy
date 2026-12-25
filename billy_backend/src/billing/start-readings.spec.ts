import { startReadingIssues, StartReading } from './start-readings';
import { basicV1Plan, blankPlan } from './presets';

const r = (label: string, starting: boolean, utility: StartReading['utility'] = 'electricity'): StartReading => ({ label, utility, starting });

describe('startReadingIssues', () => {
  it('모든 계량기에 지난 지침이 없으면 확정을 막는다', () => {
    const issues = startReadingIssues(basicV1Plan(), [r('a', true), r('b', true)]);
    expect(issues).toHaveLength(1);
    expect(issues[0].level).toBe('error');
  });
  it('일부 계량기만 처음이면 이름을 알리고 막지 않는다', () => {
    const issues = startReadingIssues(basicV1Plan(), [r('a', false), r('새 계량기', true)]);
    expect(issues.map((i) => i.level)).toEqual(['warning']);
    expect(issues[0].message).toContain('새 계량기');
  });
  it('전기와 수도를 따로 본다', () => {
    const issues = startReadingIssues(basicV1Plan(), [r('a', false), r('a', true, 'water')]);
    expect(issues.map((i) => [i.level, i.message.slice(0, 2)])).toEqual([['error', '수도']]);
  });
  it('지난 지침이 있거나 요금표가 계량기를 쓰지 않으면 아무 말도 하지 않는다', () => {
    expect(startReadingIssues(basicV1Plan(), [r('a', false)])).toEqual([]);
    expect(startReadingIssues(blankPlan(), [r('a', true)])).toEqual([]);
  });
});

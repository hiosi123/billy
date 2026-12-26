import { ChargePlanDef, Utility } from './engine/types';

export interface StartReading {
  label: string;
  utility: Utility;
  /** 이번 달 지침은 있는데 앞선 지침이 없어 사용량을 셈할 수 없다. */
  starting: boolean;
}

const KO: Record<Utility, string> = { electricity: '전기', water: '수도' };

/**
 * 앞선 지침이 없는 계량기는 사용량이 0 이 된다. 모든 계량기가 그러면(새 건물의 첫 달) 고지서 금액이
 * 통째로 공용분이 되므로 확정을 막고, 일부만 그러면(계량기를 새로 단 호실) 알리기만 한다.
 * 요금표가 쓰지 않는 종류는 보지 않는다.
 */
export function startReadingIssues(plan: ChargePlanDef, readings: StartReading[]): { level: 'error' | 'warning'; message: string }[] {
  const issues: { level: 'error' | 'warning'; message: string }[] = [];
  for (const utility of ['electricity', 'water'] as const) {
    if (!plan.items.some((i) => i.utility === utility)) continue;
    const all = readings.filter((r) => r.utility === utility);
    const starting = all.filter((r) => r.starting);
    if (!starting.length) continue;
    const list = `${starting.slice(0, 5).map((r) => r.label).join(', ')}${starting.length > 5 ? ' 외' : ''}`;
    issues.push(
      starting.length === all.length
        ? {
            level: 'error',
            message: `${KO[utility]} 지침이 처음 들어온 달이라 사용량을 계산할 수 없습니다. 다음 달부터 정산하거나, 지난달 지침을 먼저 넣고 이번 달 검침을 다시 저장해주세요`,
          }
        : { level: 'warning', message: `${KO[utility]} 지난 지침이 없어 사용량이 0으로 계산된 계량기 ${starting.length}개: ${list}` },
    );
  }
  return issues;
}

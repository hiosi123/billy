import { ChargePlanDef, EngineLine } from './engine/types';

/**
 * 요금표가 이상해 보일 때 미리보기·정산 화면에 띄울 경고(확정은 막지 않는다).
 * 2026-12: 11월분 요금표가 '기본 상가형 · 관리비 0원'으로 잘못 저장돼 있었는데 아무 데서도 알려 주지 않았다.
 *  - 정해 둔 금액을 나누는 항목의 금액이 0원
 *  - 지난달 확정 명세서에 있던 항목이 이 요금표에 없음(요금표를 통째로 바꿨을 때)
 */
export function planWarnings(plan: ChargePlanDef, lastMonthLines: EngineLine[][] = []): string[] {
  const out: string[] = [];

  const zero = plan.items.filter((i) => {
    if (i.method === 'AREA_SPLIT' || i.method === 'EQUAL_SPLIT') return !i.cost?.input && !i.cost?.amount && !(i.amount ?? 0);
    if (i.method === 'FIXED_PER_UNIT') return !(i.amount ?? 0) && !Object.values(i.perUnit ?? {}).some((v) => v);
    return false;
  });
  if (zero.length) out.push(`금액이 0원인 항목이 있습니다: ${zero.map((i) => i.label).join(', ')} — 요금표에서 금액을 확인해주세요`);

  if (lastMonthLines.length) {
    const codes = new Set(plan.items.map((i) => i.code));
    const missing = new Map<string, string>(); // 코드 → 지난달 이름
    for (const lines of lastMonthLines) {
      for (const l of lines ?? []) {
        if (!codes.has(l.code) && !missing.has(l.code)) missing.set(l.code, String(l.label ?? l.code).replace(/\(\d+대\)$/, ''));
      }
    }
    if (missing.size) {
      out.push(`지난달 명세서에 있던 항목이 이번 요금표에 없습니다: ${[...missing.values()].join(', ')} — 요금표를 바꾼 게 맞는지 확인해주세요`);
    }
  }
  return out;
}

/** 한 달치 고지서 입력값(E_COST · W_TOTAL …). */
export interface InvoiceMonth {
  month: string;
  values: Record<string, number>;
}

const SAME_AS_LAST: [key: string, label: string][] = [
  ['E_COST', '전체 전기요금'],
  ['W_TOTAL', '전체 수도요금'],
];
/** 사용량이 이보다 적으면 기본요금 비중이 커서 1m³당 금액이 달마다 흔들린다 — 견주지 않는다. */
const MIN_WATER_USAGE = 50;
/** 물이용부담금처럼 사용량에 비례하는 나머지 금액이 지난 달들과 이만큼 넘게 다르면 옮겨 적은 값을 의심한다. */
const REST_TOLERANCE = 0.07;

const won = (n: number) => `${Math.round(n).toLocaleString('ko-KR')}원`;

function median(xs: number[]): number {
  const s = [...xs].sort((a, b) => a - b);
  const mid = Math.floor(s.length / 2);
  return s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

/** 전체 수도요금에서 상·하수도를 뺀 나머지의 1m³당 금액. 견줄 수 없는 달이면 null. */
function restPerUsage(v: Record<string, number>): number | null {
  const { W_TOTAL: total = 0, W_SUPPLY: supply = 0, W_SEWER: sewer = 0, W_USAGE: usage = 0 } = v;
  if (!(total > 0 && supply > 0 && sewer > 0 && usage >= MIN_WATER_USAGE)) return null;
  const rest = total - supply - sewer;
  return rest > 0 ? rest / usage : null;
}

/**
 * 손으로 넣은 고지서 금액이 이상해 보이면 알린다(확정은 막지 않는다).
 * 2026-12 점검: 8월 수도 합계에 7월 금액이 그대로 있었고, 6월 수도 사용량이 고지서와 달랐다.
 */
export function invoiceWarnings(current: InvoiceMonth, past: InvoiceMonth[], lastMonth: string): string[] {
  const out: string[] = [];
  const v = current.values;
  const last = past.find((p) => p.month === lastMonth);
  for (const [key, label] of SAME_AS_LAST) {
    if ((v[key] ?? 0) > 0 && last?.values[key] === v[key]) {
      out.push(`${label}이 지난달과 똑같은 ${won(v[key])}입니다. 이번 달 고지서 금액이 맞는지 확인해주세요`);
    }
  }

  const { W_TOTAL: total = 0, W_SUPPLY: supply = 0, W_SEWER: sewer = 0 } = v;
  if (total > 0 && supply + sewer > total) {
    out.push(`상수도와 하수도 요금의 합(${won(supply + sewer)})이 전체 수도요금(${won(total)})보다 큽니다. 고지서 금액을 확인해주세요`);
    return out;
  }
  const now = restPerUsage(v);
  const before = past.map((p) => restPerUsage(p.values)).filter((x): x is number => x !== null);
  if (now !== null && before.length) {
    const usual = median(before);
    if (Math.abs(now - usual) / usual > REST_TOLERANCE) {
      out.push(
        `전체 수도요금에서 상·하수도 요금을 뺀 나머지가 1m³당 ${won(now)}으로 평소(${won(usual)})와 다릅니다. 수도 고지서의 금액과 사용량을 확인해주세요`,
      );
    }
  }
  return out;
}

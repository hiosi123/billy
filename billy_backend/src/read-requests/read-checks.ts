import { READ_SPECS, Utility } from './read-fields';

export type ReadNumbers = Record<string, number | null>;

export interface InvoiceChecks {
  /** 못 읽은 칸도, 안 맞는 합도, 건너뛴 검산도 없다. */
  ok: boolean;
  problems: string[];
  /** 고지서에 근거 칸이 없어 하지 못한 검산. */
  skipped: string[];
}

const fmt = (n: number) => n.toLocaleString('ko-KR');

/** 고지서에 적힌 다른 숫자로 답을 검산한다. 합은 고지서에서 원 단위까지 맞으므로 조금만 달라도 잘못 읽은 것이다. */
export function checkInvoice(kind: Utility, values: ReadNumbers, evidence: ReadNumbers): InvoiceChecks {
  const problems: string[] = [];
  const skipped: string[] = [];
  for (const f of READ_SPECS[kind].values) {
    if (values[f.key] == null) problems.push(`${f.label}을(를) 읽지 못했습니다`);
  }

  const v = (key: string) => values[key] ?? evidence[key] ?? null;
  /** 더할 칸 − 뺄 칸 = total. 고지서에 없을 수 있는 칸(optional)은 0 으로 보고, 나머지가 하나라도 비면 건너뛴다. */
  const balance = (name: string, total: string, plus: string[], minus: string[] = [], optional: string[] = []) => {
    if ([total, ...plus, ...minus].some((k) => v(k) === null && !optional.includes(k))) {
      skipped.push(name);
      return;
    }
    const add = (keys: string[]) => keys.reduce((s, k) => s + (v(k) ?? 0), 0);
    const got = add(plus) - add(minus);
    if (Math.abs(got - v(total)!) > 0.5) problems.push(`${name}가 맞지 않습니다: 계산한 값 ${fmt(got)}, 고지서 ${fmt(v(total)!)}`);
  };

  if (kind === 'water') {
    const optional = ['adjust', 'late', 'fee', 'relief', 'discount'];
    balance('수도요금 합계', 'W_TOTAL', ['base', 'W_SUPPLY', 'W_SEWER', 'fund', 'adjust', 'late', 'fee'], ['relief', 'discount'], optional);
    balance('수도 지침 차이', 'W_USAGE', ['readingNow'], ['readingBefore']);
  } else {
    balance('전기 청구금액 합계', 'billed', ['E_COST', 'vat', 'fund', 'rounding', 'tv'], [], ['rounding', 'tv']);
    balance('전기 사용량 합계', 'E_USAGE', ['usageLight', 'usageMid', 'usagePeak']);
  }
  return { ok: problems.length === 0 && skipped.length === 0, problems, skipped };
}

import { BadRequestException } from '@nestjs/common';
import { checkInvoice, InvoiceChecks, ReadNumbers } from './read-checks';
import { READ_SPECS, ReadField, SIGNED_KEYS, UTILITIES, Utility, UTILITY_KO } from './read-fields';

const MAX_NUMBER = 1e12;
/** bills 의 지침 칸은 numeric(10,2). */
const MAX_MEASURE = 1e8;
const MAX_TEXT = 200;
/** 사용량이 지난달의 이 배수를 넘으면 사람이 한 번 더 보게 한다. */
const USAGE_JUMP = 3;

/** 사진 안의 자리 — 왼쪽 위 x · y, 너비 · 높이를 사진 크기에 대한 비율(0~1)로. */
export type Box = [number, number, number, number];

export interface InvoiceAnswer {
  values: ReadNumbers;
  evidence: ReadNumbers;
  /** 이 고지서가 찍힌 사진 번호(1부터). 화면이 그달 고지서 사진으로 보관한다. */
  photos: number[];
  /** 값이 적힌 자리(칸 키 → 사진 번호와 자리). 화면이 그 칸만 크게 보여 준다. */
  areas: Record<string, { photo: number; box: Box }>;
}

export interface MeterReading {
  meterId: number;
  type: Utility;
  value: number;
  /** 검침표에서 바로 앞 달 칸에 적힌 값. 저장된 지난달 값과 맞대 본다. 계량기 사진이면 null. */
  before: number | null;
  /** 이 값을 읽은 사진 번호(1부터). */
  photo: number | null;
  /** 이 값이 적힌 자리. 모르면 null — 화면은 사진 전체를 보여 준다. */
  box: Box | null;
  /** 글씨가 겹치거나 흐려 사람이 꼭 봐야 하는 칸. */
  unsure: boolean;
  note: string | null;
}

/** 어떤 사진이 와도 답은 이 모양 하나다. 사진에 없는 부분은 null 이나 빈 배열. */
export interface ReadAnswer {
  invoices: Record<Utility, InvoiceAnswer | null>;
  readings: MeterReading[];
  /** 읽었지만 어느 계량기인지 모르는 줄, 쓸모없는 사진. */
  leftovers: { label: string; value: number | null; note: string | null }[];
}

/** 이 건물 계량기와 요청한 달 앞의 저장값(옛 달 → 최근 달). */
export interface MeterInfo {
  meterId: number;
  name: string;
  unitNumber: number;
  history: { month: string; water: number | null; electricity: number | null }[];
}

export interface AnswerChecks {
  /** 못 읽은 칸도, 안 맞는 곳도, 건너뛴 검산도 없다. */
  ok: boolean;
  /** 잘못 읽은 듯한 곳 — 루틴이 사진을 다시 본다. */
  problems: string[];
  skipped: string[];
  /** 제대로 읽었어도 사람이 알아야 할 것. */
  warnings: string[];
  invoices: Record<Utility, InvoiceChecks | null>;
}

/** 답 모양이 맞는지 보고 정해진 칸만 남긴다. */
export function parseAnswer(raw: Record<string, unknown>, meters: MeterInfo[], photoCount: number): ReadAnswer {
  const photo = (v: unknown, name: string): number | null => {
    if (v === undefined || v === null) return null;
    if (!Number.isInteger(v) || (v as number) < 1 || (v as number) > photoCount) throw new BadRequestException(`${name} 는 1~${photoCount} 사이의 사진 번호여야 합니다`);
    return v as number;
  };
  const invoicesIn = isObject(raw.invoices) ? raw.invoices : {};
  const invoice = (kind: Utility): InvoiceAnswer | null => {
    const v = invoicesIn[kind];
    if (v === undefined || v === null) return null;
    if (!isObject(v) || !isObject(v.values)) throw new BadRequestException(`invoices.${kind} 는 { values, evidence } 여야 합니다`);
    return {
      values: pick(READ_SPECS[kind].values, v.values),
      evidence: pick(READ_SPECS[kind].evidence, isObject(v.evidence) ? v.evidence : {}),
      areas: areas(v.areas, READ_SPECS[kind].values, photoCount),
      photos: (Array.isArray(v.photos) ? v.photos : []).map((n) => photo(n, `invoices.${kind}.photos`)).filter((n) => n !== null),
    };
  };
  const known = new Set(meters.map((m) => m.meterId));
  const readings = list(raw.readings, 'readings').map((r, i): MeterReading => {
    const at = `readings[${i}]`;
    const meterId = r.meterId as number;
    if (!known.has(meterId)) throw new BadRequestException(`${at}.meterId 는 이 건물 계량기가 아닙니다. 모르는 줄은 leftovers 에 넣어 주세요`);
    if (!UTILITIES.includes(r.type as Utility)) throw new BadRequestException(`${at}.type 은 water 나 electricity 여야 합니다`);
    const value = measure(r.value, `${at}.value`);
    if (value === null) throw new BadRequestException(`${at}.value 가 없습니다. 못 읽은 칸은 빼고 leftovers 에 적어 주세요`);
    return {
      meterId,
      type: r.type as Utility,
      value,
      before: measure(r.before, `${at}.before`),
      photo: photo(r.photo, `${at}.photo`),
      box: box(r.box),
      unsure: r.unsure === true,
      note: text(r.note),
    };
  });
  const seen = new Set<string>();
  for (const r of readings) {
    const key = `${r.meterId}-${r.type}`;
    if (seen.has(key)) throw new BadRequestException(`계량기 ${r.meterId} 의 ${UTILITY_KO[r.type]} 지침이 두 번 있습니다`);
    seen.add(key);
  }
  const answer: ReadAnswer = {
    invoices: { water: invoice('water'), electricity: invoice('electricity') },
    readings,
    leftovers: list(raw.leftovers, 'leftovers').map((l, i) => ({
      label: text(l.label) ?? '',
      value: number(l.value, `leftovers[${i}].value`, false),
      note: text(l.note),
    })),
  };
  if (!answer.invoices.water && !answer.invoices.electricity && !readings.length) {
    throw new BadRequestException('읽은 값이 없습니다. 읽을 수 없는 사진이면 fail 로 알려 주세요');
  }
  return answer;
}

export function checkAnswer(answer: ReadAnswer, meters: MeterInfo[]): AnswerChecks {
  const problems: string[] = [];
  const skipped: string[] = [];
  const warnings: string[] = [];
  const invoices: AnswerChecks['invoices'] = { water: null, electricity: null };
  for (const kind of UTILITIES) {
    const inv = answer.invoices[kind];
    if (!inv) continue;
    const c = checkInvoice(kind, inv.values, inv.evidence);
    invoices[kind] = c;
    problems.push(...c.problems);
    skipped.push(...c.skipped);
  }
  const byId = new Map(meters.map((m) => [m.meterId, m]));
  for (const r of answer.readings) {
    const m = byId.get(r.meterId)!;
    const name = `${m.name} ${UTILITY_KO[r.type]}`;
    // 빈칸이 0 으로 저장된 달이 있어 0 은 모르는 값으로 본다.
    const past = m.history.map((h) => h[r.type]).filter((v): v is number => !!v);
    const last = past.at(-1);
    if (r.unsure) warnings.push(`${name}: 글씨가 분명하지 않습니다${r.note ? ` (${r.note})` : ''}`);
    if (last === undefined) continue;
    if (r.before !== null && Math.abs(r.before - last) > 0.005) {
      warnings.push(`${name}: 지난달 지침이 다릅니다 — 저장값 ${fmt(last)}, 검침표 ${fmt(r.before)}`);
    }
    const guess = suggestReading(r.value, last);
    const maybe = guess === null ? '' : ` (혹시 ${fmt(guess)}?)`;
    if (r.value < last) {
      problems.push(`${name}: 지침이 지난달보다 작습니다 — 지난달 ${fmt(last)}, 이번 ${fmt(r.value)}${maybe}`);
    } else if (guess !== null) {
      problems.push(`${name}: 지침이 지난달보다 너무 큽니다 — 지난달 ${fmt(last)}, 이번 ${fmt(r.value)}${maybe}`);
    } else if (past.length > 1) {
      const before = last - past.at(-2)!;
      const now = r.value - last;
      if (before > 0 && now > before * USAGE_JUMP) {
        warnings.push(`${name}: 사용량이 지난번의 ${USAGE_JUMP}배를 넘습니다 — 지난번 ${fmt(before)}, 이번 ${fmt(now)}(배수 곱하기 전)`);
      }
    }
  }
  return { ok: problems.length === 0 && skipped.length === 0, problems, skipped, warnings, invoices };
}

/**
 * 소수점이 빠졌거나(120737 → 12,073.7) 맨 앞자리를 안 적은(12,643.9 → 112,643.9) 지침을 되짚는다.
 * 지난달 이상 ~ 1.5배 이하가 되는 값이 있을 때만. 지난달이 100 미만이면 몇 배 뛰는 것이 정상일 수 있어 보지 않는다.
 */
export function suggestReading(value: number, last: number): number | null {
  if (last < 100) return null;
  const fits = (v: number) => v >= last && v <= last * 1.5;
  if (value >= last * 5) {
    for (const div of [10, 100, 1000]) if (fits(value / div)) return value / div;
    return null;
  }
  if (value >= last || value <= 0) return null;
  const place = 10 ** (Math.floor(Math.log10(value)) + 1);
  const withHead = Math.round((Math.floor(last / place) * place + value) * 1000) / 1000;
  return place <= last && fits(withHead) ? withHead : null;
}

const fmt = (n: number) => n.toLocaleString('ko-KR', { maximumFractionDigits: 3 });
/** 자리는 보기 편하라고 받는 것이라, 모양이 틀리면 답 전체를 물리지 않고 버린다. */
function box(v: unknown): Box | null {
  if (!Array.isArray(v) || v.length !== 4 || !v.every((n) => typeof n === 'number' && n >= 0 && n <= 1)) return null;
  const [x, y, w, h] = v as Box;
  return w > 0 && h > 0 && x + w <= 1.001 && y + h <= 1.001 ? [x, y, w, h] : null;
}

function areas(v: unknown, fields: ReadField[], photoCount: number): InvoiceAnswer['areas'] {
  const out: InvoiceAnswer['areas'] = {};
  if (!isObject(v)) return out;
  for (const { key } of fields) {
    const a = v[key];
    if (!isObject(a)) continue;
    const at = box(a.box);
    const no = a.photo as number;
    if (at && Number.isInteger(no) && no >= 1 && no <= photoCount) out[key] = { photo: no, box: at };
  }
  return out;
}

const isObject = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);
const text = (v: unknown) => (typeof v === 'string' && v.trim() ? v.trim().slice(0, MAX_TEXT) : null);

function list(v: unknown, name: string): Record<string, unknown>[] {
  if (v === undefined || v === null) return [];
  if (!Array.isArray(v) || v.length > 200 || !v.every(isObject)) throw new BadRequestException(`${name} 는 객체 배열이어야 합니다`);
  return v;
}

function number(v: unknown, name: string, signed: boolean): number | null {
  if (v === undefined || v === null) return null;
  if (typeof v !== 'number' || !Number.isFinite(v) || Math.abs(v) >= MAX_NUMBER || (v < 0 && !signed)) {
    throw new BadRequestException(`${name} 는 숫자나 null 이어야 합니다`);
  }
  return v;
}

function measure(v: unknown, name: string): number | null {
  const n = number(v, name, false);
  if (n !== null && n >= MAX_MEASURE) throw new BadRequestException(`${name} 이(가) 너무 큽니다`);
  return n;
}

const pick = (fields: ReadField[], from: Record<string, unknown>): ReadNumbers =>
  Object.fromEntries(fields.map((f) => [f.key, number(from[f.key], f.key, SIGNED_KEYS.has(f.key))]));

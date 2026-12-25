export const UTILITIES = ['water', 'electricity'] as const;
export type Utility = (typeof UTILITIES)[number];
export const UTILITY_KO: Record<Utility, string> = { water: '수도', electricity: '전기' };

export interface ReadField {
  key: string;
  label: string;
  /** 고지서 어디에서 읽는지 — 루틴에 그대로 보낸다. */
  where: string;
}

export interface ReadSpec {
  /** 정산에 쓰는 값(calc_inputs 칸). */
  values: ReadField[];
  /** 검산에만 쓰는 값. 고지서에 없으면 null. */
  evidence: ReadField[];
}

/** 음수로 적히는 칸(원단위절사·정산). 나머지는 고지서에 적힌 대로 0 이상. */
export const SIGNED_KEYS = new Set(['adjust', 'rounding']);

export const READ_SPECS: Record<Utility, ReadSpec> = {
  water: {
    values: [
      { key: 'W_SUPPLY', label: '상수도 요금', where: "'상수도' 열의 '사용요금' 행. 맨 아래 '계' 행이 아니다" },
      { key: 'W_SEWER', label: '하수도 요금', where: "'하수도(지하수)' 열의 '사용요금' 행" },
      { key: 'W_TOTAL', label: '전체 수도요금', where: "'계' 열의 맨 아래 '계' 행 = 당월 고지금액" },
      { key: 'W_USAGE', label: '전체 수도 사용량(m³)', where: "'사용량 비교' 표의 당월 상수도" },
    ],
    evidence: [
      { key: 'base', label: '기본요금', where: "'기본요금' 행의 '계' 열" },
      { key: 'fund', label: '물이용부담금', where: "'물이용부담금' 열의 '사용요금' 행" },
      { key: 'adjust', label: '정산금액(±)', where: "'정산금액(±)' 행의 '계' 열. 빼는 금액이면 음수" },
      { key: 'relief', label: '감면금액(-)', where: "'감면금액(-)' 행의 '계' 열. 적힌 대로 양수" },
      { key: 'discount', label: '할인금액(-)', where: "'할인금액(-)' 행의 '계' 열. 적힌 대로 양수" },
      { key: 'late', label: '월연체금(+)', where: "'월연체금(+)' 행의 '계' 열" },
      { key: 'fee', label: '성능검사수수료', where: "'성능검사수수료' 행의 '계' 열" },
      { key: 'readingNow', label: '당월지침', where: "'당월지침'의 상수도" },
      { key: 'readingBefore', label: '전월지침', where: "'전월지침'의 상수도" },
    ],
  },
  electricity: {
    values: [
      { key: 'E_COST', label: '전기요금계', where: "'청구내역'의 '전기요금계' = 전자세금계산서의 공급가액. 당월요금계·청구금액이 아니다" },
      { key: 'E_USAGE', label: '당월 사용량(kWh)', where: "내역서 '사용량 비교'의 당월 = '계절별 사용량'의 합계" },
    ],
    evidence: [
      { key: 'vat', label: '부가가치세', where: "'청구내역'의 '부가가치세'" },
      { key: 'fund', label: '전력기금', where: "'청구내역'의 '전력기금'" },
      { key: 'rounding', label: '원단위절사', where: "'청구내역'의 '원단위절사'. 적힌 대로 음수" },
      { key: 'tv', label: 'TV수신료', where: "'청구내역'의 'TV수신료'" },
      { key: 'billed', label: '청구금액', where: "맨 아래 '청구금액'" },
      { key: 'usageLight', label: '경부하 사용량', where: "'지침 및 사용량' 표의 '사용량' 행, 유효 경부하" },
      { key: 'usageMid', label: '중간부하 사용량', where: "같은 행, 유효 중간부하" },
      { key: 'usagePeak', label: '최대부하 사용량', where: "같은 행, 유효 최대부하" },
    ],
  },
};

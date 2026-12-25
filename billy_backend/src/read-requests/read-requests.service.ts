import { BadRequestException, ConflictException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { randomUUID } from 'crypto';
import { DataSource } from 'typeorm';
import { LEGACY_COLUMNS } from '../billing/months.service';
import { MigrationService } from '../database/migration.service';
import { PhotoUrlService } from '../upload/photo-url.service';
import { checkReading, ReadNumbers } from './read-checks';
import { READ_SPECS, ReadField, ReadKind, SIGNED_KEYS } from './read-fields';

const LEASE_MINUTES = 10;
const MAX_ATTEMPTS = 3;
const MAX_NUMBER = 1e12;

interface Row {
  request_id: number;
  building_id: number;
  charge_month: string;
  kind: ReadKind;
  photos: string[];
  status: string;
  lease_token: string | null;
  leased_until: Date | null;
  result: { values: ReadNumbers; evidence: ReadNumbers } | null;
  checks: { ok: boolean; problems: string[]; skipped: string[] } | null;
  error: string | null;
  created_at: Date;
  finished_at: Date | null;
}

/**
 * 고지서 읽기 요청 줄. 서버는 AI 를 부르지 않는다 — 루틴이 집어(claim) 읽고 답(result)을 올린다.
 * 답은 calc_inputs 에 저장하지 않는다. 사람이 화면에서 확인하고 저장한 값과 나란히 남아, 얼마나 맞았는지 셀 수 있다.
 */
@Injectable()
export class ReadRequestsService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly migrations: MigrationService,
    private readonly photoUrls: PhotoUrlService,
  ) {}

  // ── 화면 ────────────────────────────────────────────────

  /** 새 요청. 같은 달·같은 고지서의 끝나지 않은 요청은 취소한다(사진을 다시 올린 경우). */
  async create(buildingId: number, month: string, kind: ReadKind, photos: string[], userId: number) {
    this.assertReady();
    this.assertMonth(month);
    for (const p of photos) {
      if (!this.photoUrls.keyOf(p)?.startsWith('bill/')) throw new BadRequestException('업로드한 고지서 사진 주소가 아닙니다');
    }
    const stored = photos.map((p) => this.photoUrls.toStored(p));
    const row = await this.dataSource.transaction(async (em) => {
      // 같은 건물에서 동시에 만들면 하나씩 — '끝나지 않은 요청은 하나' 유니크 인덱스에 부딪히지 않게
      await em.query('SELECT 1 FROM buildings WHERE building_id = $1 FOR UPDATE', [buildingId]);
      await em.query(
        `UPDATE read_requests SET status = 'cancelled', finished_at = now()
         WHERE building_id = $1 AND charge_month = $2 AND kind = $3 AND status IN ('queued', 'reading')`,
        [buildingId, month, kind],
      );
      const rows = await em.query(
        `INSERT INTO read_requests (building_id, charge_month, kind, photos, requested_by) VALUES ($1, $2, $3, $4, $5) RETURNING *`,
        [buildingId, month, kind, JSON.stringify(stored), userId],
      );
      return rows[0] as Row;
    });
    return this.toView(row);
  }

  /** 그달의 고지서 종류별 마지막 요청. */
  async latest(buildingId: number, month: string) {
    this.assertReady();
    this.assertMonth(month);
    await this.failExhausted();
    const rows: Row[] = await this.dataSource.query(
      `SELECT DISTINCT ON (kind) * FROM read_requests WHERE building_id = $1 AND charge_month = $2 ORDER BY kind, request_id DESC`,
      [buildingId, month],
    );
    return Promise.all(rows.map((r) => this.toView(r)));
  }

  private async toView(r: Row) {
    return {
      requestId: r.request_id,
      month: r.charge_month,
      kind: r.kind,
      status: r.status,
      photos: await this.photoUrls.toViewAll(r.photos),
      values: r.result?.values ?? null,
      checks: r.checks,
      error: r.error,
      createdAt: r.created_at,
      finishedAt: r.finished_at,
    };
  }

  // ── 루틴 ────────────────────────────────────────────────

  /** 하나 집기. 신호가 끊긴(빌린 시간이 지난) 요청도 다시 집는다. 없으면 null. */
  async claim() {
    this.assertReady();
    await this.failExhausted();
    const token = randomUUID();
    const res = await this.dataSource.query(
      `UPDATE read_requests SET status = 'reading', attempts = attempts + 1, lease_token = $1,
              leased_until = now() + make_interval(mins => $2)
       WHERE request_id = (
         SELECT request_id FROM read_requests
         WHERE status = 'queued' OR (status = 'reading' AND leased_until < now() AND attempts < $3)
         ORDER BY request_id LIMIT 1 FOR UPDATE SKIP LOCKED)
       RETURNING *`,
      [token, LEASE_MINUTES, MAX_ATTEMPTS],
    );
    const row: Row | undefined = res[0][0];
    if (!row) return { request: null };
    return {
      request: {
        requestId: row.request_id,
        leaseToken: token,
        leasedUntil: row.leased_until,
        month: row.charge_month,
        kind: row.kind,
        photos: await this.photoUrls.toViewAll(row.photos),
        fields: READ_SPECS[row.kind],
        example: await this.example(row),
      },
    };
  }

  /** 올리기 전 검산(쓰기 없음) — 안 맞으면 루틴이 그 칸을 다시 본다. */
  async check(id: number, leaseToken: string, values: Record<string, unknown>, evidence: Record<string, unknown> = {}) {
    const row = await this.leased(id, leaseToken);
    const n = this.numbers(row.kind, values, evidence);
    return checkReading(row.kind, n.values, n.evidence);
  }

  /** 답 올리기. 검산이 안 맞아도 받는다 — 사람이 볼 때 어디가 의심되는지 함께 보인다. */
  async submit(id: number, leaseToken: string, values: Record<string, unknown>, evidence: Record<string, unknown> = {}) {
    const row = await this.leased(id, leaseToken);
    const n = this.numbers(row.kind, values, evidence);
    const checks = checkReading(row.kind, n.values, n.evidence);
    await this.finish(id, leaseToken, 'done', { result: n, checks });
    return { status: 'done', checks };
  }

  async fail(id: number, leaseToken: string, reason: string) {
    await this.leased(id, leaseToken);
    await this.finish(id, leaseToken, 'failed', { error: reason });
    return { status: 'failed' };
  }

  private async finish(id: number, leaseToken: string, status: 'done' | 'failed', set: { result?: unknown; checks?: unknown; error?: string }) {
    const res = await this.dataSource.query(
      `UPDATE read_requests SET status = $3, result = $4, checks = $5, error = $6, finished_at = now()
       WHERE request_id = $1 AND lease_token = $2 AND status = 'reading' RETURNING request_id`,
      [id, leaseToken, status, set.result ? JSON.stringify(set.result) : null, set.checks ? JSON.stringify(set.checks) : null, set.error ?? null],
    );
    if (!res[0].length) throw new ConflictException('그새 취소됐거나 다른 루틴이 집은 요청입니다');
  }

  private async leased(id: number, leaseToken: string): Promise<Row> {
    this.assertReady();
    const rows: Row[] = await this.dataSource.query('SELECT * FROM read_requests WHERE request_id = $1', [id]);
    if (!rows.length) throw new NotFoundException('읽기 요청을 찾을 수 없습니다');
    if (rows[0].status !== 'reading' || rows[0].lease_token !== leaseToken) {
      throw new ConflictException('그새 취소됐거나 다른 루틴이 집은 요청입니다');
    }
    return rows[0];
  }

  /** 여러 번 집었는데 답이 없으면 실패로 끝낸다. */
  private async failExhausted() {
    await this.dataSource.query(
      `UPDATE read_requests SET status = 'failed', error = '읽기가 끝나지 않았습니다', finished_at = now()
       WHERE status = 'reading' AND leased_until < now() AND attempts >= $1`,
      [MAX_ATTEMPTS],
    );
  }

  /**
   * 같은 건물의 지난 정답 견본. 검산을 통과했고 사람이 저장한 값과도 같은 것만 쓴다 —
   * 손으로 잘못 옮겨 적은 달을 견본으로 주면 틀린 자리를 가르치게 된다.
   */
  private async example(row: Row) {
    const keys = READ_SPECS[row.kind].values.map((f) => f.key);
    const same = keys.map((k) => `(r.result->'values'->>'${k}')::numeric = c.${LEGACY_COLUMNS[k]}`).join(' AND ');
    const rows: Row[] = await this.dataSource.query(
      `SELECT r.* FROM read_requests r
       JOIN calc_inputs c ON c.building_id = r.building_id AND c.charge_month = r.charge_month
       WHERE r.building_id = $1 AND r.kind = $2 AND r.charge_month <> $3 AND r.status = 'done' AND (r.checks->>'ok')::boolean AND ${same}
       ORDER BY r.charge_month DESC, r.request_id DESC LIMIT 1`,
      [row.building_id, row.kind, row.charge_month],
    );
    if (!rows.length) return null;
    return { month: rows[0].charge_month, photos: await this.photoUrls.toViewAll(rows[0].photos), ...rows[0].result! };
  }

  private numbers(kind: ReadKind, values: Record<string, unknown>, evidence: Record<string, unknown>) {
    const pick = (fields: ReadField[], from: Record<string, unknown>): ReadNumbers =>
      Object.fromEntries(
        fields.map((f) => {
          const raw = from?.[f.key];
          if (raw === undefined || raw === null) return [f.key, null];
          if (typeof raw !== 'number' || !Number.isFinite(raw) || Math.abs(raw) >= MAX_NUMBER || (raw < 0 && !SIGNED_KEYS.has(f.key))) {
            throw new BadRequestException(`${f.key} 는 숫자나 null 이어야 합니다`);
          }
          return [f.key, raw];
        }),
      );
    return { values: pick(READ_SPECS[kind].values, values), evidence: pick(READ_SPECS[kind].evidence, evidence) };
  }

  private assertMonth(month: string) {
    if (!/^\d{4}(0[1-9]|1[0-2])$/.test(month ?? '')) throw new BadRequestException('월은 YYYYMM 형식이어야 합니다');
  }

  private assertReady() {
    if (!this.migrations.getStatus().applied.includes('006_read_requests')) {
      throw new ServiceUnavailableException('새 기능용 데이터베이스가 아직 준비되지 않았습니다. 잠시 뒤 다시 시도해주세요.');
    }
  }
}

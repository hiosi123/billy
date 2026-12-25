import { BadRequestException, ConflictException, Injectable, NotFoundException, ServiceUnavailableException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { randomUUID } from 'crypto';
import { DataSource } from 'typeorm';
import { LEGACY_COLUMNS } from '../billing/months.service';
import { MigrationService } from '../database/migration.service';
import { PhotoUrlService } from '../upload/photo-url.service';
import { AnswerChecks, checkAnswer, MeterInfo, parseAnswer, ReadAnswer } from './read-answer';
import { READ_SPECS, Utility } from './read-fields';
import { RoutineTriggerService } from './routine-trigger.service';

const LEASE_MINUTES = 10;
const MAX_ATTEMPTS = 3;
/** 계량기마다 함께 보내는 지난 지침의 달 수 — 검침표의 줄과 달 칸을 숫자로 맞추는 데 쓴다. */
const HISTORY_MONTHS = 4;
/** 깨운 작업이 이만큼 지나도 집지 않으면 다시 깨운다. */
const REFIRE_MINUTES = 5;
const MAX_FIRES = 3;

export interface ReadHint {
  meterId: number;
  type: Utility;
}

interface Row {
  request_id: number;
  building_id: number;
  charge_month: string;
  hint: ReadHint | null;
  photos: string[];
  status: string;
  lease_token: string | null;
  leased_until: Date | null;
  result: ReadAnswer | null;
  checks: AnswerChecks | null;
  error: string | null;
  created_at: Date;
  finished_at: Date | null;
}

/**
 * 사진 읽기 요청 줄. 서버는 AI 를 부르지 않는다 — 루틴이 집어(claim) 읽고 답(result)을 올린다.
 * 고지서·손글씨 검침표·계량기 중 무엇이든 받고, 답은 늘 같은 모양(ReadAnswer)이다.
 * 답은 정산 표(calc_inputs·bills)에 저장하지 않는다. 사람이 화면에서 확인하고 저장한 값과 나란히 남아, 얼마나 맞았는지 셀 수 있다.
 */
@Injectable()
export class ReadRequestsService {
  constructor(
    private readonly dataSource: DataSource,
    private readonly migrations: MigrationService,
    private readonly photoUrls: PhotoUrlService,
    private readonly trigger: RoutineTriggerService,
    private readonly config: ConfigService,
  ) {}

  // ── 화면 ────────────────────────────────────────────────

  async create(buildingId: number, month: string, photos: string[], hint: ReadHint | undefined, userId: number) {
    this.assertReady();
    this.assertMonth(month);
    for (const p of photos) {
      if (!/^(bill|meter)\//.test(this.photoUrls.keyOf(p) ?? '')) throw new BadRequestException('업로드한 사진 주소가 아닙니다');
    }
    if (hint) {
      const found = await this.dataSource.query('SELECT 1 FROM rooms WHERE room_id = $1 AND building_id = $2', [hint.meterId, buildingId]);
      if (!found.length) throw new BadRequestException('이 건물의 계량기가 아닙니다');
    }
    const rows: Row[] = await this.dataSource.query(
      `INSERT INTO read_requests (building_id, charge_month, photos, hint, requested_by) VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [buildingId, month, JSON.stringify(photos.map((p) => this.photoUrls.toStored(p))), hint ? JSON.stringify({ meterId: hint.meterId, type: hint.type }) : null, userId],
    );
    await this.wakeRoutine();
    return this.toView(rows[0]);
  }

  /** 그달의 읽기 요청, 새것부터. enabled 가 false 면 읽을 루틴이 없으니 화면은 이 기능을 감춘다. */
  async list(buildingId: number, month: string) {
    this.assertReady();
    this.assertMonth(month);
    await this.failExhausted();
    await this.wakeRoutine();
    const rows: Row[] = await this.dataSource.query(
      `SELECT * FROM read_requests WHERE building_id = $1 AND charge_month = $2 ORDER BY request_id DESC LIMIT 50`,
      [buildingId, month],
    );
    return { enabled: !!this.config.get<string>('READ_RUNNER_TOKEN')?.trim(), requests: await Promise.all(rows.map((r) => this.toView(r))) };
  }

  /**
   * 저장하지 않기로 한 요청을 사진과 함께 지운다. 이미 정산에 붙었거나 다른 요청도 쓰는 사진은 남긴다.
   * 사진을 못 지워도 요청은 지운 것이다 — 화면에 다시 나오지 않는 것이 먼저다.
   */
  async remove(buildingId: number, month: string, id: number) {
    this.assertReady();
    this.assertMonth(month);
    const res = await this.dataSource.query(
      'DELETE FROM read_requests WHERE request_id = $1 AND building_id = $2 AND charge_month = $3 RETURNING photos',
      [id, buildingId, month],
    );
    const row: Pick<Row, 'photos'> | undefined = res[0][0];
    if (!row) throw new NotFoundException('읽기 요청을 찾을 수 없습니다');
    const used = await this.dataSource.query(
      `SELECT p FROM unnest($1::text[]) p
       WHERE EXISTS (SELECT 1 FROM read_requests WHERE photos ? p)
          OR EXISTS (SELECT 1 FROM bills WHERE water_meter_photo = p OR electricity_meter_photo = p)
          OR EXISTS (SELECT 1 FROM calc_inputs WHERE water_photo = p OR strpos(elec_photos, p) > 0)`,
      [row.photos],
    );
    const keep = new Set(used.map((u: { p: string }) => u.p));
    const photosDeleted = await this.photoUrls.removeAll(row.photos.filter((p) => !keep.has(p)));
    return { deleted: true, photosDeleted };
  }

  private async toView(r: Row) {
    return {
      requestId: r.request_id,
      month: r.charge_month,
      hint: r.hint,
      status: r.status,
      photos: await this.photoUrls.toViewAll(r.photos),
      answer: r.result,
      checks: r.checks,
      error: r.error,
      createdAt: r.created_at,
      finishedAt: r.finished_at,
    };
  }

  /**
   * 기다리는 요청이 있으면 작업을 깨운다. 한 번 깨어난 작업은 줄이 빌 때까지 집으므로,
   * 지금 읽는 작업이 있거나 방금 깨웠으면 또 깨우지 않는다(실행 횟수 한도가 있다).
   */
  private async wakeRoutine() {
    if (!this.trigger.enabled) return;
    const res = await this.dataSource.query(
      `UPDATE read_requests SET fired_at = now(), fire_count = fire_count + 1
       WHERE request_id = (
         SELECT request_id FROM read_requests WHERE status = 'queued' AND fire_count < $2 ORDER BY request_id LIMIT 1 FOR UPDATE SKIP LOCKED)
         AND NOT EXISTS (SELECT 1 FROM read_requests WHERE status = 'reading' AND leased_until > now())
         AND NOT EXISTS (SELECT 1 FROM read_requests WHERE status = 'queued' AND fired_at > now() - make_interval(mins => $1))
       RETURNING request_id`,
      [REFIRE_MINUTES, MAX_FIRES],
    );
    if (res[0].length) await this.trigger.fire();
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
        photos: await this.photoUrls.toViewAll(row.photos),
        hint: row.hint,
        invoiceFields: READ_SPECS,
        meters: await this.meters(row),
        examples: { water: await this.example(row, 'water'), electricity: await this.example(row, 'electricity') },
      },
    };
  }

  /** 올리기 전 검산(쓰기 없음) — 안 맞으면 루틴이 그 칸을 다시 본다. */
  async check(id: number, leaseToken: string, answer: Record<string, unknown>) {
    const row = await this.leased(id, leaseToken);
    const meters = await this.meters(row);
    return checkAnswer(parseAnswer(answer, meters, row.photos.length), meters);
  }

  /** 답 올리기. 검산이 안 맞아도 받는다 — 사람이 볼 때 어디가 의심되는지 함께 보인다. */
  async submit(id: number, leaseToken: string, answer: Record<string, unknown>) {
    const row = await this.leased(id, leaseToken);
    const meters = await this.meters(row);
    const result = parseAnswer(answer, meters, row.photos.length);
    const checks = checkAnswer(result, meters);
    await this.finish(id, leaseToken, 'done', { result, checks });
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

  /** 이 건물 계량기와 지난 지침. 요청한 달의 저장값은 보내지 않는다 — 사진 대신 그 값을 베끼지 않게. */
  private async meters(row: Row): Promise<MeterInfo[]> {
    const rows = await this.dataSource.query(
      `SELECT r.room_id, r.room_number, r.room_name, r.measure_machine, h.charge_month, h.water_measure, h.electricity_measure
       FROM rooms r
       LEFT JOIN LATERAL (
         SELECT charge_month, water_measure, electricity_measure FROM bills
         WHERE room_id = r.room_id AND charge_month < $2 ORDER BY charge_month DESC LIMIT $3) h ON true
       WHERE r.building_id = $1 ORDER BY r.room_number, r.room_id, h.charge_month`,
      [row.building_id, row.charge_month, HISTORY_MONTHS],
    );
    const num = (v: unknown) => (v === null ? null : Number(v));
    const byId = new Map<number, MeterInfo>();
    for (const r of rows) {
      const m = byId.get(r.room_id) ?? { meterId: r.room_id, name: r.measure_machine || r.room_name, unitNumber: r.room_number, history: [] };
      if (r.charge_month) m.history.push({ month: r.charge_month, water: num(r.water_measure), electricity: num(r.electricity_measure) });
      byId.set(r.room_id, m);
    }
    return [...byId.values()];
  }

  /**
   * 같은 건물의 지난 고지서 정답 견본. 검산을 통과했고 사람이 저장한 값과도 같은 것만 쓴다 —
   * 손으로 잘못 옮겨 적은 달을 견본으로 주면 틀린 자리를 가르치게 된다.
   */
  private async example(row: Row, kind: Utility) {
    const inv = `r.result->'invoices'->'${kind}'`;
    const same = READ_SPECS[kind].values.map((f) => `(${inv}->'values'->>'${f.key}')::numeric = c.${LEGACY_COLUMNS[f.key]}`).join(' AND ');
    const rows: Row[] = await this.dataSource.query(
      `SELECT r.* FROM read_requests r
       JOIN calc_inputs c ON c.building_id = r.building_id AND c.charge_month = r.charge_month
       WHERE r.building_id = $1 AND r.charge_month <> $2 AND r.status = 'done'
         AND (r.checks->'invoices'->'${kind}'->>'ok')::boolean AND ${same}
       ORDER BY r.charge_month DESC, r.request_id DESC LIMIT 1`,
      [row.building_id, row.charge_month],
    );
    if (!rows.length) return null;
    return { month: rows[0].charge_month, photos: await this.photoUrls.toViewAll(rows[0].photos), ...rows[0].result!.invoices[kind]! };
  }

  private assertMonth(month: string) {
    if (!/^\d{4}(0[1-9]|1[0-2])$/.test(month ?? '')) throw new BadRequestException('월은 YYYYMM 형식이어야 합니다');
  }

  private assertReady() {
    if (!this.migrations.getStatus().applied.includes('007_read_any_photo')) {
      throw new ServiceUnavailableException('새 기능용 데이터베이스가 아직 준비되지 않았습니다. 잠시 뒤 다시 시도해주세요.');
    }
  }
}

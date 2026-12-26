import { Injectable, NotFoundException } from '@nestjs/common';
import * as ExcelJS from 'exceljs';
import { DataSource } from 'typeorm';
import { ExcelService, LegacySheetRow } from '../bills/excel.service';
import { EngineGroupTotal, EngineLine } from './engine/types';
import { MonthsService } from './months.service';
import { LEGACY_STATEMENT_SETTINGS, SettingsService } from './settings.service';
import { StatementSettings } from './entities/building-setting.entity';
import { dueDate, isLegacyCompatible, toLegacyRow, wonLines } from './statement-amounts';

type StatementView = Awaited<ReturnType<MonthsService['statements']>>[number];

/** 확정 명세서 → 엑셀. 금액은 확정 때 저장한 값 그대로(다시 계산하지 않는다). */
@Injectable()
export class StatementExcelService {
  constructor(
    private readonly months: MonthsService,
    private readonly settings: SettingsService,
    private readonly excel: ExcelService,
    private readonly dataSource: DataSource,
  ) {}

  async build(buildingId: number, month: string): Promise<{ buffer: Buffer; filename: string }> {
    const statements = await this.months.statements(buildingId, month);
    if (statements.length === 0) throw new NotFoundException('확정된 명세서가 없습니다. 먼저 확정해주세요');
    const settings = await this.settings.get(buildingId);
    const legacy = statements.every((s) => isLegacyCompatible(s.lines, s.groups));
    const unit = settings.truncateUnit ?? 10;
    const meters = legacy ? await this.meterCells(buildingId, month, statements) : new Map<number, LegacySheetRow['meters']>();
    const { buffer } = legacy
      ? await this.excel.renderLegacyTemplate(
          statements.map((s) => ({ ...toLegacyRow(s, settings.lateFeeRate ?? 0.02, unit), meters: meters.get(s.unitNumber) })),
          {
            managerTitle: settings.managerTitle ?? '',
            payPlace: settings.payPlace ?? '',
            notice: settings.notice ?? '',
            meterDay: settings.meterDay ?? 15,
            truncateUnit: unit,
            defaultNotice: LEGACY_STATEMENT_SETTINGS.notice,
          },
        )
      : await this.generic(buildingId, month, statements, settings);
    return { buffer, filename: `billy_${month}.xlsx` };
  }

  /** 호실별 검침현황. 사용량은 확정 때 값이고, 지침은 확정 뒤에 고쳐져 사용량과 안 맞으면 비운다. */
  private async meterCells(buildingId: number, month: string, statements: StatementView[]): Promise<Map<number, LegacySheetRow['meters']>> {
    const rows: any[] = await this.dataSource.query(
      `SELECT u.unit_number, b.electricity_measure, b.electricity_usage, b.water_measure, b.water_usage,
              (SELECT p.electricity_measure FROM bills p WHERE p.room_id = b.room_id AND p.charge_month < $2 AND p.electricity_measure > 0
               ORDER BY p.charge_month DESC LIMIT 1) AS electricity_before,
              (SELECT p.water_measure FROM bills p WHERE p.room_id = b.room_id AND p.charge_month < $2 AND p.water_measure > 0
               ORDER BY p.charge_month DESC LIMIT 1) AS water_before
       FROM bills b JOIN unit_meters um ON um.room_id = b.room_id JOIN units u ON u.unit_id = um.unit_id
       WHERE b.building_id = $1 AND b.charge_month = $2 ORDER BY b.room_id`,
      [buildingId, month],
    );
    const cells = (s: StatementView, type: 'electricity' | 'water') => {
      const mine = rows.filter((r) => Number(r.unit_number) === s.unitNumber);
      const usage = Number(s.usage?.[type] ?? 0);
      const same = Math.abs(mine.reduce((sum, r) => sum + Number(r[`${type}_usage`]), 0) - usage) < 0.01;
      const read = same ? mine.filter((r) => Number(r[`${type}_measure`]) > 0 && r[`${type}_before`] !== null) : [];
      return { now: read.map((r) => Number(r[`${type}_measure`])), before: read.map((r) => Number(r[`${type}_before`])), usage };
    };
    return new Map(statements.map((s) => [s.unitNumber, { electricity: cells(s, 'electricity'), water: cells(s, 'water') }]));
  }

  /** 항목을 바꾼 건물용 명세서 — 호실마다 시트(묶음별 항목·소계·합계·납부 안내) + 전체 요약. */
  private async generic(buildingId: number, month: string, statements: StatementView[], s: StatementSettings): Promise<{ buffer: Buffer }> {
    const b = await this.dataSource.query('SELECT building_name FROM buildings WHERE building_id = $1', [buildingId]);
    const buildingName = b[0]?.building_name ?? '';
    const unit = s.truncateUnit ?? 1;
    const money = (v: number) => Math.floor(v / unit) * unit;
    const title = `${month.slice(0, 4)}년 ${Number(month.slice(4, 6))}월 관리비 명세서`;
    const due = dueDate(month, s.dueDay);
    const wb = new ExcelJS.Workbook();
    const used = new Set<string>();

    const summary = wb.addWorksheet('전체');
    const groupLabels = statements[0].groups.map((g: EngineGroupTotal) => g.label);
    summary.addRow([`${buildingName} ${title}`]).font = { bold: true, size: 14 };
    summary.addRow([]);
    const head = summary.addRow(['호실', '이름', ...groupLabels, '합계', '입금액', '남은 금액']);
    head.font = { bold: true };
    for (const st of statements) {
      summary.addRow([
        `${st.unitNumber}호`,
        st.unitName,
        ...st.groups.map((g: EngineGroupTotal) => money(g.amount)),
        money(st.total),
        st.paidAmount,
        Math.max(money(st.total) - st.paidAmount, 0),
      ]);
    }
    summary.columns.forEach((c, i) => (c.width = i < 2 ? 14 : 14));
    summary.eachRow((row, n) => {
      if (n > 3) row.eachCell((cell, col) => col > 2 && (cell.numFmt = '#,##0'));
    });

    for (const st of statements) {
      let name = `${st.unitNumber}호 ${st.unitName}`.replace(/[\\/?*[\]:]/g, ' ').trim().slice(0, 28) || `${st.unitNumber}`;
      for (let i = 2; used.has(name); i++) name = `${name.slice(0, 25)}_${i}`;
      used.add(name);
      const ws = wb.addWorksheet(name, { pageSetup: { paperSize: 9, orientation: 'portrait', fitToPage: true, fitToWidth: 1 } });
      ws.columns = [{ width: 16 }, { width: 26 }, { width: 18 }];
      ws.addRow([`${buildingName} ${title}`]).font = { bold: true, size: 15 };
      ws.addRow([`${st.unitNumber}호 ${st.unitName}`, `면적 ${st.area.toFixed(2)}㎡`]).font = { bold: true };
      ws.addRow([]);
      const h = ws.addRow(['구분', '항목', '금액(원)']);
      h.font = { bold: true };
      h.eachCell((c) => (c.fill = { type: 'pattern', pattern: 'solid', fgColor: { argb: 'FFEFF3FB' } }));
      // 줄은 원 단위(묶음 줄의 합 = 그 묶음 원 단위 합계), 소계·합계는 예전 그대로 끝자리 단위 아래를 버린 값
      const won = wonLines(st.lines as EngineLine[], st.groups as EngineGroupTotal[], st.plan?.roundingMode);
      for (const g of st.groups as EngineGroupTotal[]) {
        const lines = (st.lines as EngineLine[]).filter((l) => l.group === g.group && !l.hidden);
        lines.forEach((l, i) => ws.addRow([i === 0 ? g.label : '', l.label, won.get(l.code) ?? l.amount]));
        const sub = ws.addRow(['', `${g.label} 소계`, money(g.amount)]);
        sub.font = { bold: true };
      }
      const total = ws.addRow(['합계', '', money(st.total)]);
      total.font = { bold: true, size: 13 };
      ws.addRow([]);
      ws.addRow(['납부 기한', due]);
      if (s.payPlace) ws.addRow(['납부 장소', s.payPlace]);
      if (s.bankAccount) ws.addRow(['입금 계좌', s.bankAccount]);
      if ((s.lateFeeRate ?? 0) > 0) ws.addRow(['납기 후 금액', '', money(st.total * (1 + (s.lateFeeRate ?? 0)))]);
      if (s.notice) {
        ws.addRow([]);
        const r = ws.addRow([s.notice]);
        ws.mergeCells(`A${r.number}:C${r.number}`);
        r.getCell(1).alignment = { wrapText: true, vertical: 'top' };
        r.height = 60;
      }
      if (s.managerTitle) ws.addRow(['', '', s.managerTitle]).font = { bold: true };
      ws.eachRow((row) => row.getCell(3).numFmt !== undefined && typeof row.getCell(3).value === 'number' && (row.getCell(3).numFmt = '#,##0'));
    }
    const buffer = Buffer.from((await wb.xlsx.writeBuffer()) as ArrayBuffer);
    return { buffer };
  }
}

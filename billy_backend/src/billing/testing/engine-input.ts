import { EngineInput } from '../engine/types';
import { LegacyBill, LegacyCalcInput, LegacyRoom } from '../legacy-calc';
import { LegacyFeeAmounts } from '../presets';

/** 기존 데이터(rooms 행·bills)를 엔진 입력으로 — 호실 = 같은 호수의 첫 행(면적·기본료), 계량기 = bill 순서. */
export function toEngineInput(rooms: LegacyRoom[], bills: LegacyBill[], c: LegacyCalcInput, baseCost: Record<number, number> = {}): EngineInput {
  const unitIdByRoomNo = new Map<number, number>();
  const units: EngineInput['units'] = [];
  for (const r of rooms) {
    if (unitIdByRoomNo.has(r.roomNumber)) continue;
    unitIdByRoomNo.set(r.roomNumber, r.roomNumber);
    units.push({ unitId: r.roomNumber, unitNumber: r.roomNumber, name: `${r.roomNumber}`, area: r.roomSpace, baseCost: baseCost[r.roomNumber] ?? 0 });
  }
  const roomNoById = new Map(rooms.map((r) => [r.roomId, r.roomNumber]));
  const meters = bills
    .filter((b) => roomNoById.has(b.roomId))
    .map((b) => ({ unitId: roomNoById.get(b.roomId)!, electricity: b.electricityUsage, water: b.waterUsage }));
  return {
    units,
    meters,
    inputs: {
      E_COST: c.electricityTotalCost,
      E_USAGE: c.electricityTotalUsage,
      W_TOTAL: c.waterTotalCost,
      W_SUPPLY: c.waterSupplyCost,
      W_SEWER: c.waterSewerCost,
    },
  };
}

/** 운영 건물 1의 관리비 7항목 금액(building_fees)과 호실별 화재보험료(room_base_cost) — 2026-09. */
export const GOLDEN_FEES: LegacyFeeAmounts = {
  generalManagementFee: 1834920,
  publicInspectionFee: 1160817,
  fireManagementFee: 224000,
  elevatorMaintenanceFee: 220000,
  septicTankManagementFee: 236020,
  electricalManagementFee: 259720,
  parkingManagementFee: 382418,
};
export const GOLDEN_BASE_COST: Record<number, number> = { 101: 332850, 102: 237890, 103: 150000, 201: 105920, 301: 193800, 401: 9740, 501: 169090 };

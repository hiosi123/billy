import { IsInt, IsNumber, IsOptional, IsString } from 'class-validator';

/** 검침값 입력(InsertMeasure)용. 기존 Go 의 Usage 구조체와 동일 필드. */
export class UsageDto {
  @IsInt() BuildingId: number;
  @IsInt() FloorId: number;
  @IsInt() RoomId: number;
  /** 전기와 수도는 따로 들어온다 — 아직 없는 쪽은 빼고 보내면 저장된 값을 그대로 둔다. */
  @IsOptional() @IsNumber() WaterMeasure?: number;
  @IsOptional() @IsNumber() ElectricityMeasure?: number;
  @IsString() ChargeMonth: string; // YYYYMM

  /** 계량기 사진 S3 URL(선택). */
  @IsOptional() @IsString() WaterMeterPhoto?: string | null;
  @IsOptional() @IsString() ElectricityMeterPhoto?: string | null;
}

import {
  BadRequestException,
  Body,
  Controller,
  Delete,
  Get,
  Param,
  ParseIntPipe,
  Post,
  Put,
  Query,
  Res,
  UseGuards,
} from '@nestjs/common';
import { Response } from 'express';
import { BillsService } from './bills.service';
import { ExcelService } from './excel.service';
import { CreateBillDto } from './dto/create-bill.dto';
import { UsageDto } from './dto/usage.dto';
import { CalculateBillDto } from './dto/calculate-bill.dto';
import { ExcelBillDto } from './dto/excel-bill.dto';
import { JwtAuthGuard, ViewerAllowed } from '../auth/jwt-auth.guard';
import { AdminGuard } from '../access/admin.guard';
import { AccessService } from '../access/access.service';
import { PhotoUrlService } from '../upload/photo-url.service';
import { AuthUser, CurrentUser } from '../common/current-user.decorator';

@UseGuards(JwtAuthGuard)
@Controller('bills')
export class BillsController {
  constructor(
    private readonly billsService: BillsService,
    private readonly excelService: ExcelService,
    private readonly access: AccessService,
    private readonly photoUrls: PhotoUrlService,
  ) {}

  /** 계량기 사진 주소를 잠깐 열리는 보기 주소로 바꾼다. */
  private async withPhotos<T extends { waterMeterPhoto: string | null; electricityMeterPhoto: string | null }>(b: T): Promise<T> {
    const [waterMeterPhoto, electricityMeterPhoto] = await Promise.all([
      this.photoUrls.toView(b.waterMeterPhoto),
      this.photoUrls.toView(b.electricityMeterPhoto),
    ]);
    return { ...b, waterMeterPhoto, electricityMeterPhoto };
  }

  @UseGuards(AdminGuard)
  @Get()
  async findAll() {
    return Promise.all((await this.billsService.findAll()).map((b) => this.withPhotos(b)));
  }

  // ── 정적 경로 (:id 보다 먼저) ──────────────────────────────
  @Get('conditions')
  async getByCondition(
    @CurrentUser() user: AuthUser,
    @Query('month') month = '',
    @Query('RoomId') roomId = '0',
    @Query('FloorId') floorId = '0',
    @Query('BuildingId') buildingId = '0',
  ) {
    // 건물을 정하지 않은 조회(여러 건물에 걸침)는 관리자만
    const bid = parseInt(buildingId, 10) || 0;
    if (bid) await this.access.assertBuilding(user, bid);
    else if (!this.access.isAdmin(user)) throw new BadRequestException('건물을 지정해주세요');
    const rows = await this.billsService.getByCondition(
      month,
      parseInt(roomId, 10) || 0,
      parseInt(floorId, 10) || 0,
      parseInt(buildingId, 10) || 0,
    );
    return Promise.all(rows.map((b) => this.withPhotos(b)));
  }

  @Post('measurements')
  async insertMeasure(@Body() usage: UsageDto, @CurrentUser() user: AuthUser) {
    await this.access.assertBuilding(user, usage.BuildingId);
    await this.billsService.assertRoomInBuilding(usage.RoomId, usage.BuildingId);
    if (usage.WaterMeterPhoto) usage.WaterMeterPhoto = this.photoUrls.toStored(usage.WaterMeterPhoto);
    if (usage.ElectricityMeterPhoto) usage.ElectricityMeterPhoto = this.photoUrls.toStored(usage.ElectricityMeterPhoto);
    const bill = await this.billsService.insertMeasure(usage);
    return bill ? this.withPhotos(bill) : bill;
  }

  @Post('calculate')
  async calculate(@Body() req: CalculateBillDto, @CurrentUser() user: AuthUser) {
    await this.access.assertBuilding(user, req.BuildingId);
    return this.billsService.calculate(req);
  }

  @ViewerAllowed()
  @Post('excel')
  async makeExcel(@Body() bills: ExcelBillDto[], @Res() res: Response, @CurrentUser() user: AuthUser) {
    if (!Array.isArray(bills) || bills.length === 0) throw new BadRequestException('생성할 청구 데이터가 없습니다');
    const ids = new Set(bills.map((b) => Number(b?.BuildingId)));
    if (ids.size !== 1) throw new BadRequestException('한 건물의 명세서만 만들 수 있습니다');
    await this.access.assertBuilding(user, [...ids][0]);
    const { buffer, filename } = await this.excelService.makeBillExcel(bills);
    res.set({
      'Content-Type': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'Content-Disposition': `attachment; filename=${filename}`,
    });
    res.send(buffer);
  }

  // ── 동적 경로 ───────────────────────────────────────────
  @Get(':id')
  async findOne(@Param('id', ParseIntPipe) id: number, @CurrentUser() user: AuthUser) {
    await this.access.assertRow(user, 'bills', 'bill_id', id);
    return this.withPhotos(await this.billsService.findOne(id));
  }

  @Post()
  async create(@Body() dto: CreateBillDto, @CurrentUser() user: AuthUser) {
    await this.access.assertBuilding(user, dto.buildingId);
    return this.withPhotos(await this.billsService.create(dto));
  }

  @Put(':id')
  async update(@Param('id', ParseIntPipe) id: number, @Body() dto: CreateBillDto, @CurrentUser() user: AuthUser) {
    await this.access.assertRow(user, 'bills', 'bill_id', id);
    await this.access.assertBuilding(user, dto.buildingId);
    return this.withPhotos(await this.billsService.update(id, dto));
  }

  @Delete(':id')
  async remove(@Param('id', ParseIntPipe) id: number, @CurrentUser() user: AuthUser) {
    await this.access.assertRow(user, 'bills', 'bill_id', id);
    return this.billsService.remove(id);
  }
}

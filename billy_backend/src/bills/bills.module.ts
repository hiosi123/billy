import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { Bill } from './bill.entity';
import { BillsService } from './bills.service';
import { ExcelService } from './excel.service';
import { BillsController } from './bills.controller';
import { RoomsModule } from '../rooms/rooms.module';
import { BuildingFeesModule } from '../building-fees/building-fees.module';
import { UploadModule } from '../upload/upload.module';

@Module({
  imports: [TypeOrmModule.forFeature([Bill]), RoomsModule, BuildingFeesModule, UploadModule],
  providers: [BillsService, ExcelService],
  controllers: [BillsController],
  exports: [BillsService, ExcelService, TypeOrmModule],
})
export class BillsModule {}

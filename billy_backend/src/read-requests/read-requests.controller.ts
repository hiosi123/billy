import { Body, Controller, Delete, Get, HttpCode, Param, ParseIntPipe, Post, UseGuards } from '@nestjs/common';
import { BuildingAccessGuard } from '../access/building-access.guard';
import { JwtAuthGuard } from '../auth/jwt-auth.guard';
import { AuthUser, CurrentUser } from '../common/current-user.decorator';
import { CreateReadRequestDto, FailReadingDto, SubmitAnswerDto } from './dto/read-request.dto';
import { ReadRequestsService } from './read-requests.service';
import { RunnerTokenGuard } from './runner-token.guard';

/** 화면 — 사진 읽기를 부탁하고 답을 기다린다. */
@UseGuards(JwtAuthGuard, BuildingAccessGuard)
@Controller('buildings/:buildingId/months/:month/read-requests')
export class ReadRequestsController {
  constructor(private readonly service: ReadRequestsService) {}

  @Post()
  create(
    @Param('buildingId', ParseIntPipe) buildingId: number,
    @Param('month') month: string,
    @Body() dto: CreateReadRequestDto,
    @CurrentUser() user: AuthUser,
  ) {
    return this.service.create(buildingId, month, dto.photos, dto.hint, user.id);
  }

  @Get()
  list(@Param('buildingId', ParseIntPipe) buildingId: number, @Param('month') month: string) {
    return this.service.list(buildingId, month);
  }

  @Delete(':id')
  remove(@Param('buildingId', ParseIntPipe) buildingId: number, @Param('month') month: string, @Param('id', ParseIntPipe) id: number) {
    return this.service.remove(buildingId, month, id);
  }
}

/** 루틴 — 요청을 집어 읽고 답을 올린다. */
@UseGuards(RunnerTokenGuard)
@Controller('runner/read-requests')
export class RunnerReadRequestsController {
  constructor(private readonly service: ReadRequestsService) {}

  @Post('claim')
  @HttpCode(200)
  claim() {
    return this.service.claim();
  }

  @Post(':id/check')
  @HttpCode(200)
  check(@Param('id', ParseIntPipe) id: number, @Body() dto: SubmitAnswerDto) {
    return this.service.check(id, dto.leaseToken, dto.answer);
  }

  @Post(':id/result')
  @HttpCode(200)
  result(@Param('id', ParseIntPipe) id: number, @Body() dto: SubmitAnswerDto) {
    return this.service.submit(id, dto.leaseToken, dto.answer);
  }

  @Post(':id/fail')
  @HttpCode(200)
  fail(@Param('id', ParseIntPipe) id: number, @Body() dto: FailReadingDto) {
    return this.service.fail(id, dto.leaseToken, dto.reason);
  }
}

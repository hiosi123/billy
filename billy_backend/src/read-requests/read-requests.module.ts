import { Module } from '@nestjs/common';
import { UploadModule } from '../upload/upload.module';
import { ReadRequestsController, RunnerReadRequestsController } from './read-requests.controller';
import { ReadRequestsService } from './read-requests.service';
import { RunnerTokenGuard } from './runner-token.guard';

@Module({
  imports: [UploadModule],
  controllers: [ReadRequestsController, RunnerReadRequestsController],
  providers: [ReadRequestsService, RunnerTokenGuard],
})
export class ReadRequestsModule {}

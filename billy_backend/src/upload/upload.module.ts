import { Module } from '@nestjs/common';
import { UploadService } from './upload.service';
import { UploadController } from './upload.controller';
import { PhotoUrlService } from './photo-url.service';

@Module({ controllers: [UploadController], providers: [UploadService, PhotoUrlService], exports: [UploadService, PhotoUrlService] })
export class UploadModule {}

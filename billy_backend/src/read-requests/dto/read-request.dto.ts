import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsIn, IsInt, IsObject, IsOptional, IsString, MaxLength, ValidateNested } from 'class-validator';
import { UTILITIES, Utility } from '../read-fields';

/** 계량기 칸에서 찍었으면 어느 계량기인지 화면이 안다. */
export class ReadHintDto {
  @IsInt() meterId: number;
  @IsIn(UTILITIES) type: Utility;
}

export class CreateReadRequestDto {
  /** 먼저 올려 둔 사진 주소(/upload/presigned-url 의 imageUrl). 고지서·검침표·계량기가 섞여 있어도 된다. */
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(20)
  @IsString({ each: true })
  photos: string[];

  @IsOptional()
  @ValidateNested()
  @Type(() => ReadHintDto)
  hint?: ReadHintDto;
}

export class SubmitAnswerDto {
  @IsString() leaseToken: string;
  /** 모양은 read-answer.ts 의 ReadAnswer. */
  @IsObject() answer: Record<string, unknown>;
}

export class FailReadingDto {
  @IsString() leaseToken: string;
  @IsString() @MaxLength(500) reason: string;
}

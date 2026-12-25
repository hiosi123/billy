import { ArrayMaxSize, ArrayMinSize, IsArray, IsIn, IsObject, IsOptional, IsString, MaxLength } from 'class-validator';
import { READ_KINDS, ReadKind } from '../read-fields';

export class CreateReadRequestDto {
  @IsIn(READ_KINDS) kind: ReadKind;

  /** 먼저 올려 둔 사진 주소(/upload/presigned-url 의 imageUrl). */
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(6)
  @IsString({ each: true })
  photos: string[];
}

export class SubmitReadingDto {
  @IsString() leaseToken: string;
  @IsObject() values: Record<string, unknown>;
  @IsOptional() @IsObject() evidence?: Record<string, unknown>;
}

export class FailReadingDto {
  @IsString() leaseToken: string;
  @IsString() @MaxLength(500) reason: string;
}

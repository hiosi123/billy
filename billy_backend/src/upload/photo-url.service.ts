import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { DeleteObjectCommand, GetObjectCommand, S3Client } from '@aws-sdk/client-s3';
import { getSignedUrl } from '@aws-sdk/s3-request-presigner';

/** 사진 보기 주소가 살아 있는 시간. 정산 화면을 오래 열어 두고 저장하는 경우를 넉넉히 본다. */
const VIEW_SECONDS = 6 * 60 * 60;

/**
 * 고지서·계량기 사진 주소.
 * DB 에는 늘 서명 없는 원래 주소만 두고, 권한을 확인한 응답으로 나갈 때만 잠깐 열리는 서명 주소로 바꾼다.
 * 그래서 버킷을 비공개로 돌려도 화면은 그대로 보인다. 화면이 서명 주소를 되돌려 보내면 저장 전에 서명을 뗀다.
 */
@Injectable()
export class PhotoUrlService {
  private readonly logger = new Logger(PhotoUrlService.name);
  private readonly s3: S3Client | null;
  private readonly bucket: string;
  private readonly host: string;

  constructor(config: ConfigService) {
    const region = config.get<string>('AWS_S3_REGION') || 'ap-northeast-2';
    const accessKeyId = config.get<string>('AWS_ACCESS_KEY') || '';
    const secretAccessKey = config.get<string>('AWS_SECRET_KEY') || '';
    this.bucket = config.get<string>('AWS_S3_BUCKET') || '';
    this.host = `${this.bucket}.s3.${region}.amazonaws.com`;
    this.s3 = this.bucket && accessKeyId && secretAccessKey ? new S3Client({ region, credentials: { accessKeyId, secretAccessKey } }) : null;
  }

  /** 우리 버킷 주소면 객체 키, 아니면 null(예전에 저장된 base64·다른 주소). */
  keyOf(value: string | null | undefined): string | null {
    if (!this.bucket || !value?.startsWith('https://')) return null;
    try {
      const u = new URL(value);
      return u.host === this.host && u.pathname.length > 1 ? decodeURIComponent(u.pathname.slice(1)) : null;
    } catch {
      return null;
    }
  }

  /** 저장용 — 우리 버킷 주소에서 서명을 뗀다. 나머지는 그대로. */
  toStored<T extends string | null | undefined>(value: T): T {
    return this.keyOf(value) === null ? value : (value!.split(/[?#]/)[0] as T);
  }

  /** 보기용 — 우리 버킷 주소를 잠깐 열리는 서명 주소로. 나머지는 그대로. */
  async toView<T extends string | null | undefined>(value: T): Promise<T> {
    const key = this.keyOf(value);
    if (key === null || !this.s3) return value;
    try {
      return (await getSignedUrl(this.s3, new GetObjectCommand({ Bucket: this.bucket, Key: key }), { expiresIn: VIEW_SECONDS })) as T;
    } catch (e) {
      this.logger.error(`사진 주소 서명 실패: ${(e as Error).message}`);
      return value;
    }
  }

  /** 우리 버킷의 사진을 지운다. 지운 장수를 돌려준다(권한이 없거나 실패하면 남기고 기록만). */
  async removeAll(values: string[]): Promise<number> {
    let n = 0;
    for (const value of values) {
      const key = this.keyOf(value);
      if (key === null || !this.s3) continue;
      try {
        await this.s3.send(new DeleteObjectCommand({ Bucket: this.bucket, Key: key }));
        n++;
      } catch (e) {
        this.logger.warn(`사진을 지우지 못했습니다(${key}): ${(e as Error).message}`);
      }
    }
    return n;
  }

  toViewAll(values: string[]): Promise<string[]> {
    return Promise.all(values.map((v) => this.toView(v)));
  }
}

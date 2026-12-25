import { Injectable, Logger } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';

const TIMEOUT_MS = 10_000;

/**
 * 읽기 클라우드 작업을 깨운다. AI API 가 아니라 구독으로 도는 예약 작업의 실행 주소다.
 * https://platform.claude.com/docs/en/api/claude-code/routines-fire
 */
@Injectable()
export class RoutineTriggerService {
  private readonly logger = new Logger(RoutineTriggerService.name);

  constructor(private readonly config: ConfigService) {}

  get enabled(): boolean {
    return !!this.url && !!this.token;
  }

  private get url() {
    return this.config.get<string>('READ_ROUTINE_FIRE_URL')?.trim();
  }

  private get token() {
    return this.config.get<string>('READ_ROUTINE_FIRE_TOKEN')?.trim();
  }

  /** 깨웠으면 true. 실패해도 요청은 줄에 남아 있어 다음에 다시 깨운다. */
  async fire(): Promise<boolean> {
    if (!this.enabled) return false;
    try {
      const res = await fetch(this.url!, {
        method: 'POST',
        headers: { authorization: `Bearer ${this.token}`, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
        body: '{}',
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      if (res.ok) return true;
      this.logger.warn(`읽기 작업을 깨우지 못했습니다: ${res.status} ${(await res.text()).slice(0, 300)}`);
    } catch (e) {
      this.logger.warn(`읽기 작업을 깨우지 못했습니다: ${(e as Error).message}`);
    }
    return false;
  }
}

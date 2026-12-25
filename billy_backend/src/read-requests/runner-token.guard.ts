import { CanActivate, ExecutionContext, Injectable, ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createHash, timingSafeEqual } from 'crypto';

const digest = (s: string) => createHash('sha256').update(s).digest();

/** 읽기 루틴 전용 길 — 사람 로그인(JWT) 대신 READ_RUNNER_TOKEN 을 확인한다. 키가 없으면 닫혀 있다. */
@Injectable()
export class RunnerTokenGuard implements CanActivate {
  constructor(private readonly config: ConfigService) {}

  canActivate(ctx: ExecutionContext): boolean {
    const expected = this.config.get<string>('READ_RUNNER_TOKEN')?.trim();
    if (!expected) throw new ServiceUnavailableException('READ_RUNNER_TOKEN 이 설정되지 않았습니다');
    const header: string = ctx.switchToHttp().getRequest().headers?.authorization ?? '';
    const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
    if (!timingSafeEqual(digest(token), digest(expected))) throw new UnauthorizedException('루틴 키가 올바르지 않습니다');
    return true;
  }
}

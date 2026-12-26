import { ExecutionContext, ForbiddenException, Injectable, SetMetadata } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { AuthGuard } from '@nestjs/passport';

const VIEWER_ALLOWED = 'viewerAllowed';

/** 조회(GET)가 아니어도 뷰어가 쓸 수 있는 길 — 건물 자료를 바꾸지 않는 계산·내려받기와 내 계정에만 붙인다. */
export const ViewerAllowed = () => SetMetadata(VIEWER_ALLOWED, true);

/** 로그인 확인 + 뷰어는 보기만. 새로 만드는 쓰기 길도 표시하지 않으면 뷰어에게 막힌다. */
@Injectable()
export class JwtAuthGuard extends AuthGuard('jwt') {
  constructor(private readonly reflector: Reflector) {
    super();
  }

  async canActivate(ctx: ExecutionContext): Promise<boolean> {
    await super.canActivate(ctx);
    const req = ctx.switchToHttp().getRequest();
    if (req.user?.role !== 'viewer' || req.method === 'GET' || req.method === 'HEAD') return true;
    if (this.reflector.getAllAndOverride<boolean>(VIEWER_ALLOWED, [ctx.getHandler(), ctx.getClass()])) return true;
    throw new ForbiddenException('보기만 할 수 있는 계정입니다');
  }
}

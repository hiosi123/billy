import { Body, Controller, Get, Post, Req, UseGuards } from '@nestjs/common';
import { Request } from 'express';
import { AuthService } from './auth.service';
import { LoginLimiter } from './login-limiter';
import { LoginDto } from './dto/login.dto';
import { JwtAuthGuard } from './jwt-auth.guard';
import { CurrentUser, AuthUser } from '../common/current-user.decorator';

@Controller('auth')
export class AuthController {
  constructor(
    private authService: AuthService,
    private limiter: LoginLimiter,
  ) {}

  @Post('login')
  async login(@Body() dto: LoginDto, @Req() req: Request) {
    // Railway 프록시가 접속한 곳의 IP 를 X-Real-IP 로 알려 준다. 없으면(로컬) 연결된 주소.
    const ip = req.get('x-real-ip') ?? req.ip ?? '';
    const succeeded = this.limiter.attempt(dto.username, ip);
    const res = await this.authService.login(dto.username, dto.password);
    succeeded();
    return res;
  }

  /** 클라이언트가 토큰을 지우면 로그아웃. 서버는 상태 비저장이라 200만 반환. */
  @Post('logout')
  logout() {
    return { message: '로그아웃되었습니다' };
  }

  @UseGuards(JwtAuthGuard)
  @Get('me')
  me(@CurrentUser() user: AuthUser) {
    return { user: { ...user, isAdmin: user.role === 'admin' } };
  }
}

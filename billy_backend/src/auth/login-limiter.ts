import { HttpException, HttpStatus, Injectable } from '@nestjs/common';

const WINDOW_MS = 15 * 60_000;
/** 한 곳(IP)에서 한 아이디로 틀릴 수 있는 횟수. */
const PER_SOURCE = 10;
/** 여러 곳에서 나눠 시도해도 한 아이디에 허용하는 횟수 — 남이 아이디만 알고 주인을 쉽게 못 잠그게 넉넉히 둔다. */
const PER_USERNAME = 100;
const MAX_KEYS = 10_000;

/**
 * 비밀번호 대입 막기. 확인하기 전에 먼저 세어, 한꺼번에 보내도 한도를 넘지 못한다. 맞으면 센 것을 되돌린다.
 * 서버 메모리에 두므로 다시 켜면 지워지고, 서버를 여러 대로 늘리면 대마다 따로 센다.
 */
@Injectable()
export class LoginLimiter {
  private readonly hits = new Map<string, { count: number; until: number }>();

  /** 시도 하나를 센다. 한도를 넘었으면 429. 돌려준 함수는 로그인에 성공했을 때 부른다. */
  attempt(username: string, ip: string, now = Date.now()): () => void {
    const user = `u:${username}`;
    const source = `s:${ip}|${username}`;
    const wait = Math.max(this.blockedFor(source, PER_SOURCE, now), this.blockedFor(user, PER_USERNAME, now));
    if (wait > 0) {
      throw new HttpException(`로그인을 너무 많이 시도했습니다. ${Math.ceil(wait / 60_000)}분 뒤에 다시 해 주세요`, HttpStatus.TOO_MANY_REQUESTS);
    }
    this.add(source, now);
    this.add(user, now);
    return () => {
      this.hits.delete(source);
      const u = this.hits.get(user);
      if (u) u.count--;
    };
  }

  private blockedFor(key: string, limit: number, now: number): number {
    const h = this.hits.get(key);
    return h && h.until > now && h.count >= limit ? h.until - now : 0;
  }

  private add(key: string, now: number) {
    const h = this.hits.get(key);
    if (h && h.until > now) {
      h.count++;
      return;
    }
    if (this.hits.size >= MAX_KEYS) this.makeRoom(now);
    this.hits.set(key, { count: 1, until: now + WINDOW_MS });
  }

  /** 끝난 것부터 지우고, 그래도 가득하면 가장 오래된 것을 지운다 — 아무 아이디나 보내 메모리를 채우지 못하게. */
  private makeRoom(now: number) {
    for (const [k, h] of this.hits) if (h.until <= now) this.hits.delete(k);
    for (const k of this.hits.keys()) {
      if (this.hits.size < MAX_KEYS) break;
      this.hits.delete(k);
    }
  }
}

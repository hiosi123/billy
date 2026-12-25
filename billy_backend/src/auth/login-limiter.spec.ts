import { LoginLimiter } from './login-limiter';

const fail = (l: LoginLimiter, n: number, ip = '1.1.1.1', now = 0) => {
  for (let i = 0; i < n; i++) l.attempt('admin', ip, now);
};

describe('LoginLimiter', () => {
  it('한 곳에서 10번 틀리면 막고, 15분 뒤 풀린다', () => {
    const l = new LoginLimiter();
    fail(l, 10);
    expect(() => l.attempt('admin', '1.1.1.1', 1000)).toThrow('15분 뒤');
    expect(() => l.attempt('admin', '1.1.1.1', 15 * 60_000 + 1)).not.toThrow();
  });
  it('다른 곳의 주인과 다른 아이디는 막지 않는다', () => {
    const l = new LoginLimiter();
    fail(l, 10);
    expect(() => l.attempt('admin', '2.2.2.2', 0)).not.toThrow();
    expect(() => l.attempt('other', '1.1.1.1', 0)).not.toThrow();
  });
  it('곳을 바꿔 가며 시도해도 아이디마다 100번까지다', () => {
    const l = new LoginLimiter();
    for (let i = 0; i < 100; i++) fail(l, 1, `10.0.0.${i}`);
    expect(() => l.attempt('admin', '9.9.9.9', 0)).toThrow();
  });
  it('성공하면 센 것을 되돌린다', () => {
    const l = new LoginLimiter();
    for (let i = 0; i < 300; i++) l.attempt('admin', '1.1.1.1', 0)();
    expect(() => l.attempt('admin', '1.1.1.1', 0)).not.toThrow();
  });
});

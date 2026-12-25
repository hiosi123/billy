import { ConfigService } from '@nestjs/config';
import { PhotoUrlService } from './photo-url.service';

const env = { AWS_S3_BUCKET: 'billy-test', AWS_S3_REGION: 'ap-northeast-2', AWS_ACCESS_KEY: 'test-key', AWS_SECRET_KEY: 'test-secret' };
const make = (e: Record<string, string>) => new PhotoUrlService(new ConfigService(e));
const url = 'https://billy-test.s3.ap-northeast-2.amazonaws.com/bill/a.jpg';

describe('사진 주소', () => {
  it('볼 때는 서명을 붙이고, 저장할 때는 떼어 원래 주소로 돌린다', async () => {
    const s = make(env);
    const view = await s.toView(url);
    expect(view.startsWith(`${url}?`)).toBe(true);
    expect(view).toContain('X-Amz-Signature=');
    expect(s.toStored(view)).toBe(url);
    expect(s.toStored(url)).toBe(url);
  });

  it('우리 버킷이 아닌 주소·예전 base64·빈 값은 건드리지 않는다', async () => {
    const s = make(env);
    for (const v of ['https://evil.example.com/bill/a.jpg?x=1', `https://billy-test.s3.ap-northeast-2.amazonaws.com.evil.com/a?x=1`, '/9j/4AAQ', '', null, undefined]) {
      expect(await s.toView(v)).toBe(v);
      expect(s.toStored(v)).toBe(v);
      expect(s.keyOf(v)).toBeNull();
    }
  });

  it('S3 키가 없으면(로컬) 원래 주소를 그대로 준다', async () => {
    expect(await make({ AWS_S3_BUCKET: 'billy-test' }).toView(url)).toBe(url);
  });
});

describe('사진 지우기', () => {
  it('우리 버킷 사진만 지우고, 실패한 것은 세지 않는다', async () => {
    const sent: string[] = [];
    const s = make(env);
    (s as any).s3 = {
      send: async (cmd: { input: { Key: string } }) => {
        if (cmd.input.Key === 'bill/no.jpg') throw new Error('AccessDenied');
        sent.push(cmd.input.Key);
      },
    };
    const host = `https://${(s as any).host}`;
    expect(await s.removeAll([`${host}/bill/a.jpg`, `${host}/bill/no.jpg`, 'https://evil.com/bill/b.jpg'])).toBe(1);
    expect(sent).toEqual(['bill/a.jpg']);
  });
});

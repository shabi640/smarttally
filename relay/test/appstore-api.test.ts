// 第 2 层的后半（RULINGS F8-46）：服务器自己去问苹果。这里只测那个小客户端本身：
// 问的是哪个地址、带的令牌对不对、苹果的各种回答怎么归类。苹果是进程里的假函数，不连外网；私钥是测试里现造的。
import { generateKeyPairSync } from 'node:crypto';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { API_JWT_TTL_SECONDS, APPSTORE_API_HOSTS, AppStoreApiError, AppStoreServerApi, loadApiPrivateKey, type FetchLike } from '../src/appstore/serverApi.js';
import { FakeAppStore, makeStoreKitPki } from './helpers/appstore.js';
import { TEST_BUNDLE_ID, TEST_OTID } from './helpers/harness.js';

const NOW = 1_800_000_000_000;
const fake = () => new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => NOW);
const kindOf = async (p: Promise<unknown>) => {
  try {
    await p;
  } catch (e) {
    if (e instanceof AppStoreApiError) return e.kind;
    throw e;
  }
  return 'ok';
};

describe('App Store Server API 客户端', () => {
  it('地址写死是苹果的两个主机（2026-05-05 起推荐的那一对）；生产与沙盒各问各的', async () => {
    expect(APPSTORE_API_HOSTS).toEqual({ Production: 'https://api.storekit.apple.com', Sandbox: 'https://api.storekit-sandbox.apple.com' });
    const apple = fake();
    apple.active(TEST_OTID);
    const res = await apple.api().subscriptionStatuses('Production', TEST_OTID);
    expect(res.bundleId).toBe(TEST_BUNDLE_ID);
    await apple.api().subscriptionStatuses('Sandbox', TEST_OTID);
    expect(apple.calls.map((c) => c.url)).toEqual([
      `https://api.storekit.apple.com/inApps/v1/subscriptions/${TEST_OTID}`,
      `https://api.storekit-sandbox.apple.com/inApps/v1/subscriptions/${TEST_OTID}`,
    ]);
  });

  it('给苹果的令牌：ES256，kid / iss / aud / bid 齐，有效 300 秒，签名对得上配置的那把私钥', async () => {
    const apple = fake();
    apple.active(TEST_OTID);
    await apple.api().subscriptionStatuses('Production', TEST_OTID);
    const { header, claims, signatureOk } = apple.checkBearer(apple.calls[0]!.authorization);
    expect(signatureOk).toBe(true);
    expect(header).toEqual({ alg: 'ES256', kid: apple.keyId, typ: 'JWT' });
    expect(claims).toEqual({ iss: apple.issuerId, iat: NOW / 1000, exp: NOW / 1000 + 300, aud: 'appstoreconnect-v1', bid: TEST_BUNDLE_ID });
    expect(API_JWT_TTL_SECONDS).toBe(300);
  });

  it('苹果的回答怎么归类：404 / 400 查不到，401 / 403 凭据不对，429 限流，5xx 出错，别的状态码与坏 JSON 算回包不对', async () => {
    const apple = fake();
    const ask = (status: number, body?: string) => {
      apple.set(TEST_OTID, { kind: 'http', status, ...(body !== undefined ? { body } : {}) });
      return kindOf(apple.api().subscriptionStatuses('Production', TEST_OTID));
    };
    expect(await ask(404)).toBe('not_found');
    expect(await ask(400)).toBe('not_found');
    expect(await ask(401)).toBe('unauthorized');
    expect(await ask(403)).toBe('unauthorized');
    expect(await ask(429)).toBe('rate_limited');
    expect(await ask(500)).toBe('server');
    expect(await ask(503)).toBe('server');
    expect(await ask(302)).toBe('malformed');
    expect(await ask(200, 'not json')).toBe('malformed');
    expect(await ask(200, '[1,2]')).toBe('malformed');
    expect(await ask(200, '{"data":[]}')).toBe('ok');
  });

  it('连不上 / 超时 → unreachable（超时到点就掐断，不一直等）', async () => {
    const apple = fake();
    apple.set(TEST_OTID, { kind: 'throw' });
    expect(await kindOf(apple.api().subscriptionStatuses('Production', TEST_OTID))).toBe('unreachable');
    apple.set(TEST_OTID, { kind: 'hang' });
    const started = Date.now();
    expect(await kindOf(apple.api(1_000).subscriptionStatuses('Production', TEST_OTID))).toBe('unreachable');
    expect(Date.now() - started).toBeLessThan(5_000);
  });

  it('交易号不是数字串：根本不发请求', async () => {
    const calls: string[] = [];
    const spy: FetchLike = async (url) => {
      calls.push(url);
      return { status: 200, text: async () => '{}' };
    };
    const apple = fake();
    const api = new AppStoreServerApi({ issuerId: 'i', keyId: 'k', privateKey: apple.apiKey.privateKey, bundleId: 'b' }, spy, 1_000);
    for (const id of ['', 'abc', '12/../34', '1?x=1', ' 12', '1'.repeat(41)]) {
      expect(await kindOf(api.subscriptionStatuses('Production', id))).toBe('not_found');
    }
    expect(calls).toEqual([]);
  });

  it('私钥文件：只收 P-256 的 PKCS#8（.p8）；别的曲线、RSA、乱写的文件都不收', () => {
    const dir = mkdtempSync(join(tmpdir(), 'relay-test-only-key-'));
    const write = (name: string, pem: string | Buffer) => {
      const path = join(dir, name);
      writeFileSync(path, pem);
      return path;
    };
    // 下面三把都是测试里现造的假私钥，只存在于这个临时目录。
    const p256 = generateKeyPairSync('ec', { namedCurve: 'prime256v1' }).privateKey.export({ type: 'pkcs8', format: 'pem' });
    const p384 = generateKeyPairSync('ec', { namedCurve: 'secp384r1' }).privateKey.export({ type: 'pkcs8', format: 'pem' });
    const rsa = generateKeyPairSync('rsa', { modulusLength: 2048 }).privateKey.export({ type: 'pkcs8', format: 'pem' });
    expect(loadApiPrivateKey(write('TEST-ONLY-fake-AuthKey.p8', p256)).asymmetricKeyType).toBe('ec');
    expect(() => loadApiPrivateKey(write('TEST-ONLY-p384.p8', p384))).toThrow('P-256');
    expect(() => loadApiPrivateKey(write('TEST-ONLY-rsa.p8', rsa))).toThrow('P-256');
    expect(() => loadApiPrivateKey(write('TEST-ONLY-garbage.p8', 'not a key'))).toThrow();
    expect(() => loadApiPrivateKey(join(dir, 'missing.p8'))).toThrow();
  });
});

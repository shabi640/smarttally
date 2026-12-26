// 第三轮 RS3 追加（总控定的；都不看 IP）：换票（POST /v1/session）两道限速，堵「无限次换票 → 无限次问苹果」；登记 / 换票的请求体收到 256 KiB。
//  · 每把钥匙每分钟（SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE，默认 6）：设备签名验过之后才数，在验订阅凭据、问苹果之前拦；
//  · 每笔订阅每分钟（SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION，默认 12，几把钥匙合计）：手机带来的凭据本机验过之后才数（键是原始交易号），问苹果之前拦；
//  · 两道都回现成的 429 rate_limited + Retry-After（App 落「现在连不上」）；错误的 message 分得出是哪一道（只给人看，App 不读）；
//  · 请求体：登记 / 换票 256 KiB（HANDSHAKE_MAX_BODY_BYTES），掌柜端点仍是 MAX_BODY_BYTES（默认 4 MiB）。
// 苹果、上游都是测试里现造的假货（helpers/），不连外网。测试台的钟不自己走：同一条测试里的请求都在「同一分钟」里，除非拨钟。

import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { HANDSHAKE_MAX_BODY_BYTES } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { makeStoreKitPki, signJws, txPayload } from './helpers/appstore.js';
import { FakeDevice, makePki, sessionClientData, type TestPki } from './helpers/device.js';
import { FAKE_API_KEY } from './helpers/fakeUpstream.js';
import { BYPASS, makeHarness, simpleBody, TEST_APP_ID, TEST_BUNDLE_ID, TEST_OTID, TEST_SECRET, type Harness } from './helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h?.close();
  h = undefined as unknown as Harness; // 有的测试不搭台子
});
const start = async (env: Record<string, string> = {}) => {
  h = await makeHarness(env, { pki });
};
const json = async (r: Response) => (await r.json()) as any;
/** 一次请求的结果：成功 = 状态码；被拒 = 状态码 + 错误码 + message（message 分得出是哪一道）。 */
const outcome = async (r: Response): Promise<string> => {
  const j = await json(r);
  return j.error ? `${r.status} ${j.error.code} ${j.error.message}` : String(r.status);
};
const BY_DEVICE = '429 rate_limited 这台设备换票太频繁';
const BY_SUBSCRIPTION = '429 rate_limited 这笔订阅换票太频繁';
const OTHER_OTID = '2000000000007007';
const appleCalls = () => h.appStore.calls.length;
const newDevice = async () => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  return dev;
};
/** 苹果那边说这笔订阅订着，dev 拿它的凭据换一次票。 */
const exchange = (dev: FakeDevice, otid = TEST_OTID) => {
  h.appStore.active(otid);
  return h.openSession(dev, h.txJws(otid));
};

describe('换票 · 每把钥匙每分钟（默认 6）', () => {
  it('第 7 次 429 rate_limited、没有问苹果；Retry-After 60：59.999 秒时还拒、满 60 秒放行；换一把钥匙不受影响', async () => {
    await start();
    const a = await newDevice();
    for (let i = 0; i < 6; i++) expect(await outcome(await exchange(a))).toBe('200');
    expect(appleCalls()).toBe(6);
    const r = await exchange(a);
    expect(r.status).toBe(429);
    expect(r.headers.get('retry-after')).toBe('60');
    expect((await json(r)).error).toMatchObject({ code: 'rate_limited', message: '这台设备换票太频繁', retry_after: 60 });
    expect(appleCalls()).toBe(6); // 被拦下的这一次没去问苹果
    // 换一把钥匙（同一笔订阅）：不受影响
    const b = await newDevice();
    expect(await outcome(await exchange(b))).toBe('200');
    expect(appleCalls()).toBe(7);
    h.clock.now += 59_999;
    expect(await outcome(await exchange(a))).toBe(BY_DEVICE);
    h.clock.now += 1;
    expect(await outcome(await exchange(a))).toBe('200');
    expect(appleCalls()).toBe(8);
  });

  it('设备签名没过的不数：先来 10 次签名不对 / 没盖住带来的凭据的（403 assertion_invalid），之后照样换得了 6 次', async () => {
    await start();
    const a = await newDevice();
    const imposter = new FakeDevice(pki, TEST_APP_ID); // 另一把私钥：它签的验不过 a 登记的公钥
    h.appStore.active(TEST_OTID);
    for (let i = 0; i < 5; i++) {
      const tx = h.txJws();
      const cd = sessionClientData(await h.challenge(), tx);
      const r = await h.postJson('/v1/session', {
        key_id: a.keyIdB64,
        assertion: a.assert(cd, { signWith: imposter.keyPair.privateKey }).toString('base64'),
        client_data: cd.toString('base64'),
        subscription: { transaction: tx },
      });
      expect(await outcome(r)).toBe('403 assertion_invalid 设备签名没有通过');
    }
    for (let i = 0; i < 5; i++) {
      // 是 a 自己签的，但签进去的是另一份凭据的摘要：没盖住带来的这一份
      const r = await h.openSession(a, h.txJws(), { signedTransactionJws: h.txJws(OTHER_OTID) });
      expect(await outcome(r)).toBe('403 assertion_invalid 设备签名没有通过');
    }
    expect(appleCalls()).toBe(0);
    for (let i = 0; i < 6; i++) expect(await outcome(await exchange(a))).toBe('200');
    expect(await outcome(await exchange(a))).toBe(BY_DEVICE);
  });
});

describe('换票 · 每笔订阅每分钟（默认 12，几把钥匙合计）', () => {
  it('两把钥匙拿同一份凭据轮着换：第 13 次 429 rate_limited（第三把钥匙自己才第 1 次）、没有问苹果；另一笔订阅不受影响', async () => {
    await start();
    const [a, b, c] = [await newDevice(), await newDevice(), await newDevice()];
    for (let i = 0; i < 6; i++) {
      expect(await outcome(await exchange(a))).toBe('200');
      expect(await outcome(await exchange(b))).toBe('200');
    }
    expect(appleCalls()).toBe(12);
    const r = await exchange(c);
    expect(r.status).toBe(429);
    expect(r.headers.get('retry-after')).toBe('60');
    expect(await outcome(r)).toBe(BY_SUBSCRIPTION);
    expect(appleCalls()).toBe(12);
    // 另一笔订阅：照常（c 这一分钟才过了 1 次设备签名，钥匙那一道也没到顶）
    expect(await outcome(await exchange(c, OTHER_OTID))).toBe('200');
    expect(appleCalls()).toBe(13);
  });

  it('手机带来的凭据本机验不过的不数：先来 20 次伪造的（403 subscription_invalid），这笔订阅照样换得了 12 次', async () => {
    await start({ SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE: '600' }); // 这条只看订阅那一道：钥匙那一道放宽
    const a = await newDevice();
    const forged = signJws(makeStoreKitPki(), txPayload(TEST_BUNDLE_ID, TEST_OTID, h.clock.now)); // 另一个根签的、同一个原始交易号
    for (let i = 0; i < 20; i++) expect(await outcome(await h.openSession(a, forged))).toBe('403 subscription_invalid 订阅凭据没有通过');
    expect(appleCalls()).toBe(0);
    for (let i = 0; i < 12; i++) expect(await outcome(await exchange(a))).toBe('200');
    expect(await outcome(await exchange(a))).toBe(BY_SUBSCRIPTION);
    expect(appleCalls()).toBe(12);
  });
});

describe('两道的先后：先钥匙、后订阅', () => {
  it('被钥匙那一道拦下的不算进订阅；过了设备签名就算这把钥匙的一次，哪怕后面被订阅那一道拦下', async () => {
    await start();
    const [a, b, c] = [await newDevice(), await newDevice(), await newDevice()];
    for (let i = 0; i < 6; i++) expect(await outcome(await exchange(a))).toBe('200');
    for (let i = 0; i < 10; i++) expect(await outcome(await exchange(a))).toBe(BY_DEVICE);
    // 订阅那边只记了 a 过的那 6 次：b 再换 6 次全过（要是被拦下的 10 次也算进去，b 第 1 次就会被拦）
    for (let i = 0; i < 6; i++) expect(await outcome(await exchange(b))).toBe('200');
    // 订阅到顶：c 自己才第 1 次也被订阅那一道拦，连拦 6 次
    for (let i = 0; i < 6; i++) expect(await outcome(await exchange(c))).toBe(BY_SUBSCRIPTION);
    // 那 6 次都过了 c 的设备签名、都算 c 的：c 换一笔新的订阅，被钥匙那一道拦
    expect(await outcome(await exchange(c, OTHER_OTID))).toBe(BY_DEVICE);
    expect(appleCalls()).toBe(12);
  });
});

describe('配置', () => {
  const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };
  it('默认每把钥匙 6、每笔订阅 12；范围 1–600，越界或不是整数就拒绝启动', () => {
    const c = loadConfig(base);
    expect(c.sessionExchangesPerMinutePerDevice).toBe(6);
    expect(c.sessionExchangesPerMinutePerSubscription).toBe(12);
    for (const k of ['SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE', 'SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION']) {
      for (const bad of ['0', '601', 'many']) expect(() => loadConfig({ ...base, [k]: bad })).toThrow(k);
      for (const ok of ['1', '600']) expect(() => loadConfig({ ...base, [k]: ok })).not.toThrow();
    }
  });
});

describe('请求体：登记 / 换票 256 KiB，掌柜端点不变', () => {
  const LIMIT = 256 * 1024;
  /** 合格的请求体后面补空格（JSON 允许），补到正好 size 个字节。 */
  const padTo = (body: unknown, size: number) => {
    const s = JSON.stringify(body);
    return s + ' '.repeat(size - Buffer.byteLength(s, 'utf8'));
  };

  it('登记：补到正好 256 KiB 的合格请求照过（201）；多 1 个字节 413 payload_too_large、limit_bytes = 262144，挑战没被用掉', async () => {
    await start();
    expect(HANDSHAKE_MAX_BODY_BYTES).toBe(LIMIT);
    const dev = new FakeDevice(pki, TEST_APP_ID);
    const ch = await h.challenge();
    const body = { key_id: dev.keyIdB64, attestation: dev.attest(ch).toString('base64'), challenge: ch };
    const over = await h.postJson('/v1/attest/register', padTo(body, LIMIT + 1));
    expect(over.status).toBe(413);
    expect((await json(over)).error).toMatchObject({ code: 'payload_too_large', limit_bytes: LIMIT });
    expect(await outcome(await h.postJson('/v1/attest/register', padTo(body, LIMIT)))).toBe('201'); // 同一个挑战：413 那次没碰它
  });

  it('换票：补到正好 256 KiB 照过（200）；多 1 个字节 413、limit_bytes = 262144，那一次没问苹果、也没算进限速', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID);
    const tx = h.txJws();
    const cd = sessionClientData(await h.challenge(), tx);
    const body = { key_id: dev.keyIdB64, assertion: dev.assert(cd).toString('base64'), client_data: cd.toString('base64'), subscription: { transaction: tx } };
    const over = await h.postJson('/v1/session', padTo(body, LIMIT + 1));
    expect(over.status).toBe(413);
    expect((await json(over)).error).toMatchObject({ code: 'payload_too_large', limit_bytes: LIMIT });
    expect(appleCalls()).toBe(0);
    expect(await outcome(await h.postJson('/v1/session', padTo(body, LIMIT)))).toBe('200'); // 同一份签名：413 那次服务器什么都没动
    for (let i = 0; i < 5; i++) expect(await outcome(await exchange(dev))).toBe('200'); // 一共 6 次：413 那次没占名额
    expect(await outcome(await exchange(dev))).toBe(BY_DEVICE);
    expect(appleCalls()).toBe(6);
  });

  it('掌柜端点不受影响：300 KiB 的请求体照常转发（上限仍是 MAX_BODY_BYTES，默认 4 MiB）', async () => {
    await start({ DEV_BYPASS_TOKEN: BYPASS });
    h.upstream.countTokens(() => 1_000); // 300 KiB 过了硬闸的字节阈值，会先数一次：让它数得过
    const r = await h.keeper(simpleBody('extract', { messages: [{ role: 'user', content: 'x'.repeat(300 * 1024) }] }));
    expect(r.status).toBe(200);
    expect(h.cfg.maxBodyBytes).toBe(4 * 1024 * 1024);
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });
});

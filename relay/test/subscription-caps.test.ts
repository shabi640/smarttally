// 第三轮 RS2（RULINGS F9-52、F9-53、F9-58），走真的 HTTP 端点：
//  1. 「同时在用的 3 台设备」按一天算：一台设备每换一次票，名额占到「此刻 + SUBSCRIPTION_DEVICE_WINDOW_SECONDS（默认 86400）」，续期只往后延；
//  2. 每笔订阅按花费封顶：每天 SUBSCRIPTION_DAILY_BUDGET_USD（默认 $1）、每一期 SUBSCRIPTION_PERIOD_BUDGET_USD（默认 $3）；
//     一期 = 苹果回的那笔最新交易的 purchaseDate → expiresDate（跟续费日走），首月免费那一期同样；先判期限、再判日限；
//  3. 家人共享来的订阅不收（inAppOwnershipType 正好是 FAMILY_SHARED 才拦）。
// 苹果与上游都是测试里现造的假货（helpers/appstore.ts、helpers/fakeUpstream.ts），不连外网、没有任何真凭据。
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { loadConfig } from '../src/config.js';
import { utcDay } from '../src/limits.js';
import { Store } from '../src/store.js';
import type { AppleAnswer, TxOverrides } from './helpers/appstore.js';
import { FakeDevice, makePki, type TestPki } from './helpers/device.js';
import { textMessage } from './helpers/fakeUpstream.js';
import { BYPASS, makeHarness, simpleBody, TEST_APP_ID, TEST_OTID, TEST_SECRET, type Harness, type TestSession } from './helpers/harness.js';

const DAY = 86_400_000;
const HOUR = 3_600_000;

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
/** 「每笔订阅按花费封顶」这一组的台子：这组按标准价核数；运行地点乘数另见 test/r8b/inference-geo.test.ts（spend() 的 $0.50 / 百万 token 就是标准价）。 */
const STD_PRICE = { INFERENCE_GEO: 'global' };
const json = async (r: Response) => (await r.json()) as any;
const codeOf = async (r: Response) => (await json(r)).error?.code;
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);
const newDevice = async () => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  return dev;
};
/** 苹果那边说订着（交易体照 `tx` 改），手机也带同样的那份去换票。 */
const connect = async (dev: FakeDevice, tx: TxOverrides = {}, otid = TEST_OTID): Promise<TestSession> => {
  h.appStore.active(otid, tx);
  const r = await h.openSession(dev, h.txJws(otid, tx));
  expect(r.status).toBe(200);
  return { dev, otid, token: (await json(r)).token };
};
/** 苹果怎么答由 `answer` 定，手机带 `presented` 那份去换票。 */
const connectWith = async (dev: FakeDevice, answer: AppleAnswer, presented: TxOverrides = {}): Promise<TestSession> => {
  h.appStore.set(TEST_OTID, answer);
  const r = await h.openSession(dev, h.txJws(TEST_OTID, presented));
  expect(r.status).toBe(200);
  return { dev, otid: TEST_OTID, token: (await json(r)).token };
};
/** 这一期的起止钉死（假苹果默认按「此刻」现算，钟一推就像换了一期）。 */
const period = (purchaseDate: number, expiresDate: number): TxOverrides => ({ purchaseDate, expiresDate });
/** 上游下一次回答花掉 `usd` 美元：全是输出（默认单价 $0.50 / 百万 token），输入为 0。 */
const spend = (usd: number) =>
  h.upstream.enqueue({
    kind: 'message',
    message: textMessage('好', { usage: { input_tokens: 0, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: Math.round(usd * 2_000_000) } }),
  });
const ask = (s: TestSession) => h.signedKeeper(s, simpleBody());
/** 这一天（UTC）的正午：离 UTC 零点还有 12 小时，测试里不会无意跨天。 */
const noonOf = (ms: number) => {
  const d = new Date(ms);
  return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate(), 12);
};
const slotOf = (dev: FakeDevice) =>
  (h.store.db.prepare('SELECT slot_expires_at FROM subscription_devices WHERE otid = ? AND key_id = ?').get(TEST_OTID, dev.keyIdB64) as { slot_expires_at: number } | undefined)
    ?.slot_expires_at;

describe('「同时在用的设备」按一天算（RULINGS F9-52）', () => {
  it('名额占到换票那一刻 + 24 小时：票一小时就过期了，名额照样占着（第 2 台进不来）；满一天才让出', async () => {
    await start({ SUBSCRIPTION_MAX_DEVICES: '1' });
    const a = await newDevice();
    const b = await newDevice();
    const t0 = h.clock.now;
    const s = await connect(a);
    expect(slotOf(a)).toBe(t0 + DAY);
    h.clock.now = t0 + HOUR + 1000;
    expect(await codeOf(await ask(s))).toBe('token_expired'); // 票过期了
    const r = await h.openSession(b, h.txJws());
    expect(r.status).toBe(429);
    expect(await codeOf(r)).toBe('subscription_device_limit');
    expect(r.headers.get('retry-after')).toBe('82799'); // 24 小时 − 1 小时 1 秒
    h.clock.now = t0 + DAY; // 正好满一天
    expect((await h.openSession(b, h.txJws())).status).toBe(200);
  });

  it('续期只往后延、不往前缩：12 小时后同一台再换一次票，名额延到那时 + 24 小时', async () => {
    await start({ SUBSCRIPTION_MAX_DEVICES: '1' });
    const a = await newDevice();
    const b = await newDevice();
    const t0 = h.clock.now;
    await connect(a);
    h.clock.now = t0 + 12 * HOUR;
    await connect(a); // 已经占着名额的设备续期不受限
    expect(slotOf(a)).toBe(t0 + 36 * HOUR);
    // 给一个更早的到期时刻（比如窗口改小之后又换了票）：不往前缩
    expect(h.store.claimDeviceSlot(TEST_OTID, a.keyIdB64, t0 + 13 * HOUR, h.clock.now, 1)).toEqual({ ok: true });
    expect(slotOf(a)).toBe(t0 + 36 * HOUR);
    // 第一次换票满一天时，a 还占着（延过了）
    h.clock.now = t0 + 30 * HOUR;
    const r = await h.openSession(b, h.txJws());
    expect(await codeOf(r)).toBe('subscription_device_limit');
    expect(r.headers.get('retry-after')).toBe(String(6 * 3600));
  });

  it('收紧类的通知（退款 / 到期）清掉这笔订阅的名额：重新订上之后，原来被挡在外面的第 4 台进得来', async () => {
    for (const type of ['REFUND', 'EXPIRED']) {
      await start();
      const devs = [await newDevice(), await newDevice(), await newDevice(), await newDevice()];
      for (const d of devs.slice(0, 3)) await connect(d);
      expect(await codeOf(await h.openSession(devs[3]!, h.txJws()))).toBe('subscription_device_limit');
      const n = await h.postJson('/v1/appstore/notifications', { signedPayload: h.appStore.notification(type, TEST_OTID) });
      expect(n.status).toBe(200);
      expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(0);
      expect(await connect(devs[3]!)).toBeTruthy(); // 苹果又说订着了（重新订上）
      await h.close();
      h = undefined as unknown as Harness;
    }
  });

  it('SUBSCRIPTION_DEVICE_WINDOW_SECONDS 可配（这里 2 小时）', async () => {
    await start({ SUBSCRIPTION_DEVICE_WINDOW_SECONDS: '7200', SUBSCRIPTION_MAX_DEVICES: '1' });
    const a = await newDevice();
    const b = await newDevice();
    const t0 = h.clock.now;
    await connect(a);
    h.clock.now = t0 + HOUR;
    const r = await h.openSession(b, h.txJws());
    expect(await codeOf(r)).toBe('subscription_device_limit');
    expect(r.headers.get('retry-after')).toBe('3600');
    h.clock.now = t0 + 2 * HOUR;
    expect((await h.openSession(b, h.txJws())).status).toBe(200);
  });
});

describe('每笔订阅按花费封顶（RULINGS F9-53）', () => {
  it('每天 $1（默认）：几台设备合在一起算，到顶回 429 subscription_quota_exceeded（Retry-After 到 UTC 零点）；第二天清零，这一期接着累计', async () => {
    await start({ ...STD_PRICE });
    expect(h.cfg.subscriptionDailyBudgetUsd).toBe(1);
    h.clock.now = noonOf(h.clock.now);
    const P = period(h.clock.now - 5 * DAY, h.clock.now + 25 * DAY);
    const d1 = await newDevice();
    const d2 = await newDevice();
    const a = await connect(d1, P);
    const b = await connect(d2, P);
    spend(0.5);
    expect((await ask(a)).status).toBe(200);
    spend(0.5);
    expect((await ask(b)).status).toBe(200);
    const day = utcDay(h.clock.now);
    expect(h.store.getSubscriptionUsage(TEST_OTID, day).costMicroUsd).toBe(1_000_000);
    expect(h.store.getGlobalCostMicroUsd(day)).toBe(1_000_000); // 与全局日预算同一批增量
    for (const s of [a, b]) {
      const r = await ask(s);
      expect(r.status).toBe(429);
      expect(await codeOf(r)).toBe('subscription_quota_exceeded');
      expect(r.headers.get('retry-after')).toBe('43200'); // 正午到 UTC 零点
    }
    expect(h.upstream.messageCalls()).toHaveLength(2);
    // 第二天（UTC）：今天的花费从零记；这一期接着累计
    h.clock.now += DAY;
    const a2 = await connect(d1, P);
    spend(0.5);
    expect((await ask(a2)).status).toBe(200);
    expect(h.store.getSubscriptionUsage(TEST_OTID, utcDay(h.clock.now)).costMicroUsd).toBe(500_000);
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(1_500_000);
  });

  it('每期 $3（默认）：到顶回 429 subscription_period_quota_exceeded，带 resets_at（这一期的到期时刻）与 Retry-After', async () => {
    await start({ ...STD_PRICE, SUBSCRIPTION_DAILY_BUDGET_USD: '100' }); // 把每天那一道挪开，只看每期
    expect(h.cfg.subscriptionPeriodBudgetUsd).toBe(3);
    h.clock.now = noonOf(h.clock.now);
    const end = h.clock.now + 10 * DAY;
    const s = await connect(await newDevice(), period(h.clock.now - 20 * DAY, end));
    for (let i = 0; i < 6; i++) {
      spend(0.5);
      expect((await ask(s)).status).toBe(200);
    }
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(3_000_000);
    const r = await ask(s);
    expect(r.status).toBe(429);
    const body = await json(r);
    expect(body.error.code).toBe('subscription_period_quota_exceeded');
    expect(body.error.resets_at).toBe(new Date(end).toISOString());
    expect(body.error.retry_after).toBe(10 * 86_400);
    expect(r.headers.get('retry-after')).toBe(String(10 * 86_400));
    expect(h.upstream.messageCalls()).toHaveLength(6);
  });

  it('先判期限、再判日限：同一时刻每期、每天、连这台设备的日次数都到顶了，回的是期限那一个', async () => {
    await start({ ...STD_PRICE, SUBSCRIPTION_PERIOD_BUDGET_USD: '1', DEVICE_DAILY_REQUESTS: '2' });
    h.clock.now = noonOf(h.clock.now);
    const end = h.clock.now + 3 * DAY;
    const s = await connect(await newDevice(), period(h.clock.now - 27 * DAY, end));
    spend(0.5);
    expect((await ask(s)).status).toBe(200);
    spend(0.5);
    expect((await ask(s)).status).toBe(200);
    // 这时：这一期 $1 ≥ $1、今天 $1 ≥ $1、这台设备今天 2 次 ≥ 2 次
    const body = await json(await ask(s));
    expect(body.error.code).toBe('subscription_period_quota_exceeded');
    expect(body.error.resets_at).toBe(new Date(end).toISOString());
  });

  it('没有下一次续费日就不带 resets_at（也不带 Retry-After）：苹果说自动续关着 / 苹果没给续订信息 / 关自动续的通知来过', async () => {
    const cases: Array<[string, (dev: FakeDevice, P: TxOverrides) => Promise<TestSession>]> = [
      ['自动续关着', (dev, P) => connectWith(dev, { kind: 'status', status: 1, tx: P, renewal: { autoRenewStatus: 0 } }, P)],
      ['没有续订信息（不知道开没开）', (dev, P) => connectWith(dev, { kind: 'status', status: 1, tx: P, renewal: null }, P)],
      [
        '换票时开着，之后来了关自动续的通知',
        async (dev, P) => {
          const s = await connect(dev, P);
          const n = await h.postJson('/v1/appstore/notifications', {
            signedPayload: h.appStore.notification('DID_CHANGE_RENEWAL_STATUS', TEST_OTID, { subtype: 'AUTO_RENEW_DISABLED' }),
          });
          expect(n.status).toBe(200);
          return s;
        },
      ],
    ];
    for (const [name, open] of cases) {
      await start({ ...STD_PRICE, SUBSCRIPTION_PERIOD_BUDGET_USD: '0.4' });
      const P = period(h.clock.now - 5 * DAY, h.clock.now + 25 * DAY);
      const s = await open(await newDevice(), P);
      spend(0.5);
      expect((await ask(s)).status).toBe(200);
      const r = await ask(s);
      expect(r.status, name).toBe(429);
      const body = await json(r);
      expect(body.error.code, name).toBe('subscription_period_quota_exceeded');
      expect(body.error.resets_at, name).toBeUndefined();
      expect(body.error.retry_after, name).toBeUndefined();
      expect(r.headers.get('retry-after'), name).toBeNull();
      await h.close();
      h = undefined as unknown as Harness;
    }
  });

  it('续订之后（苹果回了新一期的交易）这一期的花费从零记；同一期再问一次苹果（开始时刻一样）不清零，结束时刻照苹果的改', async () => {
    await start({ ...STD_PRICE, SUBSCRIPTION_DAILY_BUDGET_USD: '100' });
    h.clock.now = noonOf(h.clock.now);
    const s0 = h.clock.now - 28 * DAY;
    const e0 = h.clock.now + 2 * HOUR;
    const dev = await newDevice();
    let s = await connect(dev, period(s0, e0));
    for (let i = 0; i < 6; i++) {
      spend(0.5);
      await ask(s);
    }
    expect((await json(await ask(s))).error.resets_at).toBe(new Date(e0).toISOString());
    // 续订：苹果在到期前扣了下一期的钱 —— 新的一笔交易，开始 = 扣款那一刻、结束 = 再往后一个月
    h.clock.now = e0 + 60_000;
    const s1 = e0 - HOUR;
    const e1 = e0 + 30 * DAY;
    s = await connect(dev, period(s1, e1));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ periodStartMs: s1, periodEndMs: e1, periodCostMicroUsd: 0 });
    spend(0.5);
    expect((await ask(s)).status).toBe(200);
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(500_000);
    // 同一期（开始时刻一样）再握一次手，苹果给的结束时刻往后挪了一周：花费接着记，结束时刻跟着苹果走
    const e1b = e1 + 7 * DAY;
    await connect(dev, period(s1, e1b));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ periodStartMs: s1, periodEndMs: e1b, periodCostMicroUsd: 500_000 });
  });

  it('扣款没成、在宽限期（苹果状态 4，没有新交易）：花费接着记在旧的那一期上，到顶不带 resets_at', async () => {
    await start({ ...STD_PRICE, SUBSCRIPTION_DAILY_BUDGET_USD: '100' });
    h.clock.now = noonOf(h.clock.now);
    const P0 = period(h.clock.now - 30 * DAY + 2 * HOUR, h.clock.now + 2 * HOUR);
    const dev = await newDevice();
    let s = await connect(dev, P0);
    for (let i = 0; i < 4; i++) {
      spend(0.5);
      expect((await ask(s)).status).toBe(200);
    }
    // 到期那一刻扣款没成：苹果说宽限期（4），最新那笔还是旧的；手机上那份也是旧的（已过期）
    h.clock.now += 3 * HOUR;
    s = await connectWith(dev, { kind: 'status', status: 4, tx: P0, renewal: { gracePeriodExpiresDate: h.clock.now + 6 * DAY } }, P0);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'grace', periodStartMs: P0.purchaseDate, periodCostMicroUsd: 2_000_000 });
    spend(0.5);
    expect((await ask(s)).status).toBe(200);
    spend(0.5);
    expect((await ask(s)).status).toBe(200);
    const body = await json(await ask(s));
    expect(body.error.code).toBe('subscription_period_quota_exceeded');
    expect(body.error.resets_at).toBeUndefined();
  });

  it('首月免费那一期同样两道限：每天 $1，跨天累计到 $3 封顶（第三天两道一起到顶，回的是期限那一个）', async () => {
    await start({ ...STD_PRICE });
    h.clock.now = noonOf(h.clock.now);
    const trialStart = h.clock.now - DAY;
    const trialEnd = trialStart + 30 * DAY;
    // 首月免费那一笔：price 0、推介优惠（字段名照 StoreKit 的 JWSTransaction 的记忆写的；服务器不看它们，照样按一期算）
    const trial: TxOverrides = { purchaseDate: trialStart, expiresDate: trialEnd, offerType: 1, offerDiscountType: 'FREE_TRIAL', price: 0 };
    const dev = await newDevice();
    for (let d = 0; d < 3; d++) {
      const s = await connect(dev, trial);
      spend(0.5);
      expect((await ask(s)).status).toBe(200);
      spend(0.5);
      expect((await ask(s)).status).toBe(200);
      const r = await ask(s);
      expect(r.status).toBe(429);
      const body = await json(r);
      if (d < 2) {
        expect(body.error.code).toBe('subscription_quota_exceeded');
      } else {
        expect(body.error.code).toBe('subscription_period_quota_exceeded');
        expect(body.error.resets_at).toBe(new Date(trialEnd).toISOString());
      }
      h.clock.now += DAY;
    }
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(3_000_000);
  });

  it('花费是转发之后才记的：到顶前的最后那一次会多放过去，之后才拦；被拦的请求不记花费、不到上游', async () => {
    await start({ ...STD_PRICE });
    h.clock.now = noonOf(h.clock.now);
    const s = await connect(await newDevice());
    spend(0.9);
    expect((await ask(s)).status).toBe(200);
    spend(0.5);
    expect((await ask(s)).status).toBe(200); // $0.9 < $1：放过去，这一次之后是 $1.4
    const day = utcDay(h.clock.now);
    expect(h.store.getSubscriptionUsage(TEST_OTID, day).costMicroUsd).toBe(1_400_000);
    expect(await codeOf(await ask(s))).toBe('subscription_quota_exceeded');
    expect(await codeOf(await ask(s))).toBe('subscription_quota_exceeded');
    expect(h.upstream.messageCalls()).toHaveLength(2);
    expect(h.store.getSubscriptionUsage(TEST_OTID, day).costMicroUsd).toBe(1_400_000);
  });

  it('订阅名下的花费与全局日预算逐笔相同：正常结束、流中途出错（没拿到最终用量的照 PROTOCOL §8.5 补记）都记', async () => {
    await start({ ...STD_PRICE });
    h.clock.now = noonOf(h.clock.now);
    const s = await connect(await newDevice());
    spend(0.25);
    expect((await ask(s)).status).toBe(200);
    h.upstream.enqueue({ kind: 'stream_error', error: { type: 'overloaded_error', message: 'busy' } });
    expect((await ask(s)).status).toBe(503);
    const day = utcDay(h.clock.now);
    const cost = h.store.getSubscriptionUsage(TEST_OTID, day).costMicroUsd;
    expect(cost).toBeGreaterThan(250_000); // 出错的那一次也记上了输入侧
    expect(cost).toBe(h.store.getGlobalCostMicroUsd(day));
    expect(h.store.getSubscription(TEST_OTID)?.periodCostMicroUsd).toBe(cost);
  });

  it('开发旁路不记在任何订阅名下：花费只进全局，每天 / 每期两道限不管它', async () => {
    await start({ ...STD_PRICE, DEV_BYPASS_TOKEN: BYPASS, DEV_BYPASS_DAILY_TOKENS: '100000000', SUBSCRIPTION_DAILY_BUDGET_USD: '0.1', SUBSCRIPTION_PERIOD_BUDGET_USD: '0.1' });
    for (let i = 0; i < 3; i++) {
      spend(0.5);
      expect((await h.keeper(simpleBody())).status).toBe(200);
    }
    expect(h.store.getGlobalCostMicroUsd(utcDay(h.clock.now))).toBe(1_500_000);
    expect((h.store.db.prepare('SELECT COUNT(*) AS n FROM subscription_usage').get() as { n: number }).n).toBe(0);
    expect((h.store.db.prepare('SELECT COUNT(*) AS n FROM subscriptions').get() as { n: number }).n).toBe(0);
  });

  it('三个新配置的默认值与取值范围', () => {
    const base = { ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000', APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };
    const c = loadConfig(base);
    expect(c.subscriptionDeviceWindowSeconds).toBe(86_400);
    expect(c.subscriptionDailyBudgetUsd).toBe(1);
    expect(c.subscriptionPeriodBudgetUsd).toBe(3);
    expect(loadConfig({ ...base, SUBSCRIPTION_DEVICE_WINDOW_SECONDS: '3600' }).subscriptionDeviceWindowSeconds).toBe(3600);
    expect(loadConfig({ ...base, SUBSCRIPTION_DEVICE_WINDOW_SECONDS: '2592000' }).subscriptionDeviceWindowSeconds).toBe(2_592_000);
    for (const bad of ['3599', '2592001', '1.5', 'day']) {
      expect(() => loadConfig({ ...base, SUBSCRIPTION_DEVICE_WINDOW_SECONDS: bad })).toThrow('SUBSCRIPTION_DEVICE_WINDOW_SECONDS');
    }
    expect(loadConfig({ ...base, SUBSCRIPTION_DAILY_BUDGET_USD: '0.5', SUBSCRIPTION_PERIOD_BUDGET_USD: '2.5' })).toMatchObject({
      subscriptionDailyBudgetUsd: 0.5,
      subscriptionPeriodBudgetUsd: 2.5,
    });
    for (const name of ['SUBSCRIPTION_DAILY_BUDGET_USD', 'SUBSCRIPTION_PERIOD_BUDGET_USD']) {
      for (const bad of ['-1', 'one']) expect(() => loadConfig({ ...base, [name]: bad })).toThrow(name);
    }
  });
});

describe('这一期怎么记（store）', () => {
  const OTID = '2000000000009009';
  it('开始时刻更晚才换新一期（花费清零）；一样 = 同一期（花费接着记、结束照新的）；更早 = 什么都不动', () => {
    const s = new Store(':memory:');
    const rec = (startMs: number, endMs: number) => s.recordSubscriptionCheck(OTID, 'Production', 'active', endMs, true, 1, { startMs, endMs });
    const get = () => s.getSubscription(OTID);
    rec(100, 200);
    s.addSubscriptionSpend(OTID, '2026-11-12', 10, 700);
    expect(get()).toMatchObject({ periodStartMs: 100, periodEndMs: 200, periodCostMicroUsd: 700 });
    rec(100, 250);
    expect(get()).toMatchObject({ periodStartMs: 100, periodEndMs: 250, periodCostMicroUsd: 700 });
    rec(50, 150);
    expect(get()).toMatchObject({ periodStartMs: 100, periodEndMs: 250, periodCostMicroUsd: 700 });
    rec(300, 400);
    expect(get()).toMatchObject({ periodStartMs: 300, periodEndMs: 400, periodCostMicroUsd: 0 });
    // 只有 token、没有花费的增量不动这一期；当天那一行 token 与花费各记各的
    s.addSubscriptionSpend(OTID, '2026-11-12', 3, 0);
    s.addSubscriptionSpend(OTID, '2026-11-12', 0, 5);
    expect(get()?.periodCostMicroUsd).toBe(5);
    expect(s.getSubscriptionUsage(OTID, '2026-11-12')).toEqual({ requests: 0, tokens: 13, costMicroUsd: 705 });
    s.close();
  });

  it('旧库（RS1 那一版的表，没有这一期与花费的列）打开时补上新列，原有数据不动', () => {
    const path = join(mkdtempSync(join(tmpdir(), 'relay-rs2-')), 'old.sqlite');
    const db = new DatabaseSync(path);
    db.exec(`
      CREATE TABLE subscriptions (otid TEXT PRIMARY KEY, environment TEXT NOT NULL, status TEXT NOT NULL, session_gen INTEGER NOT NULL DEFAULT 0,
        access_until INTEGER, auto_renew INTEGER, last_checked_at INTEGER, last_notification_at INTEGER, last_notification_type TEXT, updated_at INTEGER NOT NULL);
      CREATE TABLE subscription_usage (otid TEXT NOT NULL, day TEXT NOT NULL, requests INTEGER NOT NULL DEFAULT 0, tokens INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (otid, day));
      INSERT INTO subscriptions (otid, environment, status, session_gen, access_until, auto_renew, updated_at) VALUES ('${OTID}', 'Production', 'active', 2, 99, 1, 1);
      INSERT INTO subscription_usage (otid, day, requests, tokens) VALUES ('${OTID}', '2026-11-12', 5, 700);
    `);
    db.close();
    const s = new Store(path);
    expect(s.getSubscription(OTID)).toMatchObject({ sessionGen: 2, status: 'active', periodStartMs: undefined, periodEndMs: undefined, periodCostMicroUsd: 0 });
    expect(s.getSubscriptionUsage(OTID, '2026-11-12')).toEqual({ requests: 5, tokens: 700, costMicroUsd: 0 });
    s.recordSubscriptionCheck(OTID, 'Production', 'active', 20, true, 1, { startMs: 10, endMs: 20 });
    expect(s.getSubscription(OTID)).toMatchObject({ sessionGen: 2, periodStartMs: 10, periodEndMs: 20, periodCostMicroUsd: 0 });
    s.close();
  });
});

describe('票与这一期', () => {
  it('服务器没记着这一期的票（不是这一版的握手发的）→ 401 token_invalid，不转发；重新握手之后照常', async () => {
    await start();
    const dev = await newDevice();
    // 只收到过通知、从没握过手的订阅：行在、代数 0，但没有这一期
    h.store.noteSubscriptionNotification(TEST_OTID, 'Production', h.clock.now, 'DID_RENEW');
    const stale: TestSession = { dev, otid: TEST_OTID, token: h.sessionTokenFor(dev.keyIdB64, { gen: 0 }) };
    const r = await ask(stale);
    expect(r.status).toBe(401);
    expect(await codeOf(r)).toBe('token_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
    expect((await ask(await connect(dev))).status).toBe(200);
  });

  it('苹果回的那笔最新交易没有 purchaseDate（定不了这一期、封不了顶）或开始晚于结束 → 403 subscription_invalid；手机带来的那份没有不要紧', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID, { purchaseDate: undefined });
    expect(await codeOf(await h.openSession(dev, h.txJws()))).toBe('subscription_invalid');
    h.appStore.active(TEST_OTID, { purchaseDate: h.clock.now + 30 * DAY }); // 晚于 expiresDate（此刻 + 25 天）
    expect(await codeOf(await h.openSession(dev, h.txJws()))).toBe('subscription_invalid');
    expect(events('subscription_rejected').map((e) => e.detail)).toEqual([
      '苹果回的交易没有这一期的开始时间（purchaseDate）',
      '苹果回的交易没有这一期的开始时间（purchaseDate）',
    ]);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    h.appStore.active(TEST_OTID);
    expect((await h.openSession(dev, h.txJws(TEST_OTID, { purchaseDate: undefined }))).status).toBe(200);
  });
});

describe('家人共享来的订阅不收（RULINGS F9-58）', () => {
  it('手机带来的交易 inAppOwnershipType = FAMILY_SHARED → 403 subscription_invalid，不问苹果、不发票；日志写固定文字', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID); // 苹果那边就算订着也不行
    const r = await h.openSession(dev, h.txJws(TEST_OTID, { inAppOwnershipType: 'FAMILY_SHARED' }));
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_invalid');
    expect(h.appStore.calls).toHaveLength(0);
    expect(events('subscription_rejected').map((e) => [e.code, e.detail])).toEqual([['subscription_invalid', '家人共享来的订阅，本服务不收']]);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
  });

  it('苹果回的那笔交易 inAppOwnershipType = FAMILY_SHARED → 403 subscription_invalid（手机带来的那份没写这一格也拦），不占名额', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID, { inAppOwnershipType: 'FAMILY_SHARED' });
    const r = await h.openSession(dev, h.txJws());
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_invalid');
    expect(h.appStore.calls).toHaveLength(1);
    expect(events('subscription_rejected').map((e) => e.detail)).toEqual(['家人共享来的订阅，本服务不收']);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(0);
  });

  it('这一格没有 / 是 PURCHASED / 是别的值（大小写或空格不同也算别的值）→ 照常（宁可漏拦，不可把所有人都拦掉）', async () => {
    await start({ SUBSCRIPTION_MAX_DEVICES: '100' });
    for (const value of [undefined, null, 'PURCHASED', 'family_shared', 'Family_Shared', 'FAMILY_SHARED ', 'SOMETHING_NEW', 1]) {
      const tx: TxOverrides = value === undefined ? {} : { inAppOwnershipType: value };
      h.appStore.active(TEST_OTID, tx);
      const r = await h.openSession(await newDevice(), h.txJws(TEST_OTID, tx));
      expect(r.status, String(value)).toBe(200);
    }
    expect(events('subscription_rejected')).toHaveLength(0);
  });
});

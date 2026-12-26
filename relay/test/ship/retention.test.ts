// 上架前改动一：数据到期自动删（所有者 2026-11-16 定）。
//  · 设备编号那张表：「来过」= devices.last_seen_at（登记时写；每次设备签名验过 = 换票、掌柜请求，都更新）。90 天没来就删；被停用的同样删。
//  · 订阅那张表：「结束的时刻」E ——撤销（退款 / 撤销通知）的行 = updated_at；其余 = 到期时刻（access_until）与最后一次记这一行的时刻取晚的。
//    E 之后满 90 天就删（退款后 90 天，不看那一期本来还剩几天）。
//  · 不连带删 subscription_devices / subscription_usage / device_usage：它们各有自己的短期限，「一天 3 台」「每天限量」照样数得到。
// 两项天数可配（DEVICE_RETENTION_DAYS / SUBSCRIPTION_RETENTION_DAYS，1–3650，默认 90）。
// 全程用假钟（h.clock.now）、假上游、假苹果证书链与假签名，不连外网；假钟拨过一两百天，所以假苹果的叶证书要拉长有效期。
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { verifySession } from '../../src/auth/token.js';
import { ConfigError, loadConfig } from '../../src/config.js';
import { utcDay } from '../../src/limits.js';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import { FAKE_API_KEY } from '../helpers/fakeUpstream.js';
import { makeHarness, simpleBody, TEST_APP_ID, TEST_OTID, TEST_SECRET, type Harness } from '../helpers/harness.js';

const DAY = 86_400_000;
let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h?.close();
  h = undefined as unknown as Harness;
});
/** 假钟会被拨到两百多天以后：假苹果的叶证书（默认 30 天）要拉长，假 App Attest 的叶证书则在登记时按假钟现造（register 的第二个参数）。 */
const start = async (env: Record<string, string> = {}) => {
  h = await makeHarness({ SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE: '600', SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION: '600', ...env }, {
    pki,
    storeKit: { leafNotAfter: new Date(Date.now() + 2000 * DAY) },
  });
  return h.clock.now;
};
const json = async (r: Response) => (await r.json()) as any;
const codeOf = async (r: Response) => (await json(r)).error?.code;
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);
/** 走 HTTP 登记一台新设备（证书有效期按假钟造）。 */
const register = async (): Promise<FakeDevice> => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev, h.clock.now)).status).toBe(201);
  return dev;
};
/** 苹果说订着，这台设备拿一份交易凭据换票。 */
const exchange = (dev: FakeDevice, otid = TEST_OTID) => {
  h.appStore.active(otid);
  return h.openSession(dev, h.txJws(otid));
};
/** 假钟拨到某一刻，跑一次定时清理（server.ts 里每 60 秒一次）。 */
const sweepAt = (ms: number) => {
  h.clock.now = ms;
  h.sweep();
};
const notify = async (type: string, otid = TEST_OTID, subtype?: string) => {
  const r = await h.postJson('/v1/appstore/notifications', { signedPayload: h.appStore.notification(type, otid, subtype ? { subtype } : {}) });
  expect(r.status).toBe(200);
};
const deviceGone = (dev: FakeDevice) => h.store.getDevice(dev.keyIdB64) === undefined;
const subscriptionGone = (otid = TEST_OTID) => h.store.getSubscription(otid) === undefined;

describe('设备编号：90 天没来就删', () => {
  it('最后一次来过之后满 90 天（<= 那一刻）被 sweep 删掉；差 1 毫秒不删', async () => {
    const t0 = await start();
    const dev = await register(); // last_seen_at = t0
    sweepAt(t0 + 90 * DAY - 1);
    expect(deviceGone(dev)).toBe(false);
    sweepAt(t0 + 90 * DAY);
    expect(deviceGone(dev)).toBe(true);
  });

  it('「来过」会续命：第 60 天换了一次票的设备，第 100 天还在，到第 150 天（距上次满 90 天）被删', async () => {
    const t0 = await start();
    const dev = await register();
    sweepAt(t0 + 60 * DAY);
    expect((await exchange(dev)).status).toBe(200); // advanceCounter 把 last_seen_at 写成第 60 天
    sweepAt(t0 + 100 * DAY);
    expect(deviceGone(dev)).toBe(false);
    sweepAt(t0 + 150 * DAY - 1);
    expect(deviceGone(dev)).toBe(false);
    sweepAt(t0 + 150 * DAY);
    expect(deviceGone(dev)).toBe(true);
  });

  it('掌柜请求（带逐请求签名）同样续命：从最后一次请求起算 90 天', async () => {
    const t0 = await start();
    const dev = await register();
    const opened = await exchange(dev);
    expect(opened.status).toBe(200);
    const session = { dev, otid: TEST_OTID, token: (await json(opened)).token as string };
    h.clock.now = t0 + 50 * 60_000; // 票还有效（一小时）
    expect((await h.signedKeeper(session, simpleBody())).status).toBe(200);
    const lastRequest = h.clock.now;
    sweepAt(t0 + 90 * DAY); // 按登记 / 换票那一刻算已满 90 天，按最后一次请求算还差 50 分钟
    expect(deviceGone(dev)).toBe(false);
    sweepAt(lastRequest + 90 * DAY - 1);
    expect(deviceGone(dev)).toBe(false);
    sweepAt(lastRequest + 90 * DAY);
    expect(deviceGone(dev)).toBe(true);
  });

  it('删掉之后：旧 key 换票 403 device_unknown；新 key（App 的做法）HTTP 登记 201、换票 200；全程没有 429 / registration_limited；当天登记数只多 1', async () => {
    const t0 = await start();
    const old = await register();
    expect((await exchange(old)).status).toBe(200);
    sweepAt(t0 + 90 * DAY);
    expect(deviceGone(old)).toBe(true);
    const today = utcDay(h.clock.now);
    const before = h.store.getRegistrations(today);

    const seen: Array<{ status: number; code: string | undefined }> = [];
    const note = async (r: Response) => {
      seen.push({ status: r.status, code: await codeOf(r) });
      return r.status;
    };
    expect(await note(await exchange(old))).toBe(403);
    expect(seen[0]!.code).toBe('device_unknown');

    const fresh = new FakeDevice(pki, TEST_APP_ID);
    expect(await note(await h.register(fresh, h.clock.now))).toBe(201);
    expect(await note(await exchange(fresh))).toBe(200);
    expect(h.store.getRegistrations(today) - before).toBe(1);
    expect(seen.map((s) => s.status)).not.toContain(429);
    expect(seen.map((s) => s.code)).not.toContain('registration_limited');
  });

  it('被停用（revoked）的设备 90 天没来同样删掉；删掉之后旧 key 回 device_unknown，不再是 device_revoked', async () => {
    const t0 = await start();
    const dev = await register();
    h.store.setRevoked(dev.keyIdB64, true);
    sweepAt(t0 + 90 * DAY - 1);
    expect(h.store.getDevice(dev.keyIdB64)?.revoked).toBe(true);
    expect(await codeOf(await exchange(dev))).toBe('device_revoked');
    sweepAt(t0 + 90 * DAY);
    expect(deviceGone(dev)).toBe(true);
    expect(await codeOf(await exchange(dev))).toBe('device_unknown');
  });
});

describe('订阅：到期或退款后 90 天删', () => {
  it('苹果说订着、access_until 在 25 天后、此后再没人来：第 100 天还在（距到期 75 天），到期满 90 天那一刻被删', async () => {
    const t0 = await start();
    expect((await exchange(await register())).status).toBe(200);
    const accessUntil = t0 + 25 * DAY;
    expect(h.store.getSubscription(TEST_OTID)?.accessUntilMs).toBe(accessUntil);
    sweepAt(t0 + 100 * DAY);
    expect(subscriptionGone()).toBe(false);
    sweepAt(accessUntil + 90 * DAY - 1);
    expect(subscriptionGone()).toBe(false);
    sweepAt(accessUntil + 90 * DAY);
    expect(subscriptionGone()).toBe(true);
  });

  it('到期通知（EXPIRED）记下之后满 90 天被删；之前不删', async () => {
    const t0 = await start();
    expect((await exchange(await register())).status).toBe(200);
    const expiredAt = t0 + 26 * DAY; // 已过到期时刻（access_until 在第 25 天）
    h.clock.now = expiredAt;
    await notify('EXPIRED', TEST_OTID, 'VOLUNTARY');
    expect(h.store.getSubscription(TEST_OTID)?.status).toBe('expired');
    sweepAt(expiredAt + 60 * DAY);
    expect(subscriptionGone()).toBe(false);
    sweepAt(expiredAt + 90 * DAY - 1);
    expect(subscriptionGone()).toBe(false);
    sweepAt(expiredAt + 90 * DAY);
    expect(subscriptionGone()).toBe(true);
  });

  it('退款通知（REFUND）那一刻 access_until 还在 20 天后：退款满 90 天就删（不是 110 天）', async () => {
    const t0 = await start();
    expect((await exchange(await register())).status).toBe(200);
    const refundedAt = t0 + 5 * DAY;
    h.clock.now = refundedAt;
    await notify('REFUND');
    const row = h.store.getSubscription(TEST_OTID);
    expect(row?.status).toBe('revoked');
    expect((row?.accessUntilMs ?? 0) - refundedAt).toBe(20 * DAY); // 那一期本来还有 20 天
    sweepAt(refundedAt + 90 * DAY - 1);
    expect(subscriptionGone()).toBe(false);
    sweepAt(refundedAt + 90 * DAY); // 不等到 access_until + 90 天（= 退款后第 110 天）
    expect(subscriptionGone()).toBe(true);
  });

  it('之后又来一条不影响放行的通知（DID_CHANGE_RENEWAL_STATUS）：从那一刻重新算 90 天', async () => {
    const t0 = await start();
    expect((await exchange(await register())).status).toBe(200);
    const refundedAt = t0 + 5 * DAY;
    h.clock.now = refundedAt;
    await notify('REFUND');
    const laterAt = refundedAt + 60 * DAY;
    sweepAt(laterAt);
    expect(subscriptionGone()).toBe(false);
    await notify('DID_CHANGE_RENEWAL_STATUS', TEST_OTID, 'AUTO_RENEW_DISABLED');
    expect(h.store.getSubscription(TEST_OTID)?.status).toBe('revoked'); // 状态不动，只有 updated_at 变了
    sweepAt(refundedAt + 90 * DAY); // 按退款那一刻算已满 90 天
    expect(subscriptionGone()).toBe(false);
    sweepAt(laterAt + 90 * DAY - 1);
    expect(subscriptionGone()).toBe(false);
    sweepAt(laterAt + 90 * DAY);
    expect(subscriptionGone()).toBe(true);
  });

  it('还在有效期里的订阅（access_until 在将来）无论 updated_at 多旧都不删；同样旧、但已过期超过 90 天的那一行被删', async () => {
    const now = await start();
    const period = { startMs: now - 1000 * DAY, endMs: now + 10 * DAY };
    const STILL = '2000000000009001';
    const LONG_GONE = '2000000000009002';
    h.store.recordSubscriptionCheck(STILL, 'Production', 'active', now + 10 * DAY, true, now - 1000 * DAY, period);
    h.store.recordSubscriptionCheck(LONG_GONE, 'Production', 'active', now - 100 * DAY, true, now - 100 * DAY, { startMs: now - 130 * DAY, endMs: now - 100 * DAY });
    sweepAt(now);
    expect(subscriptionGone(STILL)).toBe(false);
    expect(subscriptionGone(LONG_GONE)).toBe(true);
    sweepAt(now + 100 * DAY - 1); // 到期（第 10 天）之后 90 天少 1 毫秒
    expect(subscriptionGone(STILL)).toBe(false);
    sweepAt(now + 100 * DAY);
    expect(subscriptionGone(STILL)).toBe(true);
  });

  it('订阅行删掉之后，那个人再来换票：服务器又去问了苹果、200、新行代数 0、这一期的花费从 0 记', async () => {
    const t0 = await start();
    expect((await exchange(await register())).status).toBe(200);
    await notify('REFUND'); // 代数加一
    h.store.addSubscriptionSpend(TEST_OTID, utcDay(t0), 500, 123_456);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ sessionGen: 1, periodCostMicroUsd: 123_456 });
    sweepAt(t0 + 90 * DAY);
    expect(subscriptionGone()).toBe(true);

    const fresh = await register(); // 旧设备也 90 天没来，已经删了；App 会新建 key 重新登记
    const asked = h.appStore.calls.length;
    const r = await exchange(fresh); // 这一次苹果说订着（重新订了）
    expect(r.status).toBe(200);
    expect(h.appStore.calls.length).toBe(asked + 1);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'active', sessionGen: 0, periodCostMicroUsd: 0, periodStartMs: h.clock.now - 5 * DAY });
    expect(verifySession(TEST_SECRET, (await json(r)).token, Math.floor(h.clock.now / 1000))).toMatchObject({ ok: true, claims: { otid: TEST_OTID, gen: 0 } });
  });

  it('不连带：订阅行删了，subscription_devices 里还没到期的名额与当天的用量都还在（「一天 3 台」照样数得到）', async () => {
    const t0 = await start({ SUBSCRIPTION_RETENTION_DAYS: '1', SUBSCRIPTION_DEVICE_WINDOW_SECONDS: String(30 * 86_400) });
    const devices = [await register(), await register(), await register()];
    for (const d of devices) expect((await exchange(d)).status).toBe(200); // 每台占名额到第 30 天
    expect(h.store.activeDeviceCount(TEST_OTID, t0)).toBe(3);

    const at = t0 + 26 * DAY; // 到期（第 25 天）满 1 天：订阅行该删了；名额还剩 4 天
    h.clock.now = at;
    const today = utcDay(at);
    h.store.addSubscriptionRequest(TEST_OTID, today);
    h.store.addDeviceRequest(devices[0]!.keyIdB64, today);
    h.sweep();
    expect(subscriptionGone()).toBe(true);
    expect(h.store.activeDeviceCount(TEST_OTID, at)).toBe(3);
    expect(h.store.getSubscriptionUsage(TEST_OTID, today).requests).toBe(1);
    expect(h.store.getDeviceUsage(devices[0]!.keyIdB64, today).requests).toBe(1);
    // 第 4 台设备来换票：行是新建的，但在用的名额数得到，照样被拦
    const fourth = await register();
    const r = await exchange(fourth);
    expect(r.status).toBe(429);
    expect(await codeOf(r)).toBe('subscription_device_limit');
  });
});

describe('日志与配置', () => {
  it('删了东西的那次 sweep 记一条 retention_purged（n_devices / n_subscriptions 是实数），整行没有 key id、交易号、dev / sub 的 hash；什么都没删的 sweep 不记', async () => {
    const t0 = await start();
    const subscriber = await register();
    const bystander = await register();
    expect((await exchange(subscriber)).status).toBe(200);
    await notify('REFUND'); // 订阅 E = 此刻
    sweepAt(t0 + 90 * DAY - 1);
    expect(events('retention_purged')).toHaveLength(0); // 都没到期：不记
    sweepAt(t0 + 90 * DAY);
    const purged = events('retention_purged');
    expect(purged).toHaveLength(1);
    expect(purged[0]).toMatchObject({ n_devices: 2, n_subscriptions: 1 });
    expect(Object.keys(purged[0]).sort()).toEqual(['event', 'kind', 'level', 'n_devices', 'n_subscriptions', 't']);
    const line = h.logs.find((l) => l.includes('retention_purged'))!;
    for (const secret of [subscriber.keyIdB64, bystander.keyIdB64, TEST_OTID, '"dev"', '"sub"']) expect(line).not.toContain(secret);
    sweepAt(t0 + 91 * DAY); // 这次什么都没删
    expect(events('retention_purged')).toHaveLength(1);
  });

  it('配置：两项天数用上了（设 30 / 10 就按 30 / 10 删，不是 90）', async () => {
    const t0 = await start({ DEVICE_RETENTION_DAYS: '30', SUBSCRIPTION_RETENTION_DAYS: '10' });
    expect(h.cfg.deviceRetentionDays).toBe(30);
    expect(h.cfg.subscriptionRetentionDays).toBe(10);
    const dev = await register();
    expect((await exchange(dev)).status).toBe(200); // last_seen = updated_at = t0，access_until = 第 25 天
    sweepAt(t0 + 30 * DAY - 1);
    expect(deviceGone(dev)).toBe(false);
    sweepAt(t0 + 30 * DAY);
    expect(deviceGone(dev)).toBe(true);
    sweepAt(t0 + 35 * DAY - 1);
    expect(subscriptionGone()).toBe(false);
    sweepAt(t0 + 35 * DAY);
    expect(subscriptionGone()).toBe(true);
  });

  describe('配置项', () => {
    const base = { ANTHROPIC_API_KEY: FAKE_API_KEY, APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET };
    it('DEVICE_RETENTION_DAYS / SUBSCRIPTION_RETENTION_DAYS 默认都是 90；1 与 3650 可以；0、3651、1.5、abc 报 ConfigError', () => {
      const d = loadConfig(base);
      expect(d.deviceRetentionDays).toBe(90);
      expect(d.subscriptionRetentionDays).toBe(90);
      for (const [key, field] of [
        ['DEVICE_RETENTION_DAYS', 'deviceRetentionDays'],
        ['SUBSCRIPTION_RETENTION_DAYS', 'subscriptionRetentionDays'],
      ] as const) {
        expect(loadConfig({ ...base, [key]: '1' })[field]).toBe(1);
        expect(loadConfig({ ...base, [key]: '3650' })[field]).toBe(3650);
        for (const bad of ['0', '3651', '1.5', 'abc', '-1']) {
          expect(() => loadConfig({ ...base, [key]: bad }), `${key}=${bad}`).toThrow(ConfigError);
          expect(() => loadConfig({ ...base, [key]: bad }), `${key}=${bad}`).toThrow(key);
        }
      }
    });
  });
});

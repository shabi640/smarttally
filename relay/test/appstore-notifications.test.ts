// 第 3 层（RULINGS F8-46）：苹果的服务器通知。退款 / 撤销 / 到期当场停；通知只收紧、不放行；重复投递幂等。
// 通知是用测试里现造的假「苹果」证书链签的（helpers/appstore.ts）。
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { effectOf } from '../src/appstore/notifications.js';
import { NOTIFICATION_DEDUP_RETENTION_MS } from '../src/store.js';
import { FakeAppStore, makeStoreKitPki, signJws } from './helpers/appstore.js';
import { FakeDevice, makePki, type TestPki } from './helpers/device.js';
import { makeHarness, simpleBody, TEST_APP_ID, TEST_BUNDLE_ID, TEST_OTID, type Harness, type TestSession } from './helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h?.close();
  h = undefined as unknown as Harness; // 有的测试不搭台子
});
const start = async (env: Record<string, string> = {}, subscriptions = true) => {
  h = await makeHarness(env, { pki, subscriptions });
};
const json = async (r: Response) => (await r.json()) as any;
const codeOf = async (r: Response) => (await json(r)).error?.code;
const notify = (signedPayload: string) => h.postJson('/v1/appstore/notifications', { signedPayload });
const connect = async (otid = TEST_OTID): Promise<TestSession> => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  h.appStore.active(otid);
  const r = await h.openSession(dev, h.txJws(otid));
  expect(r.status).toBe(200);
  return { dev, otid, token: (await json(r)).token };
};
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);

describe('通知类型 → 对订阅做什么', () => {
  it('退款 / 撤销 = revoke；到期 / 宽限期过了 = expire；扣款没成看有没有宽限期；开关自动续只记一笔；好消息不动', () => {
    expect(effectOf('REFUND', undefined)).toBe('revoke');
    expect(effectOf('REVOKE', undefined)).toBe('revoke');
    expect(effectOf('EXPIRED', 'VOLUNTARY')).toBe('expire');
    expect(effectOf('EXPIRED', 'BILLING_RETRY')).toBe('expire');
    expect(effectOf('GRACE_PERIOD_EXPIRED', undefined)).toBe('expire');
    expect(effectOf('DID_FAIL_TO_RENEW', undefined)).toBe('billing_retry');
    expect(effectOf('DID_FAIL_TO_RENEW', 'GRACE_PERIOD')).toBe('grace');
    expect(effectOf('DID_CHANGE_RENEWAL_STATUS', 'AUTO_RENEW_DISABLED')).toBe('auto_renew_off');
    expect(effectOf('DID_CHANGE_RENEWAL_STATUS', 'AUTO_RENEW_ENABLED')).toBe('auto_renew_on');
    for (const good of ['SUBSCRIBED', 'DID_RENEW', 'REFUND_REVERSED', 'REFUND_DECLINED', 'RENEWAL_EXTENDED', 'OFFER_REDEEMED', 'TEST', 'SOMETHING_NEW']) {
      expect(effectOf(good, undefined)).toBe('none');
    }
  });
});

describe('退款、撤销、到期：当场停', () => {
  for (const [type, subtype, status] of [
    ['REFUND', undefined, 'revoked'],
    ['REVOKE', undefined, 'revoked'],
    ['EXPIRED', 'VOLUNTARY', 'expired'],
    ['GRACE_PERIOD_EXPIRED', undefined, 'expired'],
    ['DID_FAIL_TO_RENEW', undefined, 'billing_retry'],
  ] as const) {
    it(`${type}${subtype ? ' / ' + subtype : ''}：这笔订阅名下所有设备的票立刻作废（下一个请求就 401，不转发）`, async () => {
      await start();
      const a = await connect();
      const b = await connect();
      const other = await connect('2000000000002002');
      expect((await h.signedKeeper(a, simpleBody())).status).toBe(200);

      const r = await notify(h.appStore.notification(type, TEST_OTID, subtype ? { subtype } : {}));
      expect(r.status).toBe(200);
      expect(await r.json()).toEqual({ ok: true });
      expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status, sessionGen: 1 });

      for (const s of [a, b]) {
        const k = await h.signedKeeper(s, simpleBody());
        expect(k.status).toBe(401);
        expect(await codeOf(k)).toBe('token_invalid');
      }
      expect(h.upstream.messageCalls()).toHaveLength(1);
      // 别的订阅不受牵连
      expect((await h.signedKeeper(other, simpleBody())).status).toBe(200);
      // 在用设备的名额一并清掉
      expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(0);
    });
  }

  it('退款之后重新握手：苹果说已撤销 → 换不到新票（subscription_revoked）', async () => {
    await start();
    const s = await connect();
    await notify(h.appStore.notification('REFUND', TEST_OTID));
    h.appStore.set(TEST_OTID, { kind: 'status', status: 5 });
    const r = await h.openSession(s.dev, h.txJws());
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_revoked');
  });

  it('到期之后又续上了：旧票仍然是废的，重新握手（苹果说订着）才拿到新一代的票', async () => {
    await start();
    const s = await connect();
    await notify(h.appStore.notification('EXPIRED', TEST_OTID, { subtype: 'VOLUNTARY' }));
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('token_invalid');
    h.appStore.active(TEST_OTID);
    const r = await h.openSession(s.dev, h.txJws());
    expect(r.status).toBe(200);
    const fresh = { ...s, token: (await json(r)).token };
    expect(JSON.parse(Buffer.from(fresh.token.split('.')[1], 'base64url').toString()).gen).toBe(1);
    expect((await h.signedKeeper(fresh, simpleBody())).status).toBe(200);
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('token_invalid'); // 旧票没有跟着活过来
    expect(h.store.getSubscription(TEST_OTID)?.status).toBe('active');
  });

  it('这笔订阅还没连过服务器，退款通知先到：照样记下，之后凭「以前的代」发不出能用的票', async () => {
    await start();
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    expect((await notify(h.appStore.notification('REFUND', TEST_OTID))).status).toBe(200);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'revoked', sessionGen: 1 });
    const dev = new FakeDevice(pki, TEST_APP_ID);
    h.store.insertDevice(dev.keyIdB64, dev.publicKeySpkiDer, 'production', h.clock.now);
    const stale = h.sessionTokenFor(dev.keyIdB64, { gen: 0 });
    expect(await codeOf(await h.signedKeeper({ dev, otid: TEST_OTID, token: stale }, simpleBody()))).toBe('token_invalid');
  });
});

describe('通知只收紧，不放行', () => {
  it('关掉 / 打开自动续、进入宽限期：记一笔，票不动', async () => {
    await start();
    const s = await connect();
    await notify(h.appStore.notification('DID_CHANGE_RENEWAL_STATUS', TEST_OTID, { subtype: 'AUTO_RENEW_DISABLED' }));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'active', sessionGen: 0, autoRenew: false });
    await notify(h.appStore.notification('DID_CHANGE_RENEWAL_STATUS', TEST_OTID, { subtype: 'AUTO_RENEW_ENABLED' }));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ autoRenew: true });
    await notify(h.appStore.notification('DID_FAIL_TO_RENEW', TEST_OTID, { subtype: 'GRACE_PERIOD' }));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'grace', sessionGen: 0 });
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
  });

  it('好消息（续订成功、重新订、退款被撤回）不会让作废的票活过来，也不改状态——要用得重新握手、由苹果说了算', async () => {
    await start();
    const s = await connect();
    await notify(h.appStore.notification('REFUND', TEST_OTID));
    for (const type of ['DID_RENEW', 'SUBSCRIBED', 'REFUND_REVERSED']) {
      expect((await notify(h.appStore.notification(type, TEST_OTID))).status).toBe(200);
    }
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'revoked', sessionGen: 1 });
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('token_invalid');
  });

  it('好消息通知造不出一笔「订着」的订阅：没连过的订阅收到 DID_RENEW，状态是 unknown，没有票', async () => {
    await start();
    await notify(h.appStore.notification('DID_RENEW', TEST_OTID));
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'unknown', sessionGen: 0 });
  });

  it('不认识的通知类型、测试通知、别的商品的通知：确认收到，什么都不动', async () => {
    await start();
    const s = await connect();
    expect((await notify(h.appStore.notification('SOMETHING_NEW', TEST_OTID))).status).toBe(200);
    expect((await notify(h.appStore.notification('TEST', undefined))).status).toBe(200);
    expect((await notify(h.appStore.notification('REFUND', TEST_OTID, { tx: { productId: 'some.other.product' } }))).status).toBe(200);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'active', sessionGen: 0 });
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
  });
});

describe('幂等', () => {
  it('同一条通知（同一个 notificationUUID）重复投递：只生效一次', async () => {
    await start();
    await connect();
    const payload = h.appStore.notification('REFUND', TEST_OTID, { uuid: '11111111-2222-3333-4444-555555555555' });
    expect(await (await notify(payload)).json()).toEqual({ ok: true });
    for (let i = 0; i < 3; i++) {
      const r = await notify(payload);
      expect(r.status).toBe(200);
      expect(await r.json()).toEqual({ ok: true, duplicate: true });
    }
    expect(h.store.getSubscription(TEST_OTID)?.sessionGen).toBe(1);
    expect(events('appstore_notification')).toHaveLength(1);
  });

  it('重复的退款通知不会把退款之后重新订上的人再踢一次', async () => {
    await start();
    const s = await connect();
    const payload = h.appStore.notification('REFUND', TEST_OTID);
    await notify(payload);
    h.appStore.active(TEST_OTID); // 之后重新订上了
    const fresh = { ...s, token: (await json(await h.openSession(s.dev, h.txJws()))).token };
    await notify(payload); // 苹果重投
    expect((await h.signedKeeper(fresh, simpleBody())).status).toBe(200);
  });

  it('去重记录留 30 天，定时清理不会提前删', async () => {
    await start();
    const payload = h.appStore.notification('REFUND', TEST_OTID);
    await notify(payload);
    h.clock.now += NOTIFICATION_DEDUP_RETENTION_MS - 60_000;
    h.sweep();
    // 证书链在 30 天后仍有效（假中间证书有效期 365 天）；叶证书 30 天到期，带 5 分钟容忍——这里还差 1 分钟到期
    expect(await (await notify(payload)).json()).toEqual({ ok: true, duplicate: true });
    expect(NOTIFICATION_DEDUP_RETENTION_MS).toBe(30 * 86_400_000);
  });
});

describe('伪造与不该收的通知', () => {
  it('不是苹果签的（另一个根）→ 400 notification_invalid，订阅纹丝不动', async () => {
    await start();
    const s = await connect();
    const evil = new FakeAppStore(makeStoreKitPki(), TEST_BUNDLE_ID, () => h.clock.now);
    const r = await notify(evil.notification('REFUND', TEST_OTID));
    expect(r.status).toBe(400);
    expect(await codeOf(r)).toBe('notification_invalid');
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'active', sessionGen: 0 });
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    expect(events('notification_rejected')).toHaveLength(1);
  });

  it('外壳是真的、里面那份交易是伪造的 → 拒绝', async () => {
    await start();
    await connect();
    const forgedTx = signJws(makeStoreKitPki(), { originalTransactionId: TEST_OTID, bundleId: TEST_BUNDLE_ID, productId: h.cfg.appStoreProductId, environment: 'Production' });
    const r = await notify(h.appStore.notification('REFUND', undefined, { data: { signedTransactionInfo: forgedTx } }));
    expect(r.status).toBe(400);
    expect(h.store.getSubscription(TEST_OTID)?.sessionGen).toBe(0);
  });

  it('签名被改 / 体被改 / 不是 JWS / 没有 signedPayload / 没有 data / 没有 UUID → 拒绝', async () => {
    await start();
    await connect();
    const good = h.appStore.notification('REFUND', TEST_OTID);
    const [hd, body, sig] = good.split('.') as [string, string, string];
    const flipped = Buffer.from(sig, 'base64url');
    flipped[0] = flipped[0]! ^ 0xff;
    const bad = [
      `${hd}.${body}.${flipped.toString('base64url')}`,
      h.appStore.notification('REFUND', TEST_OTID, { jws: { tamperPayload: { notificationType: 'REFUND', notificationUUID: 'aaaaaaaa-0000', data: {} } } }),
      'not-a-jws',
      h.appStore.notification('REFUND', TEST_OTID, { data: null }),
      h.appStore.notification('REFUND', TEST_OTID, { uuid: '' }),
    ];
    for (const p of bad) {
      const r = await notify(p);
      expect(r.status).toBe(400);
      expect(await codeOf(r)).toBe('notification_invalid');
    }
    for (const b of [{}, { signedPayload: 7 }, []]) {
      const r = await h.postJson('/v1/appstore/notifications', b);
      expect(r.status).toBe(400);
      expect(await codeOf(r)).toBe('invalid_request');
    }
    expect(h.store.getSubscription(TEST_OTID)?.sessionGen).toBe(0);
  });

  it('别的 App 的通知（bundle id 不符）→ 403，不动', async () => {
    await start();
    await connect();
    const r = await notify(h.appStore.notification('REFUND', TEST_OTID, { bundleId: 'com.someone.else' }));
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('notification_invalid');
    expect(h.store.getSubscription(TEST_OTID)?.sessionGen).toBe(0);
  });

  it('沙盒的通知：开关关着 → 403 subscription_sandbox_rejected；开了才处理', async () => {
    await start();
    const r = await notify(h.appStore.notification('REFUND', TEST_OTID, { environment: 'Sandbox' }));
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_sandbox_rejected');
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    await h.close();
    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    expect((await notify(h.appStore.notification('REFUND', TEST_OTID, { environment: 'Sandbox' }))).status).toBe(200);
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'revoked', environment: 'Sandbox' });
  });

  it('通知里的环境既不是 Production 也不是 Sandbox / 通知与里面交易的环境不一致 → 拒绝', async () => {
    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    expect((await notify(h.appStore.notification('REFUND', TEST_OTID, { environment: 'Xcode' }))).status).toBe(403);
    expect((await notify(h.appStore.notification('REFUND', TEST_OTID, { environment: 'Sandbox', tx: { environment: 'Production' } }))).status).toBe(400);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
  });

  it('服务器没配苹果根证书 → 503 relay_misconfigured（验不了就不收）', async () => {
    await start({}, false);
    const r = await notify(h.appStore.notification('REFUND', TEST_OTID));
    expect(r.status).toBe(503);
    expect(await codeOf(r)).toBe('relay_misconfigured');
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
  });

  it('请求体超过 256 KiB → 413；不按来源限速（第三轮 RS3）：连着投 150 条伪造的，条条照常校验、回 400，没有 429', async () => {
    // 旧配置项还写着 2（原来第 3 条起 429 rate_limited；它的默认值是每分钟 120 条）：已经不看了。
    await start({ NOTIFICATIONS_PER_MINUTE_PER_IP: '2' });
    const big = await notify('x'.repeat(300 * 1024));
    expect(big.status).toBe(413);
    const codes = new Set<string>();
    for (let i = 0; i < 150; i++) {
      const r = await notify('nope');
      codes.add(`${r.status} ${await codeOf(r)}`);
    }
    expect([...codes]).toEqual(['400 notification_invalid']);
  });

  it('日志里只有订阅的 hash，没有原始交易号', async () => {
    await start();
    const s = await connect();
    await h.signedKeeper(s, simpleBody());
    await notify(h.appStore.notification('REFUND', TEST_OTID));
    const all = h.logs.join('\n');
    expect(all).not.toContain(TEST_OTID);
    const subs = new Set(h.logs.map((l) => JSON.parse(l).sub).filter(Boolean));
    expect(subs.size).toBe(1);
    expect([...subs][0]).toMatch(/^[0-9a-f]{12}$/);
    expect(events('appstore_notification')[0]).toMatchObject({ detail: 'REFUND', code: 'revoke' });
  });
});

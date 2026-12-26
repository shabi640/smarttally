// 第 2、4、5 层（RULINGS F8-46 / F8-47），走真的 HTTP 端点：
//  2. 建会话要带苹果签名的订阅凭据，服务器验完还要自己去问苹果；查不到 / 连不上 = 拒绝；
//  4. 票只在两样都过了之后发，绑着设备钥匙与这笔订阅，活不过订阅本身；
//  5. 每笔订阅每天的总量、同时在用的设备数、全局日预算。
// 苹果的证书链与 App Store Server API 都是测试里现造的假货（helpers/appstore.ts），不连外网。
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { utcDay } from '../src/limits.js';
import { verifySession } from '../src/auth/token.js';
import { makeStoreKitPki, signJws, TEST_PRODUCT_ID, txPayload } from './helpers/appstore.js';
import { FakeDevice, makePki, sessionClientData, type TestPki } from './helpers/device.js';
import { textMessage } from './helpers/fakeUpstream.js';
import { makeHarness, simpleBody, TEST_APP_ID, TEST_BUNDLE_ID, TEST_OTID, TEST_SECRET, type Harness, type TestSession } from './helpers/harness.js';

const DAY = 86_400_000;
let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h.close();
});
const start = async (env: Record<string, string> = {}, subscriptions = true) => {
  h = await makeHarness(env, { pki, subscriptions });
};
/** 同一把钥匙在同一分钟里握十几次手的测试用：把换票的两道限速放宽（它们本身在 session-exchange-limits.test.ts 里测）。 */
const MANY_HANDSHAKES = { SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE: '600', SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION: '600' };
const json = async (r: Response) => (await r.json()) as any;
const codeOf = async (r: Response) => (await json(r)).error?.code;
const newDevice = async () => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  return dev;
};
/** 登记 + 苹果那边订着 + 换票，一步到位。 */
const connect = async (otid = TEST_OTID, dev?: FakeDevice): Promise<TestSession> => {
  const d = dev ?? (await newDevice());
  h.appStore.active(otid);
  const r = await h.openSession(d, h.txJws(otid));
  expect(r.status).toBe(200);
  return { dev: d, otid, token: (await json(r)).token };
};
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);

describe('建会话：订阅凭据（第 2 层）', () => {
  it('设备签名 + 苹果签名的交易 + 苹果说订着 → 发票；票绑着这把钥匙和这笔订阅；拿票 + 逐请求签名能调掌柜', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID);
    const r = await h.openSession(dev, h.txJws());
    expect(r.status).toBe(200);
    const body = await json(r);
    expect(body.token_type).toBe('Bearer');
    expect(body.expires_in).toBe(3600);
    expect(body.server_time).toBe(h.clock.now);
    const check = verifySession(TEST_SECRET, body.token, Math.floor(h.clock.now / 1000));
    expect(check).toMatchObject({ ok: true, claims: { v: 2, sub: dev.keyIdB64, otid: TEST_OTID, gen: 0, env: 'production' } });
    // 服务器确实去问了苹果，问的是这笔交易、生产环境的主机
    expect(h.appStore.calls.map((c) => c.url)).toEqual([`https://api.storekit.apple.com/inApps/v1/subscriptions/${TEST_OTID}`]);
    expect(h.appStore.checkBearer(h.appStore.calls[0]!.authorization)).toMatchObject({ signatureOk: true, claims: { bid: TEST_BUNDLE_ID } });
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'active', sessionGen: 0, environment: 'Production', autoRenew: true });

    const session = { dev, otid: TEST_OTID, token: body.token };
    expect((await h.signedKeeper(session, simpleBody())).status).toBe(200);
    // 光有票、没有这把钥匙的签名：不行
    expect(await codeOf(await h.keeper(simpleBody(), body.token))).toBe('request_signature_invalid');
  });

  it('没带订阅凭据 / 凭据不是字符串 / client_data 里没有凭据摘要 → 400，不发票，也不去问苹果', async () => {
    await start();
    const dev = await newDevice();
    const post = async (subscription: unknown, withDigest = true) => {
      const cd = sessionClientData(await h.challenge(), withDigest ? h.txJws() : undefined);
      return h.postJson('/v1/session', {
        key_id: dev.keyIdB64,
        assertion: dev.assert(cd).toString('base64'),
        client_data: cd.toString('base64'),
        ...(subscription === undefined ? {} : { subscription }),
      });
    };
    for (const sub of [undefined, {}, { transaction: 7 }, { transaction: '' }, 'jws', { transaction: 'x'.repeat(40_000) }]) {
      const r = await post(sub);
      expect(r.status).toBe(400);
      expect(await codeOf(r)).toBe('invalid_request');
    }
    expect(await codeOf(await post({ transaction: h.txJws() }, false))).toBe('invalid_request');
    expect(h.appStore.calls).toHaveLength(0);
  });

  it('设备签名没有覆盖这份凭据（签的是另一份交易的摘要）→ 403 assertion_invalid', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID);
    const r = await h.openSession(dev, h.txJws(), { signedTransactionJws: h.txJws('2000000000007777') });
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('assertion_invalid');
    expect(h.appStore.calls).toHaveLength(0);
  });

  it('先过设备这一关：没登记的设备带着真凭据也换不到票，苹果一次都没被问', async () => {
    await start();
    h.appStore.active(TEST_OTID);
    const stranger = new FakeDevice(pki, TEST_APP_ID);
    expect(await codeOf(await h.openSession(stranger, h.txJws()))).toBe('device_unknown');
    const dev = await newDevice();
    h.store.setRevoked(dev.keyIdB64, true);
    expect(await codeOf(await h.openSession(dev, h.txJws()))).toBe('device_revoked');
    expect(h.appStore.calls).toHaveLength(0);
  });

  const presented: Array<[string, string, (h: Harness) => string]> = [
    ['伪造的凭据（另一个根签的）', 'subscription_invalid', () => signJws(makeStoreKitPki(), txPayload(TEST_BUNDLE_ID, TEST_OTID, Date.now()))],
    ['体被改过（到期日往后挪）', 'subscription_invalid', (h) => signJws(h.storeKit, txPayload(TEST_BUNDLE_ID, TEST_OTID, h.clock.now), { tamperPayload: txPayload(TEST_BUNDLE_ID, TEST_OTID, h.clock.now, { expiresDate: h.clock.now + 9999 * DAY }) })],
    ['App 假实现的假凭据（不是 JWS）', 'subscription_invalid', () => 'scripted.transaction.jws'],
    ['别的 App 的订阅', 'subscription_invalid', (h) => h.txJws(TEST_OTID, { bundleId: 'com.someone.else' })],
    ['别的商品', 'subscription_invalid', (h) => h.txJws(TEST_OTID, { productId: 'some.other.product' })],
    ['本地 StoreKit 配置文件的环境（Xcode）', 'subscription_invalid', (h) => h.txJws(TEST_OTID, { environment: 'Xcode' })],
    ['已撤销（带 revocationDate）', 'subscription_revoked', (h) => h.txJws(TEST_OTID, { revocationDate: h.clock.now - 1000 })],
    ['沙盒凭据（开关默认关）', 'subscription_sandbox_rejected', (h) => h.txJws(TEST_OTID, { environment: 'Sandbox' })],
  ];
  for (const [name, code, make] of presented) {
    it(`App 带来的凭据不过：${name} → 403 ${code}，不发票、不问苹果`, async () => {
      await start();
      const dev = await newDevice();
      h.appStore.active(TEST_OTID); // 就算苹果那边这笔订着，凭据本身不过也不行
      const r = await h.openSession(dev, make(h));
      expect(r.status).toBe(403);
      expect(await codeOf(r)).toBe(code);
      expect(h.appStore.calls).toHaveLength(0);
      expect(events('subscription_rejected')).toHaveLength(1);
      expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    });
  }

  it('带来的凭据已经过期：苹果说到期 → 拒；苹果说订着（凭据是旧的）→ 也拒；只有苹果说在宽限期才放行', async () => {
    await start();
    const dev = await newDevice();
    const stale = () => h.txJws(TEST_OTID, { expiresDate: h.clock.now - 1000 });
    h.appStore.set(TEST_OTID, { kind: 'status', status: 2 });
    expect(await codeOf(await h.openSession(dev, stale()))).toBe('subscription_expired');
    h.appStore.active(TEST_OTID);
    expect(await codeOf(await h.openSession(dev, stale()))).toBe('subscription_expired');
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
    h.appStore.set(TEST_OTID, { kind: 'status', status: 4, tx: { expiresDate: h.clock.now - 1000 }, renewal: { gracePeriodExpiresDate: h.clock.now + 3 * DAY } });
    const r = await h.openSession(dev, stale());
    expect(r.status).toBe(200);
    expect((await json(r)).expires_in).toBe(3600);
    // 换一份没过期的凭据（本机刷新之后）：苹果说订着 → 发票
    h.appStore.active(TEST_OTID);
    expect((await h.openSession(dev, h.txJws())).status).toBe(200);
  });

  it('凭据是真的也不够：服务器自己去问苹果，苹果的回答才算数', async () => {
    await start(MANY_HANDSHAKES);
    const dev = await newDevice();
    const ask = async () => h.openSession(dev, h.txJws());
    // 手机上那份凭据看着还订着，但苹果说……
    h.appStore.set(TEST_OTID, { kind: 'status', status: 2 });
    expect(await codeOf(await ask())).toBe('subscription_expired');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 3 });
    expect(await codeOf(await ask())).toBe('subscription_expired');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 5 });
    expect(await codeOf(await ask())).toBe('subscription_revoked');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, tx: { revocationDate: h.clock.now - 1 } });
    expect(await codeOf(await ask())).toBe('subscription_revoked');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, tx: { expiresDate: h.clock.now - 1 } });
    expect(await codeOf(await ask())).toBe('subscription_expired');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 9 });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    // 苹果那边根本没有这笔交易（404）
    h.appStore.set(TEST_OTID, { kind: 'http', status: 404 });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    // 苹果回的是别的 App / 别的商品 / 别的订阅 / 别的环境
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, top: { bundleId: 'com.someone.else' } });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, tx: { productId: 'some.other.product' } });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, entry: { originalTransactionId: '2000000000005555' } });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, top: { environment: 'Sandbox' } });
    expect(await codeOf(await ask())).toBe('subscription_invalid');
    expect(h.appStore.calls).toHaveLength(11);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined(); // 一次都没被记成「订着」
    // 最后苹果说订着：这才发票
    h.appStore.active(TEST_OTID);
    expect((await ask()).status).toBe(200);
  });

  it('苹果查询失败（连不上 / 超时 / 5xx / 限流 / 回包坏了）→ 503 subscription_check_unavailable，带 Retry-After，不发票', async () => {
    await start(MANY_HANDSHAKES);
    const dev = await newDevice();
    const failures: Array<Parameters<typeof h.appStore.set>[1]> = [
      { kind: 'throw' },
      { kind: 'hang' },
      { kind: 'http', status: 500 },
      { kind: 'http', status: 429 },
      { kind: 'http', status: 200, body: 'oops' },
      { kind: 'http', status: 200, body: `{"environment":"Production","bundleId":"${TEST_BUNDLE_ID}"}` }, // 缺 data
      { kind: 'status', status: 1, entry: { signedTransactionInfo: 42 } },
    ];
    for (const f of failures) {
      h.appStore.set(TEST_OTID, f);
      const r = await h.openSession(dev, h.txJws());
      expect(r.status).toBe(503);
      expect(r.headers.get('retry-after')).toBe('30');
      expect(await codeOf(r)).toBe('subscription_check_unavailable');
    }
    expect(events('subscription_check_failed')).toHaveLength(failures.length);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined();
  });

  it('「苹果」的回包里那份交易验不过（不是苹果签的）→ 不信，503，不发票', async () => {
    await start();
    const dev = await newDevice();
    const forged = signJws(makeStoreKitPki(), txPayload(TEST_BUNDLE_ID, TEST_OTID, h.clock.now));
    h.appStore.set(TEST_OTID, { kind: 'status', status: 1, entry: { signedTransactionInfo: forged } });
    expect(await codeOf(await h.openSession(dev, h.txJws()))).toBe('subscription_check_unavailable');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 4, entry: { signedRenewalInfo: forged } });
    expect(await codeOf(await h.openSession(dev, h.txJws()))).toBe('subscription_check_unavailable');
  });

  it('苹果不认本服务的 API 凭据（401）/ 服务器没配订阅校验 → 503 relay_misconfigured，不发票', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.set(TEST_OTID, { kind: 'http', status: 401 });
    const r = await h.openSession(dev, h.txJws());
    expect(r.status).toBe(503);
    expect(await codeOf(r)).toBe('relay_misconfigured');
    await h.close();

    await start({}, false); // 没有苹果根证书 / 没有 API 凭据
    const dev2 = await newDevice();
    const r2 = await h.openSession(dev2, h.txJws());
    expect(r2.status).toBe(503);
    expect(await codeOf(r2)).toBe('relay_misconfigured');
  });

  it('宽限期（苹果状态 4）：能用，票不会活过宽限期截止；宽限期已过 → subscription_expired', async () => {
    await start();
    const dev = await newDevice();
    const tx = { expiresDate: h.clock.now + 60_000 }; // 手机上那份还没过期
    h.appStore.set(TEST_OTID, { kind: 'status', status: 4, tx: { expiresDate: h.clock.now - DAY }, renewal: { gracePeriodExpiresDate: h.clock.now + 600_000, autoRenewStatus: 1 } });
    const r = await h.openSession(dev, h.txJws(TEST_OTID, tx));
    expect(r.status).toBe(200);
    expect((await json(r)).expires_in).toBe(600);
    expect(h.store.getSubscription(TEST_OTID)?.status).toBe('grace');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 4, renewal: { gracePeriodExpiresDate: h.clock.now - 1 } });
    expect(await codeOf(await h.openSession(dev, h.txJws(TEST_OTID, tx)))).toBe('subscription_expired');
    h.appStore.set(TEST_OTID, { kind: 'status', status: 4, renewal: null });
    expect(await codeOf(await h.openSession(dev, h.txJws(TEST_OTID, tx)))).toBe('subscription_expired');
  });
});

describe('沙盒（RULINGS F8-47）', () => {
  it('默认拒收沙盒订阅；APPSTORE_ALLOW_SANDBOX=true 才收，而且问的是苹果的沙盒主机', async () => {
    await start();
    expect(h.cfg.appStoreAllowSandbox).toBe(false);
    const dev = await newDevice();
    h.appStore.active(TEST_OTID);
    const r = await h.openSession(dev, h.txJws(TEST_OTID, { environment: 'Sandbox' }));
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_sandbox_rejected');
    expect(h.appStore.calls).toHaveLength(0);
    await h.close();

    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    const dev2 = await newDevice();
    h.appStore.active(TEST_OTID);
    const ok = await h.openSession(dev2, h.txJws(TEST_OTID, { environment: 'Sandbox' }));
    expect(ok.status).toBe(200);
    expect(h.appStore.calls.map((c) => c.url)).toEqual([`https://api.storekit-sandbox.apple.com/inApps/v1/subscriptions/${TEST_OTID}`]);
    expect(h.store.getSubscription(TEST_OTID)?.environment).toBe('Sandbox');
    // 开关开着，生产的订阅照样收、照样问生产主机
    h.appStore.active('2000000000004004');
    expect((await h.openSession(await newDevice(), h.txJws('2000000000004004'))).status).toBe(200);
    expect(h.appStore.calls[1]!.url).toContain('https://api.storekit.apple.com/');
  });

  it('关掉沙盒开关并重启之后：开关开着时发给沙盒订阅的票当场作废（不等它过期），重握手落 subscription_sandbox_rejected；生产订阅的票不受影响', async () => {
    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    const SANDBOX_OTID = '2000000000006006';
    // 送审那几天：一台设备订着沙盒订阅、一台订着正式订阅，都拿到了票、都调得通
    const sandboxDev = await newDevice();
    h.appStore.active(SANDBOX_OTID);
    const opened = await h.openSession(sandboxDev, h.txJws(SANDBOX_OTID, { environment: 'Sandbox' }));
    expect(opened.status).toBe(200);
    const sandbox: TestSession = { dev: sandboxDev, otid: SANDBOX_OTID, token: (await json(opened)).token };
    const production = await connect(TEST_OTID);
    expect((await h.signedKeeper(sandbox, simpleBody())).status).toBe(200);
    expect((await h.signedKeeper(production, simpleBody())).status).toBe(200);
    expect(h.store.getSubscription(SANDBOX_OTID)?.environment).toBe('Sandbox');

    // 过审之后：同一个库，开关改回 false，服务重启（票的签名密钥没换，票都还没过期）
    const before = h;
    h = await makeHarness({ APPSTORE_ALLOW_SANDBOX: 'false' }, { pki, store: before.store });
    try {
      expect(h.cfg.appStoreAllowSandbox).toBe(false);
      const r = await h.signedKeeper(sandbox, simpleBody());
      expect(r.status).toBe(401);
      expect(await codeOf(r)).toBe('token_invalid');
      expect(h.upstream.messageCalls()).toHaveLength(0);
      expect(events('sandbox_ticket_rejected')).toHaveLength(1);
      expect(h.logs.join('\n')).not.toContain(SANDBOX_OTID);
      // App 照 401 重握手：这回在握手那头被拒，而且苹果一次都没被问
      h.appStore.active(SANDBOX_OTID);
      const again = await h.openSession(sandboxDev, h.txJws(SANDBOX_OTID, { environment: 'Sandbox' }));
      expect(again.status).toBe(403);
      expect(await codeOf(again)).toBe('subscription_sandbox_rejected');
      expect(h.appStore.calls).toHaveLength(0);
      // 正式订阅的那张票照常能用
      expect((await h.signedKeeper(production, simpleBody())).status).toBe(200);
      expect(h.upstream.messageCalls()).toHaveLength(1);
      // 再把开关打开重启（下一次送审）：那张还没过期的沙盒票又认了——作废的是「开关关着」这件事，不是把票烧掉
      const reopened = await makeHarness({ APPSTORE_ALLOW_SANDBOX: 'true' }, { pki, store: before.store });
      expect((await reopened.signedKeeper(sandbox, simpleBody())).status).toBe(200);
      await reopened.close();
    } finally {
      await before.close(); // 库是它的，最后由它关
    }
  });

  it('开着沙盒开关，本地 StoreKit 配置文件（Xcode 环境）的交易照样不收', async () => {
    await start({ APPSTORE_ALLOW_SANDBOX: 'true' });
    const dev = await newDevice();
    expect(await codeOf(await h.openSession(dev, h.txJws(TEST_OTID, { environment: 'Xcode' })))).toBe('subscription_invalid');
  });
});

describe('票绑设备、绑订阅、短有效期（第 4 层）', () => {
  it('票不会活过订阅：离到期不足一小时，票就只到到期那一刻', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID, { expiresDate: h.clock.now + 90_000 });
    const body = await json(await h.openSession(dev, h.txJws()));
    expect(body.expires_in).toBe(90);
    const session = { dev, otid: TEST_OTID, token: body.token };
    expect((await h.signedKeeper(session, simpleBody())).status).toBe(200);
    h.clock.now += 91_000;
    expect(await codeOf(await h.signedKeeper(session, simpleBody()))).toBe('token_expired');
  });

  it('SESSION_TTL_SECONDS 管着票的时长（这里 120 秒）', async () => {
    await start({ SESSION_TTL_SECONDS: '120' });
    const s = await connect();
    h.clock.now += 119_000;
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    h.clock.now += 2_000;
    expect(await codeOf(await h.signedKeeper(s, simpleBody()))).toBe('token_expired');
  });

  it('A 的票给 B 用不了：B 是另一台登记过的设备、订着另一笔订阅，拿 A 的票自己签名 → 拒绝', async () => {
    await start();
    const a = await connect(TEST_OTID);
    const b = await connect('2000000000002002');
    const r = await h.signedKeeper({ ...b, token: a.token }, simpleBody());
    expect(r.status).toBe(401);
    expect(await codeOf(r)).toBe('request_signature_invalid');
    expect(h.upstream.messageCalls()).toHaveLength(0);
    // 各用各的没问题
    expect((await h.signedKeeper(a, simpleBody())).status).toBe(200);
    expect((await h.signedKeeper(b, simpleBody())).status).toBe(200);
  });

  it('问苹果的路上订阅被收紧（退款通知抢先到了）：这次不发票', async () => {
    await start();
    const dev = await newDevice();
    h.appStore.active(TEST_OTID);
    h.appStore.beforeAnswer = () => h.store.tightenSubscription(TEST_OTID, 'Production', 'revoked', h.clock.now, 'REFUND');
    const r = await h.openSession(dev, h.txJws());
    expect(r.status).toBe(503);
    expect(await codeOf(r)).toBe('subscription_check_unavailable');
    expect(r.headers.get('retry-after')).toBe('1');
    // 苹果那一刻的「订着」没有盖掉刚到的「已撤销」
    expect(h.store.getSubscription(TEST_OTID)).toMatchObject({ status: 'revoked', sessionGen: 1 });
  });
});

describe('限量封顶（第 5 层）', () => {
  // 第三轮 RS2 改了口径（RULINGS F9-52）：「在用」不再是「手里有没过期的票」，而是「最近一天里换过票」——名额占到换票那一刻 + 24 小时。
  // 窗口的其余正反例在 subscription-caps.test.ts。
  it('每笔订阅同时在用的设备数：默认 3 台、按一天算，第 4 台被拒（429 subscription_device_limit，带 Retry-After）；名额满一天让出后才进得来', async () => {
    await start();
    expect(h.cfg.subscriptionMaxDevices).toBe(3);
    expect(h.cfg.subscriptionDeviceWindowSeconds).toBe(86_400);
    const first = await connect();
    h.clock.now += 600_000; // 后两台晚 10 分钟来
    await connect();
    await connect();
    h.appStore.calls.length = 0;
    expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(3);
    const fourth = await newDevice();
    const r = await h.openSession(fourth, h.txJws());
    expect(r.status).toBe(429);
    const body = await json(r);
    expect(body.error.code).toBe('subscription_device_limit');
    expect(body.error.limit).toBe(3);
    expect(body.error.retry_after).toBe(85_800); // 最早那台的名额还有 24 小时 − 10 分钟才让出
    expect(r.headers.get('retry-after')).toBe('85800');
    // 一小时后三张票都过期了，名额还占着（以前这时第 4 台就进来了）
    h.clock.now += 3_001_000;
    expect(await codeOf(await h.openSession(fourth, h.txJws()))).toBe('subscription_device_limit');
    // 最早那台满一天：名额空出一个，第 4 台进得来
    h.clock.now += 82_800_000;
    expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(2);
    expect((await h.openSession(fourth, h.txJws())).status).toBe(200);
    expect(h.store.activeDeviceCount(TEST_OTID, h.clock.now)).toBe(3);
    // 这下轮到第一台进不来（它的名额让出后被别人占了）；还占着名额的设备续票不受限
    const back = await h.openSession(first.dev, h.txJws());
    expect(await codeOf(back)).toBe('subscription_device_limit');
    expect(back.headers.get('retry-after')).toBe('599');
    expect((await h.openSession(fourth, h.txJws())).status).toBe(200);
  });

  it('设备数按订阅各算各的；SUBSCRIPTION_MAX_DEVICES 可配', async () => {
    await start({ SUBSCRIPTION_MAX_DEVICES: '1' });
    await connect(TEST_OTID);
    await connect('2000000000002002'); // 另一笔订阅有自己的名额
    h.appStore.active(TEST_OTID);
    expect(await codeOf(await h.openSession(await newDevice(), h.txJws()))).toBe('subscription_device_limit');
  });

  it('每笔订阅每天的请求数：几台设备合在一起算，到顶回 429 subscription_quota_exceeded；UTC 第二天清零', async () => {
    await start({ SUBSCRIPTION_DAILY_REQUESTS: '3', DEVICE_DAILY_REQUESTS: '1000' });
    const a = await connect();
    const b = await connect();
    expect((await h.signedKeeper(a, simpleBody())).status).toBe(200);
    expect((await h.signedKeeper(b, simpleBody())).status).toBe(200);
    expect((await h.signedKeeper(a, simpleBody())).status).toBe(200);
    const r = await h.signedKeeper(b, simpleBody());
    expect(r.status).toBe(429);
    expect(await codeOf(r)).toBe('subscription_quota_exceeded');
    expect(Number(r.headers.get('retry-after'))).toBeGreaterThan(0);
    expect(h.upstream.messageCalls()).toHaveLength(3);
    expect(h.store.getSubscriptionUsage(TEST_OTID, utcDay(h.clock.now)).requests).toBe(3);
    // 另一笔订阅不受牵连
    const other = await connect('2000000000002002');
    expect((await h.signedKeeper(other, simpleBody())).status).toBe(200);
    // 第二天
    h.clock.now += DAY;
    const again = await connect();
    expect((await h.signedKeeper(again, simpleBody())).status).toBe(200);
  });

  it('每笔订阅每天的 token 数：到顶同样停（默认与每台设备的日额度同一个数）', async () => {
    await start({ SUBSCRIPTION_DAILY_TOKENS: '1000' });
    expect((await makeDefaults()).subscriptionDailyRequests).toBe(1000);
    const a = await connect();
    const b = await connect();
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 900, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 200 } }),
    });
    expect((await h.signedKeeper(a, simpleBody())).status).toBe(200);
    expect(h.store.getSubscriptionUsage(TEST_OTID, utcDay(h.clock.now)).tokens).toBe(1100);
    // 换一台设备（它自己的设备额度还是满的）也被这笔订阅的总量挡住
    expect(await codeOf(await h.signedKeeper(b, simpleBody()))).toBe('subscription_quota_exceeded');
  });

  it('全局日预算在新流程里照旧管用：到线后，票和签名都对的请求也回 503 budget_exhausted', async () => {
    await start({ GLOBAL_DAILY_BUDGET_USD: '0.001' });
    const s = await connect();
    h.upstream.enqueue({
      kind: 'message',
      message: textMessage('好', { usage: { input_tokens: 5000, cache_creation_input_tokens: 0, cache_read_input_tokens: 0, output_tokens: 1000 } }),
    });
    expect((await h.signedKeeper(s, simpleBody())).status).toBe(200);
    const r = await h.signedKeeper(s, simpleBody());
    expect(r.status).toBe(503);
    expect(await codeOf(r)).toBe('budget_exhausted');
    expect(h.upstream.messageCalls()).toHaveLength(1);
  });

  it('被前面任何一层拒掉的请求不占订阅的用量', async () => {
    await start();
    const s = await connect();
    await h.keeper(simpleBody(), s.token); // 没签名
    await h.signedKeeper(s, '{bad json');
    expect(h.store.getSubscriptionUsage(TEST_OTID, utcDay(h.clock.now)).requests).toBe(0);
  });
});

async function makeDefaults() {
  const { loadConfig } = await import('../src/config.js');
  return loadConfig({ ANTHROPIC_API_KEY: 'fake-test-key-NOT-A-REAL-KEY-0000', APP_ID: TEST_APP_ID, SESSION_SECRET: TEST_SECRET });
}

describe('商品编号', () => {
  it('默认就是用户定的那一个（RULINGS F8-33）', async () => {
    await start();
    const c = await makeDefaults();
    expect(c.appStoreProductId).toBe('mingzhouli.paylog.personal.finance.monthly');
    expect(TEST_PRODUCT_ID).toBe(c.appStoreProductId);
    expect(c.bundleId).toBe(TEST_BUNDLE_ID);
  });
});

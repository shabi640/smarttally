// 上架前改动二：苹果说「可以再试」的 404 要重试。
// 苹果 App Store Server API 有两种「暂时找不到、可以再试」的 404：errorCode 4040002（AccountNotFoundRetryableError）与 4040004（AppNotFoundRetryableError）
// （《Error codes》页 "Errors to retry" 一组，errorMessage 分别是 "Account not found. Please try again." 与 "App not found. Please try again."；
//  出处网址见 src/appstore/serverApi.ts 文件头，2026-11-17 读的）。它们与「这笔交易不存在」（4040010 等）不同：前者再问一次可能就有了。
// 规矩：只对这两个码的 404 重试，间隔 1000、2000 毫秒（最多再试 2 次，一共最多 3 次）；整个调用（所有尝试 + 中间的等待）共用一个时限；
// 重试完还是这样 → 503 subscription_check_unavailable（App 当「现在连不上、再试一次」），不是 403 subscription_invalid。
// 其余状态码（400 / 401 / 403 / 429 / 5xx / 别的）的归类不变、也不重试。
// 假苹果、假证书链、假签名，不连外网；等待函数默认是「立即返回、只记账」的假货，只有第 20 条用真的定时器。
import { afterEach, beforeAll, describe, expect, it } from 'vitest';
import { AppStoreApiError } from '../../src/appstore/serverApi.js';
import { FakeAppStore, makeStoreKitPki, retryable404 } from '../helpers/appstore.js';
import { FakeDevice, makePki, type TestPki } from '../helpers/device.js';
import { makeHarness, TEST_APP_ID, TEST_BUNDLE_ID, TEST_OTID, type Harness } from '../helpers/harness.js';

let pki: TestPki;
beforeAll(() => {
  pki = makePki();
});
let h: Harness;
afterEach(async () => {
  await h?.close();
  h = undefined as unknown as Harness;
});
const MANY_HANDSHAKES = { SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE: '600', SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION: '600' };
const start = async (env: Record<string, string> = {}) => {
  h = await makeHarness({ ...MANY_HANDSHAKES, ...env }, { pki });
};
const json = async (r: Response) => (await r.json()) as any;
const codeOf = async (r: Response) => (await json(r)).error?.code;
const events = (name: string) => h.logs.map((l) => JSON.parse(l)).filter((l) => l.event === name);
const newDevice = async () => {
  const dev = new FakeDevice(pki, TEST_APP_ID);
  expect((await h.register(dev)).status).toBe(201);
  return dev;
};
/** 一台已登记的设备拿凭据换票（苹果那头怎么答，由测试事先排好）。 */
const openSession = async (dev?: FakeDevice) => h.openSession(dev ?? (await newDevice()), h.txJws());

describe('苹果说「可以再试」的 404：重试', () => {
  it('先回一次 404 / 4040002、再订着 → 换票 200；苹果被问 2 次，等待要求的是 1000 毫秒', async () => {
    await start();
    h.appStore.queue(TEST_OTID, retryable404(4040002));
    h.appStore.active(TEST_OTID);
    const r = await openSession();
    expect(r.status).toBe(200);
    expect(h.appStore.calls).toHaveLength(2);
    expect(h.appStore.sleeps).toEqual([1000]);
    expect(h.store.getSubscription(TEST_OTID)?.status).toBe('active');
    expect(events('subscription_check_failed')).toHaveLength(0);
  });

  it('先回两次 404 / 4040004、再订着 → 200；问 3 次，等待 1000、2000 毫秒', async () => {
    await start();
    h.appStore.queue(TEST_OTID, retryable404(4040004), retryable404(4040004));
    h.appStore.active(TEST_OTID);
    expect((await openSession()).status).toBe(200);
    expect(h.appStore.calls).toHaveLength(3);
    expect(h.appStore.sleeps).toEqual([1000, 2000]);
  });

  it('一直 404 / 4040002 → 503 subscription_check_unavailable + Retry-After 30，问 3 次；日志记 subscription_check_failed、不记 subscription_rejected；error.code 不是 subscription_invalid', async () => {
    await start();
    h.appStore.set(TEST_OTID, retryable404(4040002));
    const r = await openSession();
    expect(r.status).toBe(503);
    expect(r.headers.get('retry-after')).toBe('30');
    const code = await codeOf(r);
    expect(code).toBe('subscription_check_unavailable');
    expect(code).not.toBe('subscription_invalid');
    expect(h.appStore.calls).toHaveLength(3);
    expect(h.appStore.sleeps).toEqual([1000, 2000]);
    expect(events('subscription_check_failed')).toHaveLength(1);
    expect(events('subscription_rejected')).toHaveLength(0);
    expect(h.store.getSubscription(TEST_OTID)).toBeUndefined(); // 没有放行、也没记成订着
  });

  it('404 / 4040010（查不到这笔交易）→ 403 subscription_invalid，只问 1 次，不重试', async () => {
    await start();
    // 假苹果默认就是这个回答；这里显式写出来
    h.appStore.set(TEST_OTID, { kind: 'http', status: 404, body: '{"errorCode":4040010,"errorMessage":"Transaction id not found."}' });
    const r = await openSession();
    expect(r.status).toBe(403);
    expect(await codeOf(r)).toBe('subscription_invalid');
    expect(h.appStore.calls).toHaveLength(1);
    expect(h.appStore.sleeps).toEqual([]);
    expect(events('subscription_rejected')).toHaveLength(1);
  });

  it('404 的回包不是 JSON / 没有 errorCode / errorCode 是字符串、小数、别的数 / 不是对象 → 照旧 subscription_invalid，各只问 1 次', async () => {
    await start();
    const dev = await newDevice();
    const bodies = [
      'oops',
      '',
      '{}',
      '{"errorMessage":"you can try again"}',
      '{"errorCode":"4040002"}',
      '{"errorCode":4040002.5}',
      '{"errorCode":4040003}',
      '{"errorCode":null}',
      '[4040002]',
      '[{"errorCode":4040002}]',
      'null',
      '4040002',
    ];
    for (const body of bodies) {
      h.appStore.set(TEST_OTID, { kind: 'http', status: 404, body });
      const asked = h.appStore.calls.length;
      const r = await openSession(dev);
      expect(r.status, `body=${body}`).toBe(403);
      expect(await codeOf(r), `body=${body}`).toBe('subscription_invalid');
      expect(h.appStore.calls.length - asked, `body=${body}`).toBe(1);
    }
    expect(h.appStore.sleeps).toEqual([]);
  });

  it('400、401、429、500 的归类与现在一样，各只问 1 次；回包里写着「可以再试」的 4040002 也不例外（只有 404 才重试）', async () => {
    await start();
    const dev = await newDevice();
    const retryBody = JSON.stringify({ errorCode: 4040002, errorMessage: 'x' });
    const table: Array<[number, string | undefined, number, string]> = [
      [400, undefined, 403, 'subscription_invalid'],
      [400, retryBody, 403, 'subscription_invalid'],
      [401, undefined, 503, 'relay_misconfigured'],
      [401, retryBody, 503, 'relay_misconfigured'],
      [403, undefined, 503, 'relay_misconfigured'],
      [429, undefined, 503, 'subscription_check_unavailable'],
      [429, retryBody, 503, 'subscription_check_unavailable'],
      [500, undefined, 503, 'subscription_check_unavailable'],
      [500, retryBody, 503, 'subscription_check_unavailable'],
      [503, undefined, 503, 'subscription_check_unavailable'],
    ];
    for (const [status, body, expectStatus, expectCode] of table) {
      h.appStore.set(TEST_OTID, { kind: 'http', status, ...(body !== undefined ? { body } : {}) });
      const asked = h.appStore.calls.length;
      const r = await openSession(dev);
      const label = `${status}${body ? ' + 4040002 回包' : ''}`;
      expect(r.status, label).toBe(expectStatus);
      expect(await codeOf(r), label).toBe(expectCode);
      expect(h.appStore.calls.length - asked, label).toBe(1);
    }
    expect(h.appStore.sleeps).toEqual([]);
  });
});

describe('客户端本身（直接调 AppStoreServerApi）', () => {
  const NOW = 1_800_000_000_000;
  const kindOf = async (p: Promise<unknown>) => {
    try {
      await p;
    } catch (e) {
      if (e instanceof AppStoreApiError) return e.kind;
      throw e;
    }
    return 'ok';
  };

  it('时限是整个调用共用的：用真的等待函数、timeoutMs 取 1000，第一次回可重试 404 之后，在时限内抛 not_found_retryable（不会一等 1000 + 2000）；第一次就挂住不回 → 照旧 unreachable', async () => {
    const apple = new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => NOW);
    apple.set(TEST_OTID, retryable404());
    let started = Date.now();
    expect(await kindOf(apple.api(1_000, { sleep: 'real' }).subscriptionStatuses('Production', TEST_OTID))).toBe('not_found_retryable');
    expect(Date.now() - started).toBeLessThan(1_500);
    expect(apple.calls).toHaveLength(1); // 第一次的 1000 毫秒等待被时限打断，没有第二次尝试

    apple.set(TEST_OTID, { kind: 'hang' });
    started = Date.now();
    expect(await kindOf(apple.api(1_000, { sleep: 'real' }).subscriptionStatuses('Production', TEST_OTID))).toBe('unreachable');
    expect(Date.now() - started).toBeLessThan(1_500);
  });

  it('等待能被时限打断：timeoutMs 1500，第一次等满 1000 毫秒、第二次尝试又是可重试 404，随后那 2000 毫秒的等待在时限（1500）到点时被打断', async () => {
    const apple = new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => NOW);
    apple.set(TEST_OTID, retryable404());
    const started = Date.now();
    expect(await kindOf(apple.api(1_500, { sleep: 'real' }).subscriptionStatuses('Production', TEST_OTID))).toBe('not_found_retryable');
    const took = Date.now() - started;
    expect(took).toBeGreaterThanOrEqual(1_400);
    expect(took).toBeLessThan(2_000);
    expect(apple.calls).toHaveLength(2);
  });

  it('见过可重试的 404 之后，重试的那一问挂住、时限到了 → not_found_retryable（不是 unreachable）', async () => {
    const apple = new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => NOW);
    apple.queue(TEST_OTID, retryable404(), { kind: 'hang' });
    const started = Date.now();
    expect(await kindOf(apple.api(1_000).subscriptionStatuses('Production', TEST_OTID))).toBe('not_found_retryable');
    expect(Date.now() - started).toBeLessThan(1_500);
    expect(apple.calls).toHaveLength(2);
  });

  it('可重试的 404 之后，苹果又回了别的：照那个回答归类（例如 500 → server），不再接着重试', async () => {
    const apple = new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => NOW);
    apple.queue(TEST_OTID, retryable404(), { kind: 'http', status: 500 });
    expect(await kindOf(apple.api().subscriptionStatuses('Production', TEST_OTID))).toBe('server');
    expect(apple.calls).toHaveLength(2);
    apple.queue(TEST_OTID, retryable404(), { kind: 'http', status: 404, body: '{"errorCode":4040010}' });
    expect(await kindOf(apple.api().subscriptionStatuses('Production', TEST_OTID))).toBe('not_found');
    expect(apple.calls).toHaveLength(4);
  });

  it('每次尝试给苹果的令牌都是现签的：三次尝试的令牌签名都对、iat 随时钟走（不是第一份重复发）', async () => {
    let now = NOW;
    const apple = new FakeAppStore(makeStoreKitPki(NOW), TEST_BUNDLE_ID, () => now);
    apple.set(TEST_OTID, retryable404());
    // 等待函数让假钟走过要等的毫秒数（模拟真的等了）
    const clockedSleep = async (ms: number) => {
      apple.sleeps.push(ms);
      now += ms;
    };
    expect(await kindOf(apple.api(10_000, { sleep: clockedSleep }).subscriptionStatuses('Production', TEST_OTID))).toBe('not_found_retryable');
    expect(apple.calls).toHaveLength(3);
    expect(apple.sleeps).toEqual([1000, 2000]);
    const checked = apple.calls.map((c) => apple.checkBearer(c.authorization));
    for (const c of checked) {
      expect(c.signatureOk).toBe(true);
      expect(c.header).toEqual({ alg: 'ES256', kid: apple.keyId, typ: 'JWT' });
    }
    expect(checked.map((c) => c.claims.iat)).toEqual([NOW / 1000, NOW / 1000 + 1, NOW / 1000 + 3]);
    expect(checked.map((c) => c.claims.exp)).toEqual([NOW / 1000 + 300, NOW / 1000 + 301, NOW / 1000 + 303]);
  });
});

// 测试台：一个假上游 + 一个内存 SQLite + 收集日志的 logger + 真实的 relay app（Hono，进程内调用）。
// 订阅那一侧：现造的假「苹果」证书链与假的 App Store Server API（见 appstore.ts），不连外网、没有任何真凭据。

import type { X509Certificate } from 'node:crypto';
import { createApp } from '../../src/app.js';
import { loadConfig, type Config } from '../../src/config.js';
import { createLogger } from '../../src/log.js';
import { Store } from '../../src/store.js';
import { createAnthropicClient } from '../../src/keeper/upstream.js';
import { createQwenClient } from '../../src/keeper/upstream-qwen.js';
import { signSession } from '../../src/auth/token.js';
import { FAKE_API_KEY, FAKE_QWEN_KEY, startFakeUpstream, type FakeUpstream } from './fakeUpstream.js';
import { FakeAppStore, makeStoreKitPki, signJws, txPayload, type StoreKitPki, type StoreKitPkiOptions, type TxOverrides } from './appstore.js';
import { FakeDevice, makePki, sessionClientData, type TestPki } from './device.js';

export const TEST_APP_ID = 'ABCDE12345.com.example.relaytest';
export const TEST_BUNDLE_ID = 'com.example.relaytest';
export const TEST_SECRET = 'test-session-secret-0123456789-abcdefghijklmnop';
export const BYPASS = 'dev-bypass-token-for-tests-only-0123456789';
/** 假的原始交易号。 */
export const TEST_OTID = '2000000000001001';

/** 一台登记好、拿着票的设备。 */
export interface TestSession {
  dev: FakeDevice;
  token: string;
  otid: string;
}

export interface Harness {
  cfg: Config;
  store: Store;
  upstream: FakeUpstream;
  /** 假的千问上游（独立的假 key）：只在 env 里 QWEN_ENABLED=true 时才起，否则 undefined。 */
  qwenUpstream: FakeUpstream | undefined;
  logs: string[];
  clock: { now: number };
  /** 假的苹果：证书链与 App Store Server API。 */
  storeKit: StoreKitPki;
  appStore: FakeAppStore;
  /** 假的 App Attest 证书链（`opts.rootCa` 没给时自己造一套并注入服务）。 */
  attestPki: TestPki;
  sweep: () => void;
  /** 服务的 fetch 入口：给测试自己起一个真的 HTTP 服务用（例如只听 127.0.0.1，所有请求都来自同一个地址）。 */
  fetch: ReturnType<typeof createApp>['app']['fetch'];
  request: (path: string, init?: RequestInit) => Promise<Response>;
  postJson: (path: string, body: unknown, headers?: Record<string, string>) => Promise<Response>;
  /** 用开发旁路（默认）或给定的票发掌柜请求——**不带逐请求签名**。 */
  keeper: (body: unknown, token?: string, headers?: Record<string, string>) => Promise<Response>;
  /** 带逐请求签名发掌柜请求（真设备的走法）。 */
  signedKeeper: (session: TestSession, body: unknown, headers?: Record<string, string>) => Promise<Response>;
  sessionTokenFor: (keyId: string, opts?: { ttl?: number; nowSec?: number; otid?: string; gen?: number; up?: 'qwen' }) => string;
  addDevice: (keyId: string) => void;
  /** 不走 HTTP，直接在库里登记一台设备、记一笔订着的订阅、签一张票（测掌柜端点用）。 */
  enroll: (opts?: { dev?: FakeDevice; otid?: string; ttl?: number; up?: 'qwen' }) => TestSession;
  /** 一份（假）苹果签名的交易 JWS。 */
  txJws: (otid?: string, overrides?: TxOverrides) => string;
  challenge: () => Promise<string>;
  /** 走 HTTP 登记一台设备（attestation）。`nowMs` 给了，设备证明里的证书有效期就按那个时刻造（测试把假钟拨得很远时用）。 */
  register: (dev: FakeDevice, nowMs?: number) => Promise<Response>;
  /** 走 HTTP 换会话票：领挑战 → 设备签名（绑着交易 JWS 的摘要）→ POST /v1/session。 */
  openSession: (dev: FakeDevice, transactionJws: string, o?: { signedTransactionJws?: string }) => Promise<Response>;
  close: () => Promise<void>;
}

export async function makeHarness(
  env: Record<string, string | undefined> = {},
  // store：接着用另一台测试台的库（模拟「改了配置、重启服务」——库还在，配置换了）。给了它，这台测试台关的时候不关库。
  // storeKit：假苹果证书链的选项（例如把叶证书的有效期拉长——测试把假钟拨过一两百天时，默认的 30 天叶证书会过期）。
  opts: { rootCa?: X509Certificate; pki?: TestPki; subscriptions?: boolean; store?: Store; storeKit?: StoreKitPkiOptions } = {},
): Promise<Harness> {
  const upstream = await startFakeUpstream();
  // 开千问（QWEN_ENABLED=true）时另起一个假上游（独立的假 key），并把千问的 key / 地址 / 汇率填成测试值（env 里写了的照写的）；没开就什么都不起、不建千问客户端。
  const qwenOn = ['1', 'true', 'yes', 'on'].includes((env.QWEN_ENABLED ?? '').toLowerCase());
  const qwenUpstream = qwenOn ? await startFakeUpstream({ apiKey: FAKE_QWEN_KEY }) : undefined;
  const cfg = loadConfig({
    ANTHROPIC_API_KEY: FAKE_API_KEY,
    APP_ID: TEST_APP_ID,
    SESSION_SECRET: TEST_SECRET,
    UPSTREAM_BASE_URL: upstream.url,
    UPSTREAM_MAX_RETRIES: '0',
    DATABASE_PATH: ':memory:',
    ...(qwenUpstream ? { QWEN_API_KEY: FAKE_QWEN_KEY, QWEN_BASE_URL: qwenUpstream.url, CNY_PER_USD: '7' } : {}),
    // 开发旁路只在非生产配置下存在：用旁路的测试默认把服务配成「只收开发设备」。
    ...(env.DEV_BYPASS_TOKEN !== undefined && env.APP_ATTEST_ENV === undefined ? { APP_ATTEST_ENV: 'development' } : {}),
    ...env,
  });
  const store = opts.store ?? new Store(':memory:');
  const logs: string[] = [];
  const clock = { now: Date.now() };
  const now = () => clock.now;
  const attestPki = opts.pki ?? makePki(clock.now);
  const storeKit = makeStoreKitPki(clock.now, opts.storeKit);
  const appStore = new FakeAppStore(storeKit, TEST_BUNDLE_ID, now);
  const expectations = { bundleId: cfg.bundleId, productId: cfg.appStoreProductId, allowSandbox: cfg.appStoreAllowSandbox };
  const { app, sweep } = createApp({
    cfg,
    store,
    logger: createLogger((l) => logs.push(l)),
    anthropic: createAnthropicClient(cfg),
    qwen: qwenUpstream ? createQwenClient(cfg) : undefined,
    rootCa: opts.rootCa ?? (opts.pki ? opts.pki.rootCert : undefined),
    subscriptions:
      opts.subscriptions === false ? undefined : appStore.verifier(expectations, undefined, { hostSet: cfg.appStoreApiLegacyHosts ? 'legacy' : 'current' }),
    appStoreRootCa: opts.subscriptions === false ? undefined : storeKit.rootCert,
    now,
  });
  const request = async (path: string, init?: RequestInit) => app.request(`http://relay.test${path}`, init);
  const postJson = (path: string, body: unknown, headers: Record<string, string> = {}) =>
    request(path, {
      method: 'POST',
      headers: { 'content-type': 'application/json', ...headers },
      body: typeof body === 'string' ? body : JSON.stringify(body),
    });
  const sessionTokenFor: Harness['sessionTokenFor'] = (keyId, o = {}) => {
    const nowSec = o.nowSec ?? Math.floor(clock.now / 1000);
    const otid = o.otid ?? TEST_OTID;
    return signSession(
      cfg.sessionSecret,
      { sub: keyId, env: 'production', otid, gen: o.gen ?? store.getSubscriptionGen(otid), ...(o.up ? { up: o.up } : {}) },
      nowSec,
      nowSec + (o.ttl ?? 3600),
    ).token;
  };
  const txJws: Harness['txJws'] = (otid = TEST_OTID, overrides = {}) => signJws(storeKit, txPayload(TEST_BUNDLE_ID, otid, clock.now, overrides));
  const challenge = async () => ((await (await request('/v1/attest/challenge', { method: 'POST' })).json()) as { challenge: string }).challenge;
  return {
    cfg,
    store,
    upstream,
    qwenUpstream,
    logs,
    clock,
    storeKit,
    appStore,
    attestPki,
    sweep,
    fetch: app.fetch,
    request,
    postJson,
    keeper: (body, token = BYPASS, headers = {}) => postJson('/v1/keeper/messages', body, { authorization: `Bearer ${token}`, ...headers }),
    signedKeeper: (session, body, headers = {}) => {
      const raw = typeof body === 'string' ? body : JSON.stringify(body);
      return postJson('/v1/keeper/messages', raw, {
        authorization: `Bearer ${session.token}`,
        ...session.dev.signRequest(raw, session.token, clock.now),
        ...headers,
      });
    },
    sessionTokenFor,
    addDevice: (keyId) => {
      store.insertDevice(keyId, Buffer.from('not-a-real-key'), 'production', clock.now);
    },
    enroll: (o = {}) => {
      const dev = o.dev ?? new FakeDevice(attestPki, TEST_APP_ID);
      const otid = o.otid ?? TEST_OTID;
      store.insertDevice(dev.keyIdB64, dev.publicKeySpkiDer, 'production', clock.now);
      // 这一期的起止照 txPayload 的默认值（5 天前开始、25 天后到期）。
      store.recordSubscriptionCheck(otid, 'Production', 'active', clock.now + 25 * 86_400_000, true, clock.now, {
        startMs: clock.now - 5 * 86_400_000,
        endMs: clock.now + 25 * 86_400_000,
      });
      return { dev, otid, token: sessionTokenFor(dev.keyIdB64, { otid, ...(o.ttl !== undefined ? { ttl: o.ttl } : {}), ...(o.up ? { up: o.up } : {}) }) };
    },
    txJws,
    challenge,
    register: async (dev, nowMs) => {
      const ch = await challenge();
      return postJson('/v1/attest/register', { key_id: dev.keyIdB64, attestation: dev.attest(ch, {}, nowMs).toString('base64'), challenge: ch });
    },
    openSession: async (dev, transactionJws, o = {}) => {
      const clientData = sessionClientData(await challenge(), o.signedTransactionJws ?? transactionJws);
      return postJson('/v1/session', {
        key_id: dev.keyIdB64,
        assertion: dev.assert(clientData).toString('base64'),
        client_data: clientData.toString('base64'),
        subscription: { transaction: transactionJws },
      });
    },
    close: async () => {
      if (!opts.store) store.close();
      await upstream.close();
      await qwenUpstream?.close();
    },
  };
}

export const simpleBody = (route: 'extract' | 'tools' = 'extract', request: Record<string, unknown> = {}) => ({
  route,
  request: { messages: [{ role: 'user', content: '星巴克 32' }], ...request },
});

// 合成的「苹果」：测试里现造的假根证书、假中间证书、假叶证书，假的 App Store Server API，假的 API 私钥。
// ⚠️ 这里的一切都是测试用的假货——证书与密钥每次运行现生成、只在内存里，名字里写着 TEST ONLY；
// 没有任何真的苹果证书、真的 App Store Connect 凭据。不连外网：假 API 是进程内的一个函数。

import { X509Certificate, generateKeyPairSync, sign, verify, type KeyObject } from 'node:crypto';
import { OID_APPLE_JWS_LEAF, OID_APPLE_WWDR_INTERMEDIATE } from '../../src/appstore/jws.js';
import { AppStoreServerApi, type FetchLike } from '../../src/appstore/serverApi.js';
import { SubscriptionVerifier, type SubscriptionExpectations } from '../../src/appstore/subscription.js';
import { extension, makeCert } from './der.js';

const DAY = 86_400_000;
const NULL_DER = Buffer.from([0x05, 0x00]);

export const TEST_PRODUCT_ID = 'mingzhouli.paylog.personal.finance.monthly';

export interface StoreKitPkiOptions {
  leafMarker?: boolean; // 叶证书带不带苹果的标记扩展（默认带）
  intermediateMarker?: boolean;
  leafNotAfter?: Date;
  leafCurve?: 'prime256v1' | 'secp384r1';
}

export interface StoreKitPki {
  rootCert: X509Certificate;
  rootDer: Buffer;
  intermediateDer: Buffer;
  leafDer: Buffer;
  leafKey: KeyObject;
}

/** 造一套「根 ← 中间 ← 叶」（形状照苹果给 StoreKit JWS 签名的那条链；全是假的）。 */
export function makeStoreKitPki(now = Date.now(), o: StoreKitPkiOptions = {}): StoreKitPki {
  const root = generateKeyPairSync('ec', { namedCurve: 'secp384r1' });
  const inter = generateKeyPairSync('ec', { namedCurve: 'secp384r1' });
  const leaf = generateKeyPairSync('ec', { namedCurve: o.leafCurve ?? 'prime256v1' });
  const rootDer = makeCert({
    serial: 11,
    subjectCN: 'TEST ONLY Fake Root CA G3 (not Apple)',
    issuerCN: 'TEST ONLY Fake Root CA G3 (not Apple)',
    publicKey: root.publicKey,
    signerKey: root.privateKey,
    hash: 'sha384',
    isCA: true,
    notBefore: new Date(now - 365 * DAY),
    notAfter: new Date(now + 3650 * DAY),
  });
  const intermediateDer = makeCert({
    serial: 12,
    subjectCN: 'TEST ONLY Fake WWDR CA (not Apple)',
    issuerCN: 'TEST ONLY Fake Root CA G3 (not Apple)',
    publicKey: inter.publicKey,
    signerKey: root.privateKey,
    hash: 'sha384',
    isCA: true,
    notBefore: new Date(now - 30 * DAY),
    notAfter: new Date(now + 365 * DAY),
    extraExtensions: o.intermediateMarker === false ? [] : [extension(OID_APPLE_WWDR_INTERMEDIATE, NULL_DER)],
  });
  const leafDer = makeCert({
    serial: 13,
    subjectCN: 'TEST ONLY Fake StoreKit Signing (not Apple)',
    issuerCN: 'TEST ONLY Fake WWDR CA (not Apple)',
    publicKey: leaf.publicKey,
    signerKey: inter.privateKey,
    hash: 'sha384',
    isCA: false,
    notBefore: new Date(now - DAY),
    notAfter: o.leafNotAfter ?? new Date(now + 30 * DAY),
    extraExtensions: o.leafMarker === false ? [] : [extension(OID_APPLE_JWS_LEAF, NULL_DER)],
  });
  return { rootCert: new X509Certificate(rootDer), rootDer, intermediateDer, leafDer, leafKey: leaf.privateKey };
}

export interface JwsOptions {
  alg?: string;
  x5c?: Buffer[]; // 换一条证书链
  signWith?: KeyObject; // 换一把私钥签
  tamperPayload?: Record<string, unknown>; // 签完之后把体换掉
}

const b64url = (v: Buffer | string) => Buffer.from(v).toString('base64url');

/** 用假链签一份紧凑 JWS（ES256，签名是 R‖S）。 */
export function signJws(pki: StoreKitPki, payload: Record<string, unknown>, o: JwsOptions = {}): string {
  const x5c = (o.x5c ?? [pki.leafDer, pki.intermediateDer, pki.rootDer]).map((d) => d.toString('base64'));
  const h = b64url(JSON.stringify({ alg: o.alg ?? 'ES256', x5c }));
  const p = b64url(JSON.stringify(payload));
  const sig = sign('sha256', Buffer.from(`${h}.${p}`, 'ascii'), { key: o.signWith ?? pki.leafKey, dsaEncoding: 'ieee-p1363' });
  const body = o.tamperPayload ? b64url(JSON.stringify(o.tamperPayload)) : p;
  return `${h}.${body}.${sig.toString('base64url')}`;
}

export interface TxOverrides {
  [k: string]: unknown;
}

/** 一笔订阅交易的体（字段名照 StoreKit 的 JWSTransaction；值是假的）。 */
export function txPayload(bundleId: string, otid: string, now: number, o: TxOverrides = {}): Record<string, unknown> {
  return {
    transactionId: String(BigInt(otid) + 7n),
    originalTransactionId: otid,
    bundleId,
    productId: TEST_PRODUCT_ID,
    type: 'Auto-Renewable Subscription',
    environment: 'Production',
    purchaseDate: now - 5 * DAY,
    expiresDate: now + 25 * DAY,
    signedDate: now,
    ...o,
  };
}

export type AppleAnswer =
  | { kind: 'status'; status: number; tx?: TxOverrides; renewal?: Record<string, unknown> | null; top?: Record<string, unknown>; entry?: Record<string, unknown> }
  | { kind: 'http'; status: number; body?: string }
  | { kind: 'throw' }
  | { kind: 'hang' };

export interface FakeAppStoreCall {
  url: string;
  authorization: string;
}

/**
 * 假「苹果」认的四个主机（测试里直接写死字面量，不从 src 里引：测的就是 src 里那两张表写对了没有）。
 * 不在这四个里的地址一律当作连不上（TypeError），免得代码悄悄去了别的地方还被当成通了。
 */
export const FAKE_APPLE_HOSTS = {
  current: { Production: 'https://api.storekit.apple.com', Sandbox: 'https://api.storekit-sandbox.apple.com' },
  legacy: { Production: 'https://api.storekit.itunes.apple.com', Sandbox: 'https://api.storekit-sandbox.itunes.apple.com' },
} as const;

/** 苹果「可以再试」的 404 回包（errorCode 4040002 = 账号暂时查不到，4040004 = App 暂时查不到；《Error codes》页 "Errors to retry" 一组，出处见 src/appstore/serverApi.ts 文件头）。 */
export const retryable404 = (errorCode: 4040002 | 4040004 = 4040002): AppleAnswer => ({
  kind: 'http',
  status: 404,
  body: JSON.stringify({ errorCode, errorMessage: 'TEST ONLY: not found, but you can try again.' }),
});

/** 等待函数的形状（与 src 里 AppStoreServerApi 的可注入等待一致）。 */
export type FakeSleep = (ms: number, signal: AbortSignal) => Promise<void>;

export interface FakeApiOptions {
  /** 用哪一对主机（默认 current）。 */
  hostSet?: 'current' | 'legacy';
  /** 默认：立即返回、只把要求等的毫秒数记进 `sleeps`；传自己的函数 = 换成它；传 'real' = 不注入（用真的、可被打断的定时器）。 */
  sleep?: FakeSleep | 'real';
}

/** 假的 App Store Server API：进程内的一个 fetch。默认谁来问都答 404（查不到）。 */
export class FakeAppStore {
  readonly apiKey = generateKeyPairSync('ec', { namedCurve: 'prime256v1' }); // TEST ONLY：假的「App Store Connect API 私钥」
  readonly issuerId = 'TEST-ONLY-ISSUER-0000-NOT-REAL';
  readonly keyId = 'TESTONLY00';
  readonly calls: FakeAppStoreCall[] = [];
  private readonly answers = new Map<string, AppleAnswer>();
  /** 每笔订阅排好的「下几次回答」：先进先出，用完了才轮到 `set` 的那一个。 */
  private readonly queues = new Map<string, AppleAnswer[]>();
  /** 默认等待函数收到的毫秒数，按先后记下（实际没有等）。 */
  readonly sleeps: number[] = [];
  /** 「苹果」回话之前插一脚（模拟问的路上发生了别的事）。 */
  beforeAnswer: ((otid: string) => void) | undefined;

  constructor(
    readonly pki: StoreKitPki,
    readonly bundleId: string,
    private readonly now: () => number,
  ) {}

  /** 这笔订阅现在是什么状态（1 订着、2 到期、3 扣款重试、4 宽限期、5 撤销）。 */
  set(otid: string, answer: AppleAnswer) {
    this.answers.set(otid, answer);
  }
  active(otid: string, tx: TxOverrides = {}) {
    this.set(otid, { kind: 'status', status: 1, tx });
  }
  /** 给这笔订阅排「下几次」回答（每问一次用掉一个）；排完之后照 `set` 的那一个回答（没设过 = 404 / 4040010）。 */
  queue(otid: string, ...answers: AppleAnswer[]) {
    const q = this.queues.get(otid) ?? [];
    q.push(...answers);
    this.queues.set(otid, q);
  }

  readonly fetch: FetchLike = async (url, init) => {
    this.calls.push({ url, authorization: init.headers.authorization ?? '' });
    const otid = url.split('/').pop()!;
    this.beforeAnswer?.(otid);
    const sandbox = [FAKE_APPLE_HOSTS.current.Sandbox, FAKE_APPLE_HOSTS.legacy.Sandbox].some((h) => url.startsWith(`${h}/`));
    const production = [FAKE_APPLE_HOSTS.current.Production, FAKE_APPLE_HOSTS.legacy.Production].some((h) => url.startsWith(`${h}/`));
    if (!sandbox && !production) throw new TypeError('fetch failed (fake: unknown host)');
    const env = sandbox ? 'Sandbox' : 'Production';
    const a =
      this.queues.get(otid)?.shift() ??
      this.answers.get(otid) ?? { kind: 'http', status: 404, body: '{"errorCode":4040010,"errorMessage":"Transaction id not found."}' };
    if (a.kind === 'throw') throw new TypeError('fetch failed (fake)');
    if (a.kind === 'hang') {
      return new Promise((_resolve, reject) => init.signal.addEventListener('abort', () => reject(new Error('aborted'))));
    }
    if (a.kind === 'http') return { status: a.status, text: async () => a.body ?? '{}' };
    const t = this.now();
    const entry: Record<string, unknown> = {
      originalTransactionId: otid,
      status: a.status,
      signedTransactionInfo: signJws(this.pki, txPayload(this.bundleId, otid, t, { environment: env, ...a.tx })),
    };
    if (a.renewal !== null) {
      entry.signedRenewalInfo = signJws(this.pki, {
        originalTransactionId: otid,
        productId: TEST_PRODUCT_ID,
        autoRenewProductId: TEST_PRODUCT_ID,
        autoRenewStatus: 1,
        environment: env,
        signedDate: t,
        ...a.renewal,
      });
    }
    Object.assign(entry, a.entry);
    const body = { environment: env, bundleId: this.bundleId, appAppleId: 1, data: [{ subscriptionGroupIdentifier: 'g1', lastTransactions: [entry] }], ...a.top };
    return { status: 200, text: async () => JSON.stringify(body) };
  };

  private readonly recordSleep: FakeSleep = async (ms) => {
    this.sleeps.push(ms);
  };

  api(timeoutMs = 2_000, o: FakeApiOptions = {}): AppStoreServerApi {
    const sleep = o.sleep === 'real' ? undefined : (o.sleep ?? this.recordSleep);
    return new AppStoreServerApi(
      { issuerId: this.issuerId, keyId: this.keyId, privateKey: this.apiKey.privateKey, bundleId: this.bundleId },
      this.fetch,
      timeoutMs,
      this.now,
      { hostSet: o.hostSet ?? 'current', ...(sleep ? { sleep } : {}) },
    );
  }

  verifier(expect: SubscriptionExpectations, timeoutMs?: number, o: FakeApiOptions = {}): SubscriptionVerifier {
    return new SubscriptionVerifier(expect, this.pki.rootCert, this.api(timeoutMs, o), this.now);
  }

  /** 核一下服务器给「苹果」的令牌：ES256、kid、iss、aud、bid、有效期。 */
  checkBearer(authorization: string): { header: Record<string, unknown>; claims: Record<string, unknown>; signatureOk: boolean } {
    const token = authorization.replace(/^Bearer /, '');
    const [h, p, s] = token.split('.') as [string, string, string];
    const signatureOk = verify(
      'sha256',
      Buffer.from(`${h}.${p}`, 'ascii'),
      { key: this.apiKey.publicKey, dsaEncoding: 'ieee-p1363' },
      Buffer.from(s, 'base64url'),
    );
    return {
      header: JSON.parse(Buffer.from(h, 'base64url').toString('utf8')),
      claims: JSON.parse(Buffer.from(p, 'base64url').toString('utf8')),
      signatureOk,
    };
  }

  /** 一条服务器通知的 signedPayload。 */
  notification(type: string, otid: string | undefined, o: { subtype?: string; uuid?: string; environment?: string; bundleId?: string; tx?: TxOverrides; jws?: JwsOptions; data?: Record<string, unknown> | null } = {}): string {
    const t = this.now();
    const environment = o.environment ?? 'Production';
    const data: Record<string, unknown> = { appAppleId: 1, bundleId: o.bundleId ?? this.bundleId, bundleVersion: '1', environment, ...o.data };
    if (otid !== undefined) data.signedTransactionInfo = signJws(this.pki, txPayload(this.bundleId, otid, t, { environment, ...o.tx }));
    const payload: Record<string, unknown> = {
      notificationType: type,
      notificationUUID: o.uuid ?? crypto.randomUUID(),
      version: '2.0',
      signedDate: t,
    };
    if (o.subtype) payload.subtype = o.subtype;
    if (o.data !== null) payload.data = data;
    return signJws(this.pki, payload, o.jws);
  }
}

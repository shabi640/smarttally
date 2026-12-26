// App Store Server API 的最小客户端：只有一个调用——按交易号查这笔订阅现在的状态
// （GET /inApps/v1/subscriptions/{transactionId}，苹果文档「Get All Subscription Statuses」）。
// 主机名写死在代码里，只有两张表（新的一对、旧的一对），构造时只能在这两张里二选一，不能用配置或任何入参换成别的地址：
// 服务器「自己去问苹果」这句话靠的就是 TLS 连到的确实是苹果。
// 凭据（issuer id、key id、.p8 私钥）只从配置读，这里不打印、不落盘、不进日志。
//
// ⚠️ 路径、令牌里各字段的名字、回包的形状都是照苹果文档的记忆写的，开发时没连过真的苹果接口（不许连）。
// 第一次用真凭据联调时照 README「首次联调」核一遍。
//
// 「可以再试」的 404：苹果《Error codes》页把 AccountNotFoundRetryableError（4040002，errorMessage "Account not found. Please try again."）与
// AppNotFoundRetryableError（4040004，"App not found. Please try again."）归在 "Errors to retry" 一组；《Get All Subscription Statuses》的响应表里，
// 404 = AccountNotFoundError | AccountNotFoundRetryableError | AppNotFoundError | AppNotFoundRetryableError | TransactionIdNotFoundError。
// （出处：https://developer.apple.com/documentation/appstoreserverapi/error-codes 与
//  https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses ，页上没标日期，2026-11-17 读的。）
// 只有这两个码的 404 重试，别的 404（例如 4040010 = 这笔交易不存在）与别的状态码都不重试。
// 苹果只说可以再试，没给间隔和次数：间隔 1 秒、2 秒、最多再试 2 次（一共最多 3 次）是工程取值。
// 整个调用（所有尝试 + 中间的等待）共用一个时限（构造时给的 timeoutMs），所以最长耗时和不重试时一样，换票的最坏时长不会因此变长。

import { createPrivateKey, sign as cryptoSign, type KeyObject } from 'node:crypto';
import { readFileSync } from 'node:fs';

export type AppStoreEnvironment = 'Production' | 'Sandbox';

/**
 * 苹果 2026-05-05 起推荐的主机名（「推荐」与下面旧的一对「继续支持」两句出自苹果更新日志 2026-05-05 的条目，这两句没单独核）。
 * 两个主机名本身都对过《Get All Subscription Statuses》页的原文：
 * `GET https://api.storekit.apple.com/inApps/v1/subscriptions/{anyTransactionId}` 与
 * `GET https://api.storekit-sandbox.apple.com/inApps/v1/subscriptions/{anyTransactionId}`
 * （https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses ，页上没标日期，2026-11-17 读的）。
 */
export const APPSTORE_API_HOSTS: Readonly<Record<AppStoreEnvironment, string>> = {
  Production: 'https://api.storekit.apple.com',
  Sandbox: 'https://api.storekit-sandbox.apple.com',
};

/** 旧的那一对主机名：苹果的更新日志说继续支持。新主机名连不上时，APPSTORE_API_LEGACY_HOSTS=true 就回到这一对。 */
export const APPSTORE_API_HOSTS_LEGACY: Readonly<Record<AppStoreEnvironment, string>> = {
  Production: 'https://api.storekit.itunes.apple.com',
  Sandbox: 'https://api.storekit-sandbox.itunes.apple.com',
};

/** 用哪一对主机：只有这两个值；对应上面两张写死的表。 */
export type AppStoreHostSet = 'current' | 'legacy';

/**
 * 苹果说「暂时找不到、可以再试」的 404 的 errorCode：4040002 = AccountNotFoundRetryableError（"Account not found. Please try again."），
 * 4040004 = AppNotFoundRetryableError（"App not found. Please try again."）——《Error codes》页 "Errors to retry" 一组里的两个，
 * 也都在《Get All Subscription Statuses》404 的响应表里（出处网址见文件头，2026-11-17 读的）。
 * 名单不加 4040006：OriginalTransactionIdNotFoundRetryableError 也在 "Errors to retry" 组，但不在这个接口的响应表里（这个接口不回它）。
 * 500 的 GeneralInternalRetryableError（5000001）也不在这里原地重试：所有 5xx 已经落成 503 subscription_check_unavailable（App 给「再试一次」），
 * 结果上已经是「可以再试」。
 */
export const RETRYABLE_NOT_FOUND_ERROR_CODES: readonly number[] = [4040002, 4040004];

/** 可重试的 404 的重试间隔（毫秒）：第一次重试前等 1000、第二次前等 2000，即最多再试 2 次、一共最多 3 次。苹果只说 "Please try again."，没给间隔、次数、退避，工程取值。 */
export const RETRY_DELAYS_MS: readonly number[] = [1000, 2000];

/** 给苹果的令牌有效多久（秒）。苹果允许的上限更长；用完即弃，所以给得短。工程取值。 */
export const API_JWT_TTL_SECONDS = 300;

export interface AppStoreApiCredentials {
  issuerId: string;
  keyId: string;
  privateKey: KeyObject;
  bundleId: string;
}

export interface FetchReply {
  status: number;
  text(): Promise<string>;
}
/** fetch 里用到的那一小部分（生产 = Node 自带的 fetch；测试换成假的，不连外网）。 */
export type FetchLike = (
  url: string,
  init: { method: 'GET'; headers: Record<string, string>; signal: AbortSignal; redirect: 'error' },
) => Promise<FetchReply>;

export type AppStoreApiFailure =
  | 'unreachable' // 连不上 / 超时
  | 'unauthorized' // 苹果不认我们的凭据（401 / 403）
  | 'not_found' // 苹果说没有这笔交易（404，或 400 交易号不合法）
  | 'not_found_retryable' // 苹果说「暂时找不到、可以再试」的 404（见 RETRYABLE_NOT_FOUND_ERROR_CODES），重试到次数用完或时限到了仍是这样
  | 'rate_limited' // 429
  | 'server' // 苹果 5xx
  | 'malformed'; // 回包不是预期的样子

export class AppStoreApiError extends Error {
  constructor(
    readonly kind: AppStoreApiFailure,
    readonly status?: number,
  ) {
    super(`app store server api: ${kind}`);
  }
}

/** 读 .p8 私钥（PKCS#8 PEM，P-256）。不是 P-256 的私钥一律不要。 */
export function loadApiPrivateKey(path: string): KeyObject {
  const key = createPrivateKey(readFileSync(path));
  const details = key.asymmetricKeyDetails;
  if (key.asymmetricKeyType !== 'ec' || details?.namedCurve !== 'prime256v1') {
    throw new Error('App Store Server API 的私钥必须是 P-256（.p8 文件）');
  }
  return key;
}

const b64url = (v: Buffer | string) => Buffer.from(v).toString('base64url');

/** 给苹果的 ES256 令牌：头 {alg, kid, typ}，体 {iss, iat, exp, aud, bid}。 */
export function makeApiJwt(creds: AppStoreApiCredentials, nowSec: number): string {
  const header = b64url(JSON.stringify({ alg: 'ES256', kid: creds.keyId, typ: 'JWT' }));
  const payload = b64url(
    JSON.stringify({ iss: creds.issuerId, iat: nowSec, exp: nowSec + API_JWT_TTL_SECONDS, aud: 'appstoreconnect-v1', bid: creds.bundleId }),
  );
  const input = `${header}.${payload}`;
  const signature = cryptoSign('sha256', Buffer.from(input, 'ascii'), { key: creds.privateKey, dsaEncoding: 'ieee-p1363' });
  return `${input}.${signature.toString('base64url')}`;
}

/** 等 `ms` 毫秒；`signal` 一触发（整个调用的时限到了）就提前 reject。 */
export type SleepFn = (ms: number, signal: AbortSignal) => Promise<void>;

const abortableSleep: SleepFn = (ms, signal) =>
  new Promise<void>((resolve, reject) => {
    if (signal.aborted) {
      reject(new Error('aborted'));
      return;
    }
    const onAbort = () => {
      clearTimeout(timer);
      reject(new Error('aborted'));
    };
    const timer = setTimeout(() => {
      signal.removeEventListener('abort', onAbort);
      resolve();
    }, ms);
    signal.addEventListener('abort', onAbort, { once: true });
  });

export interface AppStoreServerApiOptions {
  /** 用哪一对写死的主机（默认 'current'）；别的值构造时就抛错。 */
  hostSet?: AppStoreHostSet;
  /** 重试之间的等待（测试注入一个不真等的；默认是可被时限打断的真定时器）。 */
  sleep?: SleepFn;
}

/** 404 的回包体是 `{"errorCode": <数>, …}` 且 errorCode 在「可以再试」的集合里。解析不了、不是对象、没有 errorCode、是别的数或不是数，都不算。 */
function isRetryableNotFound(body: string): boolean {
  let parsed: unknown;
  try {
    parsed = JSON.parse(body);
  } catch {
    return false;
  }
  if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) return false;
  const code = (parsed as Record<string, unknown>).errorCode;
  return typeof code === 'number' && RETRYABLE_NOT_FOUND_ERROR_CODES.includes(code);
}

export class AppStoreServerApi {
  private readonly hosts: Readonly<Record<AppStoreEnvironment, string>>;
  private readonly sleep: SleepFn;

  constructor(
    private readonly creds: AppStoreApiCredentials,
    private readonly fetchFn: FetchLike,
    private readonly timeoutMs: number,
    private readonly now: () => number = Date.now,
    options: AppStoreServerApiOptions = {},
  ) {
    // 只在两张写死的表里选：不接受 URL，也不接受别的字符串。
    const hostSet = options.hostSet ?? 'current';
    if (hostSet !== 'current' && hostSet !== 'legacy') throw new Error('App Store Server API 的主机只能在写死的两套里选（current / legacy）');
    this.hosts = hostSet === 'legacy' ? APPSTORE_API_HOSTS_LEGACY : APPSTORE_API_HOSTS;
    this.sleep = options.sleep ?? abortableSleep;
  }

  /**
   * 查这笔订阅的状态。返回苹果回包解析后的对象（形状由调用方再核）；其余情况抛 AppStoreApiError。
   * 苹果说「可以再试」的 404 按 RETRY_DELAYS_MS 重试；所有尝试与等待共用一个时限（timeoutMs）。
   */
  async subscriptionStatuses(environment: AppStoreEnvironment, transactionId: string): Promise<Record<string, unknown>> {
    // 交易号只会是数字串；这里再核一遍，免得任何别的东西进了 URL。
    if (!/^[0-9]{1,40}$/.test(transactionId)) throw new AppStoreApiError('not_found');
    const url = `${this.hosts[environment]}/inApps/v1/subscriptions/${transactionId}`;
    const abort = new AbortController();
    const timer = setTimeout(() => abort.abort(), this.timeoutMs);
    try {
      for (let attempt = 0; ; attempt++) {
        let status: number;
        let text: string;
        try {
          const res = await this.fetchFn(url, {
            method: 'GET',
            // 每次尝试现签一份令牌（令牌只有 API_JWT_TTL_SECONDS 秒有效，不拿旧的重发）。
            headers: { authorization: `Bearer ${makeApiJwt(this.creds, Math.floor(this.now() / 1000))}`, accept: 'application/json' },
            signal: abort.signal,
            redirect: 'error',
          });
          status = res.status;
          text = await res.text();
        } catch {
          // 见过可重试的 404 之后，整个调用的时限到了：仍然是「苹果说暂时查不到」；第一次尝试就超时 / 连不上、或不是时限的原因断的：照旧 unreachable。
          throw attempt > 0 && abort.signal.aborted ? new AppStoreApiError('not_found_retryable', 404) : new AppStoreApiError('unreachable');
        }
        if (status === 404 && isRetryableNotFound(text)) {
          if (attempt >= RETRY_DELAYS_MS.length) throw new AppStoreApiError('not_found_retryable', 404);
          try {
            await this.sleep(RETRY_DELAYS_MS[attempt]!, abort.signal);
          } catch {
            throw new AppStoreApiError('not_found_retryable', 404); // 等的时候时限到了
          }
          if (abort.signal.aborted) throw new AppStoreApiError('not_found_retryable', 404);
          continue;
        }
        return this.classify(status, text);
      }
    } finally {
      clearTimeout(timer);
    }
  }

  /** 把一次回答归类：200 且是对象 → 返回；其余抛 AppStoreApiError。 */
  private classify(status: number, text: string): Record<string, unknown> {
    if (status === 401 || status === 403) throw new AppStoreApiError('unauthorized', status);
    if (status === 404 || status === 400) throw new AppStoreApiError('not_found', status);
    if (status === 429) throw new AppStoreApiError('rate_limited', status);
    if (status >= 500) throw new AppStoreApiError('server', status);
    if (status !== 200) throw new AppStoreApiError('malformed', status);
    let parsed: unknown;
    try {
      parsed = JSON.parse(text);
    } catch {
      throw new AppStoreApiError('malformed', status);
    }
    if (typeof parsed !== 'object' || parsed === null || Array.isArray(parsed)) throw new AppStoreApiError('malformed', status);
    return parsed as Record<string, unknown>;
  }
}

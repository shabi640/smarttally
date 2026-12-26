// 订阅凭据的两步校验（RULINGS F8-46 第 2 层）：
//  ① verifyPresented：App 带来的交易 JWS——验苹果的证书链与签名，核 bundle id、商品、环境、没撤销；过没过期记下来；
//  ② confirmWithApple：服务器自己拿原始交易号去 App Store Server API 查这笔订阅**现在**的状态，回包里的 JWS 同样验过才信。
//     手机带来的那份已经过期时，只有苹果说「在宽限期」（扣款没成、还让用）才放行；苹果说「订着」而凭据是过期的 = 手机拿的是旧凭据，不收。
// 两步都过才算「订着」。任何一步验不过 / 查不到 / 连不上 / 配置缺，都是拒绝——没有「先放行」这条路。
// 第三轮 RS2 加两样：家人共享来的订阅不收（RULINGS F9-58，两步都看）；苹果回的那笔最新交易给出「这一期」的起止（F9-53 的每期限额按它算）。
// 这里的错误文字只进日志（固定文字，不带凭据里的内容）。

import type { X509Certificate } from 'node:crypto';
import { JwsError, verifyAppleJws } from './jws.js';
import { STOREFRONT_SHAPE } from '../config.js';
import { AppStoreApiError, type AppStoreEnvironment, type AppStoreServerApi } from './serverApi.js';

export type SubscriptionRejectCode =
  | 'subscription_invalid' // 凭据验不过，或苹果那边查不到 / 对不上
  | 'subscription_expired' // 苹果说这笔订阅现在不在有效期（到期、扣款没成且不在宽限期）
  | 'subscription_revoked' // 退款 / 撤销
  | 'subscription_sandbox_rejected'; // 沙盒环境的订阅，而服务器没开沙盒开关（RULINGS F8-47）

/** 订阅没过。`detail` 是给日志的固定文字。 */
export class SubscriptionReject extends Error {
  constructor(
    readonly code: SubscriptionRejectCode,
    readonly detail: string,
  ) {
    super(detail);
  }
}

/** 苹果那边暂时问不出结果（连不上、限流、5xx、回包不对）：一样拒绝，但可以稍后再试。 */
export class SubscriptionCheckUnavailable extends Error {
  constructor(
    readonly detail: string,
    /** 苹果不认我们的 API 凭据：部署问题，不是这位用户的问题。 */
    readonly misconfigured = false,
  ) {
    super(detail);
  }
}

export interface SubscriptionExpectations {
  bundleId: string;
  productId: string;
  allowSandbox: boolean;
}

/** 从一份验过签名的交易里读出来的事实。 */
export interface TransactionFacts {
  originalTransactionId: string;
  environment: AppStoreEnvironment;
  expiresMs: number;
  /** 这笔交易的 purchaseDate（这一期从哪一刻起）；没有 / 不是正数 = undefined。只有苹果回的那笔要用它（定「这一期」）。 */
  purchaseMs: number | undefined;
  /**
   * 交易体的 `storefront`（App Store 店面，ISO 3166-1 三字母大写，用户账户所在的国家 / 地区）。没有 / 形状不是三个大写字母 = undefined（当没有）。
   * 它是用户账户所在国家：**绝不写进日志**。只用来决定上游（见 app.ts 换票），不影响收不收这笔订阅。
   */
  storefront: string | undefined;
}

/** App 带来的那份凭据：多一条「它自己过没过期」。 */
export interface PresentedFacts extends TransactionFacts {
  expired: boolean;
}

export interface VerifiedSubscription {
  originalTransactionId: string;
  environment: AppStoreEnvironment;
  /** 苹果的状态：1 = 订着；4 = 扣款没成、还在宽限期。只有这两种能走到这里。 */
  appleStatus: 1 | 4;
  /** 这笔订阅眼下保证能用到什么时候（毫秒）：订着 = 本期到期日；宽限期 = 宽限期截止。会话票不会活过它。 */
  accessUntilMs: number;
  /** 自动续订开没开（苹果回了才有）。 */
  autoRenew: boolean | undefined;
  /** 眼下这一期（RULINGS F9-53）：苹果回的那笔最新交易的 purchaseDate → expiresDate。宽限期里那笔还是旧的（结束时刻已过）。 */
  periodStartMs: number;
  periodEndMs: number;
  /** 苹果回的那笔最新交易的店面（形状同 TransactionFacts.storefront）；换票按它定上游。 */
  storefront: string | undefined;
  /** 手机带来的那份凭据与苹果回的那笔都有店面、而且不一样（以苹果回的为准；两份里有一份没有 = false）。 */
  storefrontMismatch: boolean;
}

const ORIGINAL_ID = /^[0-9]{1,40}$/;

/** 家人共享来的那一档的取值（苹果交易体的 `inAppOwnershipType`；照苹果文档的记忆写的，没拿真数据对过）。 */
export const FAMILY_SHARED = 'FAMILY_SHARED';

/**
 * 家人共享来的订阅不收（RULINGS F9-58：用户不开家人共享）。只在这一格**正好**是 FAMILY_SHARED 时拦；
 * 没有这一格 / 是别的值 ⇒ 照常。字段名与取值是凭记忆写的：写错的后果只能是「该拦的没拦」，不能是「把所有人都拦掉」。
 */
function rejectFamilyShared(payload: Record<string, unknown>) {
  if (payload.inAppOwnershipType === FAMILY_SHARED) {
    throw new SubscriptionReject('subscription_invalid', '家人共享来的订阅，本服务不收');
  }
}

/** 核一份已验签的交易体。过期与否由调用方按场合判断（`requireUnexpiredAt`）。 */
export function readTransaction(payload: Record<string, unknown>, expect: SubscriptionExpectations, requireUnexpiredAt?: number): TransactionFacts {
  if (payload.bundleId !== expect.bundleId) throw new SubscriptionReject('subscription_invalid', '交易的 bundle id 不是本 App');
  if (payload.productId !== expect.productId) throw new SubscriptionReject('subscription_invalid', '交易的商品不是掌柜联网的订阅');
  const env = payload.environment;
  if (env === 'Sandbox') {
    if (!expect.allowSandbox) throw new SubscriptionReject('subscription_sandbox_rejected', '沙盒环境的订阅，本服务没有打开沙盒开关');
  } else if (env !== 'Production') {
    // Xcode / LocalTesting（本地 StoreKit 配置文件）或别的：苹果不认，本服务也不认。
    throw new SubscriptionReject('subscription_invalid', '交易的环境不是 Production / Sandbox');
  }
  const otid = payload.originalTransactionId;
  if (typeof otid !== 'string' || !ORIGINAL_ID.test(otid)) throw new SubscriptionReject('subscription_invalid', '交易缺原始交易号');
  if (payload.revocationDate !== undefined && payload.revocationDate !== null) {
    throw new SubscriptionReject('subscription_revoked', '交易已被撤销（退款 / 家人共享收回）');
  }
  const expires = payload.expiresDate;
  if (typeof expires !== 'number' || !Number.isFinite(expires) || expires <= 0) {
    throw new SubscriptionReject('subscription_invalid', '交易没有到期时间（不是自动续订的订阅）');
  }
  if (requireUnexpiredAt !== undefined && expires <= requireUnexpiredAt) {
    throw new SubscriptionReject('subscription_expired', '交易已过到期时间');
  }
  const purchase = payload.purchaseDate;
  const purchaseMs = typeof purchase === 'number' && Number.isFinite(purchase) && purchase > 0 ? purchase : undefined;
  const storefront = typeof payload.storefront === 'string' && STOREFRONT_SHAPE.test(payload.storefront) ? payload.storefront : undefined;
  return { originalTransactionId: otid, environment: env, expiresMs: expires, purchaseMs, storefront };
}

interface RenewalFacts {
  autoRenew: boolean | undefined;
  gracePeriodExpiresMs: number | undefined;
}

function readRenewalInfo(payload: Record<string, unknown>, facts: TransactionFacts, expect: SubscriptionExpectations): RenewalFacts {
  if (payload.originalTransactionId !== facts.originalTransactionId) {
    throw new SubscriptionReject('subscription_invalid', '续订信息与交易不是同一笔订阅');
  }
  if (payload.environment !== facts.environment) throw new SubscriptionReject('subscription_invalid', '续订信息与交易的环境不一致');
  if (payload.productId !== undefined && payload.productId !== expect.productId) {
    throw new SubscriptionReject('subscription_invalid', '续订信息的商品不是掌柜联网的订阅');
  }
  const status = payload.autoRenewStatus;
  const grace = payload.gracePeriodExpiresDate;
  return {
    autoRenew: status === 1 ? true : status === 0 ? false : undefined,
    gracePeriodExpiresMs: typeof grace === 'number' && Number.isFinite(grace) ? grace : undefined,
  };
}

export class SubscriptionVerifier {
  constructor(
    private readonly expect: SubscriptionExpectations,
    private readonly rootCa: X509Certificate,
    private readonly api: AppStoreServerApi,
    private readonly now: () => number = Date.now,
  ) {}

  /** ① App 带来的凭据。同步、不出网。 */
  verifyPresented(transactionJws: string): PresentedFacts {
    const t = this.now();
    let payload: Record<string, unknown>;
    try {
      payload = verifyAppleJws(transactionJws, this.rootCa, new Date(t));
    } catch (e) {
      if (e instanceof JwsError) throw new SubscriptionReject('subscription_invalid', `交易凭据验不过：${e.message}`);
      throw e;
    }
    const facts = readTransaction(payload, this.expect);
    rejectFamilyShared(payload);
    return { ...facts, expired: facts.expiresMs <= t };
  }

  /** ② 服务器自己去问苹果。查不到 / 连不上 / 回包对不上 = 拒绝。 */
  async confirmWithApple(facts: PresentedFacts): Promise<VerifiedSubscription> {
    let res: Record<string, unknown>;
    try {
      res = await this.api.subscriptionStatuses(facts.environment, facts.originalTransactionId);
    } catch (e) {
      if (e instanceof AppStoreApiError) {
        if (e.kind === 'not_found') throw new SubscriptionReject('subscription_invalid', '苹果那边查不到这笔交易');
        // 苹果说「暂时查不到、可以再试」的 404，客户端已按间隔重试过了：不是这位用户的订阅有问题，按「现在查不到」回 503，App 稍后再来。
        if (e.kind === 'not_found_retryable') {
          throw new SubscriptionCheckUnavailable('苹果说暂时查不到这笔订阅（可以重试的 404），重试到次数用完或限时到了仍是这样');
        }
        if (e.kind === 'unauthorized') throw new SubscriptionCheckUnavailable('苹果不认本服务的 App Store Server API 凭据', true);
        throw new SubscriptionCheckUnavailable(`向苹果查订阅状态失败（${e.kind}）`);
      }
      throw e;
    }
    if (res.bundleId !== this.expect.bundleId) throw new SubscriptionReject('subscription_invalid', '苹果回的 bundle id 不是本 App');
    if (res.environment !== facts.environment) throw new SubscriptionReject('subscription_invalid', '苹果回的环境与凭据不一致');
    if (!Array.isArray(res.data)) throw new SubscriptionCheckUnavailable('苹果的回包缺 data');
    let entry: Record<string, unknown> | undefined;
    for (const group of res.data as unknown[]) {
      const last = (group as { lastTransactions?: unknown } | null)?.lastTransactions;
      if (!Array.isArray(last)) continue;
      for (const item of last as unknown[]) {
        if (typeof item === 'object' && item !== null && (item as Record<string, unknown>).originalTransactionId === facts.originalTransactionId) {
          entry = item as Record<string, unknown>;
        }
      }
    }
    if (!entry) throw new SubscriptionReject('subscription_invalid', '苹果的回包里没有这笔订阅');

    const t = this.now();
    const verified = (jws: unknown, what: string): Record<string, unknown> => {
      if (typeof jws !== 'string') throw new SubscriptionCheckUnavailable(`苹果的回包缺 ${what}`);
      try {
        return verifyAppleJws(jws, this.rootCa, new Date(t));
      } catch (e) {
        if (e instanceof JwsError) throw new SubscriptionCheckUnavailable(`苹果回包里的 ${what} 验不过：${e.message}`);
        throw e;
      }
    };
    const status = entry.status;
    // 先看状态里明说「没在订」的三种，再去验回包里的交易（撤销的那笔交易带 revocationDate，会先落到「已撤销」）。
    if (status === 5) throw new SubscriptionReject('subscription_revoked', '苹果：这笔订阅已被撤销（退款 / 家人共享收回）');
    if (status === 2) throw new SubscriptionReject('subscription_expired', '苹果：这笔订阅已到期');
    if (status === 3) throw new SubscriptionReject('subscription_expired', '苹果：扣款没成，不在宽限期');
    if (status !== 1 && status !== 4) throw new SubscriptionReject('subscription_invalid', '苹果回了不认识的订阅状态');

    const latestPayload = verified(entry.signedTransactionInfo, 'signedTransactionInfo');
    const latest = readTransaction(latestPayload, this.expect);
    rejectFamilyShared(latestPayload);
    if (latest.originalTransactionId !== facts.originalTransactionId || latest.environment !== facts.environment) {
      throw new SubscriptionReject('subscription_invalid', '苹果回的交易与凭据不是同一笔订阅');
    }
    // 这一期从哪一刻起：每期限额（RULINGS F9-53）要按它分期。没有就定不了这一期、封不了顶 ⇒ 拒绝（默认拒绝）。
    if (latest.purchaseMs === undefined || latest.purchaseMs > latest.expiresMs) {
      throw new SubscriptionReject('subscription_invalid', '苹果回的交易没有这一期的开始时间（purchaseDate）');
    }
    let renewal: RenewalFacts = { autoRenew: undefined, gracePeriodExpiresMs: undefined };
    if (entry.signedRenewalInfo !== undefined && entry.signedRenewalInfo !== null) {
      renewal = readRenewalInfo(verified(entry.signedRenewalInfo, 'signedRenewalInfo'), latest, this.expect);
    }
    let accessUntilMs: number;
    if (status === 1) {
      // 苹果说订着，手机带来的却是一份过了期的凭据：那是旧凭据（续订之后本机还没换新）。不收，App 刷新之后带新的来。
      if (facts.expired) throw new SubscriptionReject('subscription_expired', '带来的凭据已过期（苹果那边有更新的一期）');
      accessUntilMs = latest.expiresMs;
    } else {
      if (renewal.gracePeriodExpiresMs === undefined) throw new SubscriptionReject('subscription_expired', '苹果：宽限期没有截止时间');
      accessUntilMs = renewal.gracePeriodExpiresMs;
    }
    if (accessUntilMs <= t) throw new SubscriptionReject('subscription_expired', '苹果回的到期时间已过');
    return {
      originalTransactionId: facts.originalTransactionId,
      environment: facts.environment,
      appleStatus: status,
      accessUntilMs,
      autoRenew: renewal.autoRenew,
      periodStartMs: latest.purchaseMs,
      periodEndMs: latest.expiresMs,
      storefront: latest.storefront,
      storefrontMismatch: facts.storefront !== undefined && latest.storefront !== undefined && facts.storefront !== latest.storefront,
    };
  }
}

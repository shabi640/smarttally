// HTTP 层：六个端点 + 统一的错误 / 日志 / 安全头。协议见 PROTOCOL.md。
// 五层验订阅（RULINGS F8-46）落在这里的三处：建会话（设备签名 → 订阅凭据 → 问苹果 → 设备名额 → 发票）、
// 掌柜端点（票 → 订阅的代数 → 逐请求签名 → 限量）、苹果的服务器通知（只收紧）。
// 第三轮 RS2：设备名额按一天算（F9-52）；每笔订阅按花费封顶，每天 / 每一期两道（F9-53）；家人共享来的不收（F9-58，在 appstore/subscription.ts）。
// 第三轮 RS3（RULINGS F10-70「ip验证不要了」）：按访客 IP 的三道限（未鉴权端点每分钟、新登记每天、苹果通知每分钟）整道去掉，
// 服务不再读访客的 IP（不看代理转发来的来源头，也不取连接的来源地址；test/no-client-ip.test.ts 扫源码钉着）。
// 未鉴权端点靠的是：挑战无状态、请求体上限（登记 / 换票 256 KiB）、登记要过苹果的设备证明、全服务每天的新登记数，
// 以及换票的两道限速（每把钥匙每分钟、每笔订阅每分钟；总控定的）——那两道的键是验过签名的设备钥匙、验过苹果签名的订阅，
// 只有拿着那把钥匙 / 那份凭据的人才数得到它头上，所以不是下面说的那种总闸。
// ⛔ 别拿「全服务每分钟 N 次」这类不看来源的总闸顶替：谁都能替别人刷满，等于送人一个把所有人挡在外面的办法。

import { randomBytes, type X509Certificate } from 'node:crypto';
import { Hono, type Context } from 'hono';
import { streamSSE } from 'hono/streaming';
import type Anthropic from '@anthropic-ai/sdk';
import type { Config, Upstream } from './config.js';
import { RelayError, errorBody } from './errors.js';
import { deviceHash, sanitizeGeo, subscriptionHash, type Logger, type RequestLogFields } from './log.js';
import type { DeviceRow, Store } from './store.js';
import { SlidingWindowLimiter, ConcurrencyLimiter, ConversationMemory, utcDay, secondsUntilUtcMidnight } from './limits.js';
import { AttestError, sha256, verifyAssertion, verifyAttestation } from './attest/appAttest.js';
import { checkChallenge, issueChallenge } from './attest/challenge.js';
import { signSession, verifySession, upstreamOf, safeEqualString, type SessionClaims } from './auth/token.js';
import { HEADER_ASSERTION, HEADER_TIMESTAMP, parseTimestamp, requestClientData } from './attest/requestSignature.js';
import { JwsError, MAX_TRANSACTION_JWS_CHARS, sha256Hex } from './appstore/jws.js';
import { SubscriptionCheckUnavailable, SubscriptionReject, type SubscriptionVerifier, type VerifiedSubscription } from './appstore/subscription.js';
import { decodeNotification } from './appstore/notifications.js';
import { sanitizeKeeperBody, type KeeperRequest } from './keeper/sanitize.js';
import { buildCountParams, buildUpstreamParams, mapUpstreamError, upstreamDeclined } from './keeper/upstream.js';
import { RequestMeter, type MeterResult } from './keeper/meter.js';
import {
  QWEN_GEO_LABEL,
  buildQwenParams,
  isQwenBillingProblem,
  isQwenContentBlocked,
  mapQwenError,
  qwenMaxOutputTokens,
  syntheticRefusal,
  toQwenSseEvents,
  toQwenWireMessage,
  type QwenWireMessage,
} from './keeper/upstream-qwen.js';

export const PROTOCOL_VERSION = 1;
export const CHALLENGE_TTL_MS = 5 * 60 * 1000;
const SSE_PING_MS = 15_000;
export const DEV_BYPASS_DEVICE = 'dev-bypass';
export const KEEPER_PATH = '/v1/keeper/messages';
/** 苹果通知的请求体上限（里面的 JWS 自己另有上限；这里是整个 JSON）。 */
export const NOTIFICATION_MAX_BODY_BYTES = 256 * 1024;
/**
 * 登记（/v1/attest/register）与换票（/v1/session）的请求体上限（第三轮 RS3，总控定的；掌柜端点仍是 MAX_BODY_BYTES）。
 * 合格的请求按各字段的上限、紧凑 JSON 算（算的，不是量的）：
 *  · 登记 = 骨架 {"key_id":"","attestation":"","challenge":""} 45 字节 + key_id 44（32 字节的标准 base64）
 *          + attestation 87,386（decodeB64 对 64 KiB 的长度上限：ceil(65,536 × 4 / 3) + 4）+ challenge 128 = 87,603 字节；
 *  · 换票 = 骨架 {"key_id":"","assertion":"","client_data":"","subscription":{"transaction":""}} 79 字节 + key_id 44
 *          + assertion 21,850（16 KiB 同一算式）+ client_data 5,466（4 KiB 同一算式）+ 交易 JWS 32,768（MAX_TRANSACTION_JWS_CHARS）= 60,207 字节。
 * 取 256 KiB（262,144 字节）：约是登记那个数的 3.0 倍、换票的 4.4 倍。超了回 413 payload_too_large（error.limit_bytes 是它）。
 */
export const HANDSHAKE_MAX_BODY_BYTES = 256 * 1024;
/** 苹果那边暂时问不出结果时，告诉 App 多久之后再试（秒）。工程取值。 */
const SUBSCRIPTION_CHECK_RETRY_SECONDS = 30;

export interface Deps {
  cfg: Config;
  store: Store;
  logger: Logger;
  anthropic: Anthropic;
  /**
   * 通义千问的客户端（同一个 SDK、另一个 baseURL 与 key；QWEN_ENABLED=true 时 server.ts 才建）。没有 ⇒ 千问这一路不可用：
   * 票说 qwen 的一律 401 token_invalid（App 重握手，拿到 `upstream_region: "us"`）。
   */
  qwen?: Anthropic | undefined;
  rootCa: X509Certificate | undefined; // 没有根证书时，登记端点回 relay_misconfigured
  /**
   * 订阅校验（苹果根证书 Apple Root CA - G3 与 App Store Server API 的凭据都齐了才建得出来）。
   * 没有 ⇒ 建会话一律回 relay_misconfigured —— 配置缺就拒绝，没有「先不验」这条路。
   */
  subscriptions?: SubscriptionVerifier | undefined;
  /** 验苹果服务器通知用的根证书（Apple Root CA - G3）。没有 ⇒ 通知端点回 relay_misconfigured。 */
  appStoreRootCa?: X509Certificate | undefined;
  now?: () => number;
}

type Vars = {
  reqId: string;
  log: Partial<RequestLogFields>;
  deferLog: boolean;
};

type Caller =
  | { deviceId: string; auth: 'bypass' }
  | { deviceId: string; auth: 'session'; token: string; device: DeviceRow; claims: SessionClaims };

export function createApp(deps: Deps) {
  const { cfg, store, logger, anthropic } = deps;
  const now = deps.now ?? Date.now;
  const app = new Hono<{ Variables: Vars }>();

  const deviceLimiter = new SlidingWindowLimiter(cfg.deviceRequestsPerMinute, 60_000);
  // 换票的两道限速（第三轮 RS3，总控定的）：堵「无限次换票 → 无限次问苹果」。键是验过签名的设备钥匙（key id）/ 验过苹果签名的订阅（原始交易号），
  // 都在那一步验过之后才数——伪造的、验不过的数不进来，也撑不大这两张表。
  const sessionDeviceLimiter = new SlidingWindowLimiter(cfg.sessionExchangesPerMinutePerDevice, 60_000);
  const sessionSubscriptionLimiter = new SlidingWindowLimiter(cfg.sessionExchangesPerMinutePerSubscription, 60_000);
  const concurrency = new ConcurrencyLimiter(cfg.deviceMaxConcurrent);
  const conversations = new ConversationMemory(cfg.conversationMemoryTtlSeconds * 1000, cfg.conversationMemoryMax);
  const devHash = (id: string) => deviceHash(cfg.sessionSecret, id);
  const subHash = (otid: string) => subscriptionHash(cfg.sessionSecret, otid);
  const subscriptionExpectations = { bundleId: cfg.bundleId, productId: cfg.appStoreProductId, allowSandbox: cfg.appStoreAllowSandbox };
  /** 美元 → 微美元（花费在库里一律记微美元的整数）。 */
  const microUsd = (usd: number) => Math.round(usd * 1_000_000);
  /**
   * 千问这一路眼下用不用得了：总开关开着、而且建了千问客户端。票说 `qwen` 而这里是 false（总开关关了、重启之后，或没建客户端）⇒ 401 token_invalid，
   * App 照常重握手、拿到 `upstream_region: "us"`。⛔ 绝不把一张千问票的话转给 Anthropic，反之亦然。
   */
  const qwenAvailable = cfg.qwen.enabled && deps.qwen !== undefined;
  /**
   * 请求日志的 `upstream` 一格。只在千问总开关开着时写（那时两家都可能，这一格才有区别）；关着时不写——日志与没有这一路时逐行相同。
   */
  const noteUpstream = (log: Partial<RequestLogFields>, upstream: Upstream) => {
    if (cfg.qwen.enabled) log.upstream = upstream;
  };

  /**
   * 每笔订阅每天 / 每一期的花费上限（微美元）。Anthropic 那一路就是 SUBSCRIPTION_DAILY / PERIOD_BUDGET_USD；
   * 千问那一路（内地订阅，价钱低得多）可以单独配人民币上限（CN_SUBSCRIPTION_*_BUDGET_CNY，数待所有者定），比较时换成微美元 round(元 ÷ 汇率 × 1e6)；
   * 不配 = 与美元上限相同。到顶的码、`resets_at`、`Retry-After` 两边完全一样。
   */
  const subscriptionBudgetsMicroUsd = (upstream: Upstream): { daily: number; period: number } => {
    const q = cfg.qwen;
    const pick = (cny: number | undefined, usd: number) =>
      upstream === 'qwen' && cny !== undefined && q.cnyPerUsd !== undefined ? Math.round((cny / q.cnyPerUsd) * 1_000_000) : microUsd(usd);
    return {
      daily: pick(q.cnSubscriptionDailyBudgetCny, cfg.subscriptionDailyBudgetUsd),
      period: pick(q.cnSubscriptionPeriodBudgetCny, cfg.subscriptionPeriodBudgetUsd),
    };
  };

  /**
   * 换票时定这笔订阅走哪家上游（设计稿 B1）。依据是**苹果回的那笔最新交易**的店面（不信手机自报的）；手机带来的那份只拿来对照。
   * 总开关关着 ⇒ 店面不读不比、不写任何告警，一律 anthropic（与没有这一路时一模一样）。
   * 店面不影响收不收这笔订阅，只决定上游；苹果回的交易缺店面（或形状不对）⇒ 按 anthropic 走（缺字段时走老路，不会把外区的人送去内地）。
   * ⛔ 日志里绝不写店面的值（那是用户账户所在的国家）：两条告警只带请求号、订阅 hash 和固定文字。
   */
  const upstreamForSubscription = (reqId: string, otid: string, verified: VerifiedSubscription): Upstream => {
    if (!cfg.qwen.enabled) return 'anthropic';
    if (verified.storefront === undefined) {
      logger.warn({ event: 'storefront_missing', req_id: reqId, sub: subHash(otid), detail: '苹果回的交易没有店面（或形状不对）：按 Anthropic 走' });
      return 'anthropic';
    }
    if (verified.storefrontMismatch) {
      logger.warn({ event: 'storefront_mismatch', req_id: reqId, sub: subHash(otid), detail: '手机带来的凭据与苹果回的交易店面不一致：以苹果回的为准' });
    }
    return cfg.qwen.cnStorefronts.includes(verified.storefront) ? 'qwen' : 'anthropic';
  };

  // ---- 公共：请求号、计时、安全头、日志 ----
  app.use('*', async (c, next) => {
    const started = performance.now();
    const reqId = 'req_' + randomBytes(12).toString('base64url');
    c.set('reqId', reqId);
    c.set('log', {});
    c.set('deferLog', false);
    await next();
    c.header('X-Request-Id', reqId);
    c.header('Cache-Control', c.res.headers.get('Content-Type')?.startsWith('text/event-stream') ? 'no-cache' : 'no-store');
    c.header('X-Content-Type-Options', 'nosniff');
    // 健康检查（Docker 每 30 秒一次）成功时不记，免得日志被刷屏。
    const quietHealth = c.req.path === '/healthz' && c.res.status === 200;
    if (!c.get('deferLog') && !quietHealth) {
      logger.request({
        req_id: reqId,
        path: c.req.routePath === '/*' ? 'unmatched' : c.req.routePath,
        status: c.res.status,
        ms: Math.round(performance.now() - started),
        ...c.get('log'),
      });
    }
  });

  const replyError = (c: Context<{ Variables: Vars }>, err: RelayError) => {
    const log = c.get('log');
    log.code = err.code;
    if (err.opts.upstreamStatus !== undefined) log.upstream_status = err.opts.upstreamStatus;
    if (err.opts.upstreamType !== undefined) log.upstream_type = err.opts.upstreamType;
    if (err.opts.retryAfterSeconds !== undefined) c.header('Retry-After', String(err.opts.retryAfterSeconds));
    return c.json(errorBody(err, c.get('reqId')), err.status as 400);
  };

  app.onError((e, c) => {
    if (e instanceof RelayError) return replyError(c, e);
    // 不把 e.message 写进日志：它可能带着请求或上游的原文。
    logger.error({ event: 'unhandled_error', req_id: c.get('reqId'), detail: e.name });
    return replyError(c, new RelayError(500, 'internal_error', '内部错误'));
  });

  app.notFound((c) => replyError(c, new RelayError(404, 'not_found', '没有这个端点')));

  // ---- 工具函数 ----
  /** 一次性消费挑战：签名对、没过期、没用过。 */
  const consumeChallenge = (challenge: string): boolean => {
    const t = now();
    const expiresAt = checkChallenge(cfg.sessionSecret, challenge, t);
    return expiresAt !== undefined && store.markChallengeUsed(challenge, expiresAt);
  };

  /** 只收 application/json，边读边数字节，超过上限立刻 413。返回请求体的原始字节（逐请求签名要对它算摘要）。 */
  const readBody = async (c: Context, limitBytes = cfg.maxBodyBytes): Promise<Buffer> => {
    const ct = (c.req.header('content-type') ?? '').split(';')[0]!.trim().toLowerCase();
    if (ct !== 'application/json') throw new RelayError(415, 'unsupported_media_type', '只接受 application/json');
    const declared = Number(c.req.header('content-length') ?? NaN);
    if (Number.isFinite(declared) && declared > limitBytes) {
      throw new RelayError(413, 'payload_too_large', '请求体超过上限', { extra: { limit_bytes: limitBytes } });
    }
    const body = c.req.raw.body;
    const chunks: Uint8Array[] = [];
    let total = 0;
    if (body) {
      const reader = body.getReader();
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        total += value.byteLength;
        if (total > limitBytes) {
          await reader.cancel().catch(() => {});
          throw new RelayError(413, 'payload_too_large', '请求体超过上限', { extra: { limit_bytes: limitBytes } });
        }
        chunks.push(value);
      }
    }
    return Buffer.concat(chunks);
  };

  const parseJson = (raw: Buffer): unknown => {
    try {
      return JSON.parse(raw.toString('utf8'));
    } catch {
      // 不回显解析错误：JSON.parse 的错误信息里会带一段原文。
      throw new RelayError(400, 'invalid_json', '请求体不是合法 JSON');
    }
  };

  const readJson = async (c: Context, limitBytes = cfg.maxBodyBytes): Promise<{ bytes: number; value: unknown }> => {
    const raw = await readBody(c, limitBytes);
    return { bytes: raw.length, value: parseJson(raw) };
  };

  /** 订阅没过 → 给 App 的错误（都是 403；原因只进日志）。 */
  const subscriptionError = (c: Context<{ Variables: Vars }>, e: SubscriptionReject): RelayError => {
    logger.warn({ event: 'subscription_rejected', req_id: c.get('reqId'), code: e.code, detail: e.detail });
    const message =
      e.code === 'subscription_sandbox_rejected'
        ? '沙盒环境的订阅，本服务不收'
        : e.code === 'subscription_revoked'
          ? '这笔订阅已被撤销'
          : e.code === 'subscription_expired'
            ? '这笔订阅不在有效期'
            : '订阅凭据没有通过';
    return new RelayError(403, e.code, message);
  };

  const decodeB64 = (v: unknown, field: string, maxBytes: number): Buffer => {
    if (typeof v !== 'string' || v.length === 0 || v.length > Math.ceil((maxBytes * 4) / 3) + 4) {
      throw new RelayError(400, 'invalid_request', `${field} 必须是 base64 字符串`);
    }
    if (!/^[A-Za-z0-9+/_-]+={0,2}$/.test(v)) throw new RelayError(400, 'invalid_request', `${field} 不是合法 base64`);
    return Buffer.from(v, 'base64');
  };

  const isObj = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);

  // ---- GET /healthz ----
  app.get('/healthz', (c) => c.json({ status: 'ok', protocol: PROTOCOL_VERSION }));

  // ---- POST /v1/attest/challenge ----
  // 无状态：挑战自带过期时间与签名，发的时候什么都不存（没有可被占满的全局名额）。
  app.post('/v1/attest/challenge', (c) => {
    const { challenge } = issueChallenge(cfg.sessionSecret, now(), CHALLENGE_TTL_MS);
    return c.json({ challenge, expires_in: CHALLENGE_TTL_MS / 1000 });
  });

  // ---- POST /v1/attest/register ----
  app.post('/v1/attest/register', async (c) => {
    const { value } = await readJson(c, HANDSHAKE_MAX_BODY_BYTES);
    if (!isObj(value)) throw new RelayError(400, 'invalid_request', '请求体必须是对象');
    const keyId = decodeB64(value.key_id, 'key_id', 64);
    if (keyId.length !== 32) throw new RelayError(400, 'invalid_request', 'key_id 解码后必须是 32 字节');
    const attestation = decodeB64(value.attestation, 'attestation', 64 * 1024);
    const challenge = value.challenge;
    if (typeof challenge !== 'string' || challenge.length > 128) throw new RelayError(400, 'invalid_request', 'challenge 必须是字符串');
    if (!deps.rootCa) throw new RelayError(503, 'relay_misconfigured', '服务器没有配置 App Attest 根证书');
    // 新登记的闸（「每台设备」的配额实际按 key 计，一台机器能生成很多把 key）：全服务每天。它不看来源（RS3 起没有按 IP 段的那一道）。
    const day = utcDay(now());
    const untilMidnight = secondsUntilUtcMidnight(now());
    if (store.getRegistrations(day) >= cfg.registrationsPerDay) {
      throw new RelayError(429, 'registration_limited', '今天新登记的设备太多了', { retryAfterSeconds: untilMidnight });
    }
    if (!consumeChallenge(challenge)) throw new RelayError(400, 'challenge_invalid', '挑战无效、已用过或已过期');

    const keyIdStr = keyId.toString('base64');
    c.get('log').dev = devHash(keyIdStr);
    let result;
    try {
      result = verifyAttestation({
        keyId,
        attestationObject: attestation,
        clientDataHash: sha256(Buffer.from(challenge, 'utf8')),
        appId: cfg.appId,
        allowedEnvs: cfg.attestEnvs,
        rootCa: deps.rootCa,
        now: new Date(now()),
      });
    } catch (e) {
      if (e instanceof AttestError) {
        logger.warn({ event: 'attestation_rejected', req_id: c.get('reqId'), detail: e.message });
        throw new RelayError(403, 'attestation_invalid', '设备证明没有通过');
      }
      throw e;
    }
    if (!store.insertDevice(keyIdStr, result.publicKeySpkiDer, result.environment, now(), result.receipt)) {
      throw new RelayError(409, 'device_already_registered', '这个 key id 已经登记过');
    }
    store.addRegistration(day);
    return c.json({ registered: true, environment: result.environment }, 201);
  });

  // ---- POST /v1/session ----
  app.post('/v1/session', async (c) => {
    const { value } = await readJson(c, HANDSHAKE_MAX_BODY_BYTES);
    if (!isObj(value)) throw new RelayError(400, 'invalid_request', '请求体必须是对象');
    const keyId = decodeB64(value.key_id, 'key_id', 64);
    if (keyId.length !== 32) throw new RelayError(400, 'invalid_request', 'key_id 解码后必须是 32 字节');
    const assertion = decodeB64(value.assertion, 'assertion', 16 * 1024);
    const clientData = decodeB64(value.client_data, 'client_data', 4 * 1024);
    let parsed: unknown;
    try {
      parsed = JSON.parse(clientData.toString('utf8'));
    } catch {
      throw new RelayError(400, 'invalid_request', 'client_data 解码后必须是 JSON');
    }
    if (
      !isObj(parsed) ||
      typeof parsed.challenge !== 'string' ||
      parsed.purpose !== 'session' ||
      typeof parsed.transaction_sha256 !== 'string'
    ) {
      throw new RelayError(400, 'invalid_request', 'client_data 必须是 {"challenge":"…","purpose":"session","transaction_sha256":"…"}');
    }
    // 订阅凭据：苹果签名的交易 JWS，必带。
    const transaction = isObj(value.subscription) ? value.subscription.transaction : undefined;
    if (typeof transaction !== 'string' || transaction.length === 0 || transaction.length > MAX_TRANSACTION_JWS_CHARS) {
      throw new RelayError(400, 'invalid_request', 'subscription.transaction 必须是苹果签名的交易 JWS');
    }
    const keyIdStr = keyId.toString('base64');
    c.get('log').dev = devHash(keyIdStr);
    const device = store.getDevice(keyIdStr);
    if (!device) throw new RelayError(403, 'device_unknown', '这台设备没有登记');
    if (device.revoked) throw new RelayError(403, 'device_revoked', '这台设备已被停用');
    if (!consumeChallenge(parsed.challenge)) throw new RelayError(400, 'challenge_invalid', '挑战无效、已用过或已过期');
    let counter: number;
    try {
      ({ counter } = verifyAssertion({
        assertion,
        clientData,
        publicKeySpkiDer: device.publicKeySpkiDer,
        previousCounter: device.counter,
        appId: cfg.appId,
      }));
    } catch (e) {
      if (e instanceof AttestError) {
        logger.warn({ event: 'assertion_rejected', req_id: c.get('reqId'), detail: e.message });
        throw new RelayError(403, 'assertion_invalid', '设备签名没有通过');
      }
      throw e;
    }
    if (!store.advanceCounter(keyIdStr, counter, now())) throw new RelayError(403, 'assertion_invalid', '设备签名没有通过');
    // 设备签的 client_data 里写着这份订阅凭据的摘要：换一份凭据上来，这个签名就不算数。
    if (parsed.transaction_sha256 !== sha256Hex(transaction)) {
      logger.warn({ event: 'assertion_rejected', req_id: c.get('reqId'), detail: '设备签名没有覆盖这份订阅凭据' });
      throw new RelayError(403, 'assertion_invalid', '设备签名没有通过');
    }

    // ---- 订阅：先验 App 带来的凭据，再由服务器自己去问苹果（任何一步不过都不发票）----
    if (!deps.subscriptions) throw new RelayError(503, 'relay_misconfigured', '服务器没有配置订阅校验');
    // 换票限速 ①：每把钥匙每分钟。走到这里设备签名已经验过（验不过的不数，数不到别人头上）；在验订阅凭据、问苹果之前拦。
    // 过了这一步就算这把钥匙的一次，哪怕后面被拒。
    const deviceWait = sessionDeviceLimiter.hit(keyIdStr, now());
    if (deviceWait) throw new RelayError(429, 'rate_limited', '这台设备换票太频繁', { retryAfterSeconds: deviceWait });
    let facts;
    try {
      facts = deps.subscriptions.verifyPresented(transaction);
    } catch (e) {
      if (e instanceof SubscriptionReject) throw subscriptionError(c, e);
      throw e;
    }
    const otid = facts.originalTransactionId;
    c.get('log').sub = subHash(otid);
    // 换票限速 ②：每笔订阅每分钟（键是原始交易号，几把钥匙合计）。手机带来的凭据本机验过才数（验不过的不数）；在问苹果之前拦。
    // 管的是「一个人登记很多把钥匙、拿同一份凭据轮着换票」——每把钥匙各自都没到顶，加起来照样能让服务器一分钟问苹果很多次（钥匙越多越多）。
    const subscriptionWait = sessionSubscriptionLimiter.hit(otid, now());
    if (subscriptionWait) throw new RelayError(429, 'rate_limited', '这笔订阅换票太频繁', { retryAfterSeconds: subscriptionWait });
    // 票按「问苹果之前」读到的那一代发：问的路上若来了退款 / 撤销通知（代数加一），这张票一出生就是废的。
    const gen = store.getSubscriptionGen(otid);
    let verified;
    try {
      verified = await deps.subscriptions.confirmWithApple(facts);
    } catch (e) {
      if (e instanceof SubscriptionReject) throw subscriptionError(c, e);
      if (e instanceof SubscriptionCheckUnavailable) {
        logger.error({ event: 'subscription_check_failed', req_id: c.get('reqId'), detail: e.detail });
        throw e.misconfigured
          ? new RelayError(503, 'relay_misconfigured', '服务器查不了订阅状态')
          : new RelayError(503, 'subscription_check_unavailable', '现在向苹果查不到订阅状态，请稍后再试', {
              retryAfterSeconds: SUBSCRIPTION_CHECK_RETRY_SECONDS,
            });
      }
      throw e;
    }
    const nowMs = now();
    if (store.getSubscriptionGen(otid) !== gen) {
      // 问苹果的这一会儿里订阅被收紧了：这次的回答已经不作数，让 App 重来（那时苹果的回答也变了）。
      throw new RelayError(503, 'subscription_check_unavailable', '订阅状态刚刚变了，请再试一次', { retryAfterSeconds: 1 });
    }
    // 记下状态与眼下这一期（每期限额按它分期；续订之后苹果回的是新一期的交易，花费从零记）。
    store.recordSubscriptionCheck(otid, verified.environment, verified.appleStatus === 4 ? 'grace' : 'active', verified.accessUntilMs, verified.autoRenew, nowMs, {
      startMs: verified.periodStartMs,
      endMs: verified.periodEndMs,
    });

    // 票的有效期：配置的时长与这笔订阅眼下保证能用到的时刻，取早的那个（票不会活过订阅）。
    const nowSec = Math.floor(nowMs / 1000);
    const expSec = Math.min(nowSec + cfg.sessionTtlSeconds, Math.floor(verified.accessUntilMs / 1000));
    if (expSec <= nowSec) throw subscriptionError(c, new SubscriptionReject('subscription_expired', '订阅在这一秒到期'));
    // 这笔订阅在用的设备数，按一天算（RULINGS F9-52）：每换一次票，名额占到「此刻 + 窗口」（续期只往后延）。
    // 窗口不短于票的最长有效期（配置下限），所以手里还有票的设备一定还占着名额。
    const slot = store.claimDeviceSlot(otid, keyIdStr, nowMs + cfg.subscriptionDeviceWindowSeconds * 1000, nowMs, cfg.subscriptionMaxDevices);
    if (!slot.ok) {
      throw new RelayError(429, 'subscription_device_limit', '这笔订阅最近用过的设备数到顶了', {
        retryAfterSeconds: Math.ceil(slot.retryAfterMs / 1000),
        extra: { limit: cfg.subscriptionMaxDevices },
      });
    }
    // 上游：票上只在千问时写 `up`（没有 = Anthropic），所以总开关关着时发出的票与以前逐字节相同。
    const upstream = upstreamForSubscription(c.get('reqId'), otid, verified);
    noteUpstream(c.get('log'), upstream);
    const { token, claims } = signSession(
      cfg.sessionSecret,
      { sub: keyIdStr, env: device.environment, otid, gen, ...(upstream === 'qwen' ? { up: 'qwen' as const } : {}) },
      nowSec,
      expSec,
    );
    return c.json({
      token,
      token_type: 'Bearer',
      expires_in: claims.exp - nowSec,
      expires_at: new Date(claims.exp * 1000).toISOString(),
      // App 用它校正自己的钟（逐请求签名里的时间戳按服务器的钟算，PROTOCOL §8.0）。
      server_time: nowMs,
      // 这张票走哪家上游：`us` = Anthropic 那一路（与 INFERENCE_GEO 无关），`cn` = 通义千问（北京）。总是带（总开关关着也带 `us`）；旧 App 忽略这一格。
      upstream_region: upstream === 'qwen' ? 'cn' : 'us',
    });
  });

  // ---- POST /v1/appstore/notifications（苹果的服务器通知 V2）----
  // 没有别的鉴权：只信验过证书链与签名的 signedPayload。通知只收紧、不放行（见 appstore/notifications.ts）。
  app.post('/v1/appstore/notifications', async (c) => {
    if (!deps.appStoreRootCa) throw new RelayError(503, 'relay_misconfigured', '服务器没有配置苹果根证书');
    const { value } = await readJson(c, NOTIFICATION_MAX_BODY_BYTES);
    if (!isObj(value) || typeof value.signedPayload !== 'string') {
      throw new RelayError(400, 'invalid_request', '请求体必须是 {"signedPayload":"…"}');
    }
    let n;
    try {
      n = decodeNotification(value.signedPayload, deps.appStoreRootCa, new Date(now()), subscriptionExpectations);
    } catch (e) {
      if (e instanceof JwsError) {
        logger.warn({ event: 'notification_rejected', req_id: c.get('reqId'), detail: e.message });
        throw new RelayError(400, 'notification_invalid', '通知没有通过校验');
      }
      if (e instanceof SubscriptionReject) {
        logger.warn({ event: 'notification_rejected', req_id: c.get('reqId'), code: e.code, detail: e.detail });
        throw e.code === 'subscription_sandbox_rejected'
          ? new RelayError(403, 'subscription_sandbox_rejected', '沙盒环境的通知，本服务不收')
          : new RelayError(403, 'notification_invalid', '通知没有通过校验');
      }
      throw e;
    }
    const t = now();
    const sub = n.originalTransactionId ? subHash(n.originalTransactionId) : undefined;
    if (sub) c.get('log').sub = sub;
    // 去重与生效放在一个事务里：要么都记下，要么都没发生（苹果会重投）。
    const fresh = store.transaction(() => {
      if (!store.markNotificationSeen(n.uuid, t, n.type, n.subtype)) return false;
      const otid = n.originalTransactionId;
      if (!otid) return true;
      switch (n.effect) {
        case 'revoke':
          store.tightenSubscription(otid, n.environment, 'revoked', t, n.type);
          break;
        case 'expire':
          store.tightenSubscription(otid, n.environment, 'expired', t, n.type);
          break;
        case 'billing_retry':
          store.tightenSubscription(otid, n.environment, 'billing_retry', t, n.type);
          break;
        case 'grace':
          store.noteSubscriptionNotification(otid, n.environment, t, n.type, { status: 'grace' });
          break;
        case 'auto_renew_off':
          store.noteSubscriptionNotification(otid, n.environment, t, n.type, { autoRenew: false });
          break;
        case 'auto_renew_on':
          store.noteSubscriptionNotification(otid, n.environment, t, n.type, { autoRenew: true });
          break;
        case 'none':
          store.noteSubscriptionNotification(otid, n.environment, t, n.type);
          break;
      }
      return true;
    });
    if (!fresh) return c.json({ ok: true, duplicate: true });
    // type / subtype 来自验过签名的通知，且只可能是大写字母、数字、下划线（decodeNotification 核过）。
    logger.info({ event: 'appstore_notification', req_id: c.get('reqId'), sub, code: n.effect, detail: n.subtype ? `${n.type}/${n.subtype}` : n.type });
    return c.json({ ok: true });
  });

  // ---- 鉴权 ----
  const authenticate = (c: Context<{ Variables: Vars }>): Caller => {
    const h = c.req.header('authorization') ?? '';
    const m = /^Bearer\s+(\S+)$/i.exec(h);
    if (!m) throw new RelayError(401, 'unauthorized', '缺少 Authorization: Bearer 令牌');
    const token = m[1]!;
    if (cfg.devBypassToken && safeEqualString(token, cfg.devBypassToken)) {
      c.get('log').auth = 'bypass';
      c.get('log').dev = devHash(DEV_BYPASS_DEVICE);
      noteUpstream(c.get('log'), cfg.devBypassUpstream ?? 'anthropic');
      return { deviceId: DEV_BYPASS_DEVICE, auth: 'bypass' };
    }
    const check = verifySession(cfg.sessionSecret, token, Math.floor(now() / 1000));
    if (!check.ok) {
      throw check.reason === 'expired'
        ? new RelayError(401, 'token_expired', '会话令牌已过期，请重新换取')
        : new RelayError(401, 'token_invalid', '会话令牌无效');
    }
    const claims = check.claims;
    const device = store.getDevice(claims.sub);
    c.get('log').dev = devHash(claims.sub);
    c.get('log').sub = subHash(claims.otid);
    c.get('log').auth = 'session';
    noteUpstream(c.get('log'), upstreamOf(claims));
    if (!device) throw new RelayError(403, 'device_unknown', '这台设备没有登记');
    if (device.revoked) throw new RelayError(403, 'device_revoked', '这台设备已被停用');
    // 票绑着订阅的「代」：退款 / 撤销 / 到期的通知来过（代数变了），或服务器已经不认识这笔订阅，这张票就是废的。
    // 一律回 token_invalid 让 App 重新握手——订阅现在到底怎样，由握手时苹果的回答说了算。
    const sub = store.getSubscription(claims.otid);
    if (!sub || sub.sessionGen !== claims.gen) throw new RelayError(401, 'token_invalid', '会话令牌已作废');
    // 每张票都是在记下这一期之后才发的（RS2）：这一行没记着这一期 = 不是这一版的握手发的票，同样作废（重握手时记上），
    // 免得每期限额在「不知道是哪一期」的时候被绕过去。
    if (sub.periodStartMs === undefined || sub.periodEndMs === undefined) throw new RelayError(401, 'token_invalid', '会话令牌已作废');
    // 沙盒开关关着时，绑在沙盒订阅上的票一律不认（RULINGS F8-47）：开关开着那几天发出去的票，关掉开关重启之后当场作废，
    // 不让它活到过期。同样回 token_invalid——App 重握手，握手那头自然落 subscription_sandbox_rejected。
    if (sub.environment !== 'Production' && !cfg.appStoreAllowSandbox) {
      logger.warn({ event: 'sandbox_ticket_rejected', req_id: c.get('reqId'), dev: devHash(claims.sub), sub: subHash(claims.otid), detail: '沙盒订阅的票，本服务的沙盒开关关着' });
      throw new RelayError(401, 'token_invalid', '会话令牌已作废');
    }
    // 千问的票，而服务器现在没开千问（总开关关了、重启之后）：作废。App 重握手，拿到的 `upstream_region` 是 `us`。
    if (upstreamOf(claims) === 'qwen' && !qwenAvailable) {
      logger.warn({ event: 'qwen_ticket_rejected', req_id: c.get('reqId'), dev: devHash(claims.sub), sub: subHash(claims.otid), detail: '千问的票，本服务的千问总开关关着' });
      throw new RelayError(401, 'token_invalid', '会话令牌已作废');
    }
    return { deviceId: claims.sub, auth: 'session', token, device, claims };
  };

  /**
   * 逐请求签名（PROTOCOL §8.0）：这次请求必须带着绑在票上的那把设备钥匙的签名，签的是「方法、路径、请求体摘要、票的摘要、时间戳」。
   * 别的设备拿到票签不出来；改了请求体、换了票、隔久了再发、原样重放，都过不了。
   */
  const verifyRequestSignature = (c: Context<{ Variables: Vars }>, caller: Extract<Caller, { auth: 'session' }>, raw: Buffer) => {
    const reject = (detail: string): never => {
      logger.warn({ event: 'request_signature_rejected', req_id: c.get('reqId'), dev: devHash(caller.deviceId), detail });
      throw new RelayError(401, 'request_signature_invalid', '请求签名没有通过');
    };
    const assertionB64 = c.req.header(HEADER_ASSERTION);
    const timestampRaw = c.req.header(HEADER_TIMESTAMP);
    const timestamp = parseTimestamp(timestampRaw);
    if (!assertionB64 || timestampRaw === undefined || timestamp === undefined) return reject('缺签名头或时间戳头');
    if (Math.abs(now() - timestamp) > cfg.requestSignatureMaxSkewSeconds * 1000) return reject('时间戳超出允许的偏差');
    if (assertionB64.length > 24 * 1024 || !/^[A-Za-z0-9+/_-]+={0,2}$/.test(assertionB64)) return reject('签名头不是合法 base64');
    let counter: number;
    try {
      ({ counter } = verifyAssertion({
        assertion: Buffer.from(assertionB64, 'base64'),
        clientData: requestClientData('POST', KEEPER_PATH, raw, caller.token, timestampRaw),
        publicKeySpkiDer: caller.device.publicKeySpkiDer,
        previousCounter: caller.device.counter,
        appId: cfg.appId,
      }));
    } catch (e) {
      if (e instanceof AttestError) return reject(e.message);
      throw e;
    }
    // 计数器只进不退（并发下也是）：同一份签名第二次来，这里就过不去。
    if (!store.advanceCounter(caller.deviceId, counter, now())) return reject('计数器没有递增');
  };

  /**
   * 每笔订阅每一期的花费（RULINGS F9-53：$3，一期跟这笔订阅的续费日走，首月免费那一期同样；千问那一路的上限可以单独配，见 subscriptionBudgetsMicroUsd）。到顶 ⇒ 429 subscription_period_quota_exceeded。
   * 有下一次续费日（苹果说订着、自动续开着）才带 `resets_at` = 这一期的结束时刻（ISO），同时带 Retry-After；
   * 自动续关着 / 不知道开没开 / 宽限期里，没有下一次续费日，不带（App 只说前半句）。
   * 花费是转发之后才记的，所以到顶前的最后那一次请求会多放过去（PROTOCOL §8.5）。
   */
  const checkPeriodBudget = (otid: string, t: number, budgetMicroUsd: number) => {
    const sub = store.getSubscription(otid); // 现读：验票之后又读了请求体，这期间别的设备的请求可能刚记了账
    if (!sub) throw new RelayError(401, 'token_invalid', '会话令牌已作废');
    if (sub.periodCostMicroUsd < budgetMicroUsd) return;
    const end = sub.periodEndMs;
    const renews = sub.status === 'active' && sub.autoRenew === true && end !== undefined && end > t;
    throw new RelayError(
      429,
      'subscription_period_quota_exceeded',
      '这笔订阅这一期的额度用完了',
      renews ? { retryAfterSeconds: Math.ceil((end - t) / 1000), extra: { resets_at: new Date(end).toISOString() } } : {},
    );
  };

  // ---- POST /v1/keeper/messages ----
  app.post(KEEPER_PATH, async (c) => {
    const caller = authenticate(c);
    const log = c.get('log');
    const raw = await readBody(c);
    // 先验签名，再解析：没签过名的内容不进 JSON 解析器。开发旁路没有设备钥匙，不验（它只在非生产配置下存在）。
    if (caller.auth === 'session') verifyRequestSignature(c, caller, raw);
    const bytes = raw.length;
    const req = sanitizeKeeperBody(parseJson(raw));
    log.route = req.route;
    log.stream = req.stream;
    if (req.stripped.length) c.header('X-Relay-Stripped', req.stripped.join(','));

    // 限速 → 并发 → 订阅这一期的花费 → 设备日额度 → 订阅日额度（花费 + 次数 / token）→ 全局预算。旁路流量走一份单独的小配额、不记在任何订阅名下。
    const otid = caller.auth === 'session' ? caller.claims.otid : undefined;
    // 上游：按票（开发旁路按配置）定，不再问苹果。
    const upstream: Upstream = caller.auth === 'session' ? upstreamOf(caller.claims) : (cfg.devBypassUpstream ?? 'anthropic');
    const dailyRequests = caller.auth === 'bypass' ? cfg.devBypassDailyRequests : cfg.deviceDailyRequests;
    const dailyTokens = caller.auth === 'bypass' ? cfg.devBypassDailyTokens : cfg.deviceDailyTokens;
    const t = now();
    const wait = deviceLimiter.hit(caller.deviceId, t);
    if (wait) throw new RelayError(429, 'rate_limited', '请求太频繁', { retryAfterSeconds: wait });
    if (!concurrency.tryAcquire(caller.deviceId)) {
      throw new RelayError(429, 'too_many_concurrent', '同时进行的请求太多', { retryAfterSeconds: 1 });
    }
    let released = false;
    const release = () => {
      if (!released) {
        released = true;
        concurrency.release(caller.deviceId);
      }
    };

    // 总时限：从这里起（含硬闸计数、SDK 重试、转发、SSE 全程）不超过 UPSTREAM_TIMEOUT_MS；客户端断开也立即中止。
    const abort = new AbortController();
    let abortCause: 'deadline' | 'client' | undefined;
    const deadline = setTimeout(() => {
      abortCause ??= 'deadline';
      abort.abort();
    }, cfg.upstreamTimeoutMs);
    const onClientAbort = () => {
      abortCause ??= 'client';
      abort.abort();
    };
    c.req.raw.signal?.addEventListener('abort', onClientAbort);
    const cleanup = () => {
      clearTimeout(deadline);
      c.req.raw.signal?.removeEventListener('abort', onClientAbort);
      release();
    };
    const mapError = (e: unknown): RelayError => {
      if (abortCause === 'client') return new RelayError(499, 'client_closed', '客户端已断开');
      if (abortCause === 'deadline') return new RelayError(504, 'upstream_timeout', '上游超时', { retryAfterSeconds: 10 });
      return mapUpstreamError(e);
    };

    let handedToStream = false;
    try {
      const day = utcDay(t);
      const untilMidnight = secondsUntilUtcMidnight(t);
      // 每期限额排在所有日额度前面：期限更久，同时到顶时先说它（不然会说「明天再来」，明天来了还是不行）。
      const budgets = subscriptionBudgetsMicroUsd(upstream);
      if (otid !== undefined) checkPeriodBudget(otid, t, budgets.period);
      const usage = store.getDeviceUsage(caller.deviceId, day);
      if (usage.requests >= dailyRequests) {
        throw new RelayError(429, 'quota_requests_exceeded', '今天的请求次数用完了', { retryAfterSeconds: untilMidnight });
      }
      if (usage.tokens >= dailyTokens) {
        throw new RelayError(429, 'quota_tokens_exceeded', '今天的 token 额度用完了', { retryAfterSeconds: untilMidnight });
      }
      if (otid !== undefined) {
        // 每笔订阅每天：几台设备合在一起算。花费那一道是 RULINGS F9-53 的「每天 $1」；次数 / token 两道（F8-46 第 5 层）留着当外圈。
        // 三道同一个码、同一句「今天的次数用完了」。
        const subUsage = store.getSubscriptionUsage(otid, day);
        if (
          subUsage.costMicroUsd >= budgets.daily ||
          subUsage.requests >= cfg.subscriptionDailyRequests ||
          subUsage.tokens >= cfg.subscriptionDailyTokens
        ) {
          throw new RelayError(429, 'subscription_quota_exceeded', '这笔订阅今天的用量用完了', { retryAfterSeconds: untilMidnight });
        }
      }
      if (store.getGlobalCostMicroUsd(day) >= Math.round(cfg.globalDailyBudgetUsd * 1_000_000)) {
        throw new RelayError(503, 'budget_exhausted', '服务今天的预算用完了', { retryAfterSeconds: untilMidnight });
      }
      store.addDeviceRequest(caller.deviceId, day);
      if (otid !== undefined) store.addSubscriptionRequest(otid, day);

      // 千问分支：在「记一次请求」之后、Anthropic 的硬闸之前分出去（整段胶水在下面的 forwardQwen；Anthropic 的硬闸、转发一行没动）。
      if (upstream === 'qwen') return await forwardQwen({ c, req, bytes, caller, otid, day, abort, abortCause: () => abortCause, cleanup, log });

      // 硬闸：两个触发条件，任一成立就先数 token（数不成就不转发——宁可不答，不冒越线的险）：
      // ① 请求体字节数 ≥ COUNT_TOKENS_ABOVE_BYTES（内容只剩纯文本类块，字节数是 token 数的上界）；
      // ② 同一会话上一次响应结束时的上下文规模 ≥ COUNT_TOKENS_ABOVE_CONTEXT_TOKENS（盖住思考签名这类字节估不准的部分）。
      const convKey = req.route === 'tools' && req.conversationId ? `${caller.deviceId}|${req.conversationId}` : undefined;
      const remembered = convKey ? conversations.get(convKey, t) : undefined;
      const gate =
        bytes >= cfg.countTokensAboveBytes
          ? 'bytes'
          : remembered !== undefined && remembered >= cfg.countTokensAboveContextTokens
            ? 'context'
            : undefined;
      let counted: number | undefined;
      if (gate) {
        log.gate = gate;
        try {
          const res = await anthropic.beta.messages.countTokens(buildCountParams(cfg, req), { signal: abort.signal });
          counted = res.input_tokens;
          if (res.context_management?.original_input_tokens !== undefined) {
            log.counted_original_tokens = res.context_management.original_input_tokens;
          }
        } catch (e) {
          throw mapError(e);
        }
        log.counted_tokens = counted;
        c.header('X-Relay-Prompt-Tokens', String(counted));
        if (counted > cfg.maxPromptTokens) {
          throw new RelayError(422, 'context_too_large', '这段对话太长了，请新开一段', {
            extra: { prompt_tokens: counted, limit: cfg.maxPromptTokens },
          });
        }
      }
      // 客户端在计数的路上就走了（或者总时限已经到点）：请求还没发给上游，到此为止、不记账（审查清单 E1：没调到上游的不多记）。
      if (abort.signal.aborted) throw mapError(undefined);

      const meter = new RequestMeter(store, cfg.prices, caller.deviceId, day, otid, {
        maxOutputTokens: cfg.routes[req.route].maxTokens,
        // 连 message_start 都没收到、又要记时，输入按多少记（E1）：量过就用量的数；没量就按请求体字节数（内容块只剩纯文本类，1 token 至少 1 字节，
        // 与硬闸同一个推理；思考签名这类字节估不准的，tools 路线拿上一轮记下的会话规模兜着——会话规模只记真的用量，见 record），都不超过硬闸。
        inputEstimate: Math.min(cfg.maxPromptTokens, counted ?? Math.max(bytes, remembered ?? 0)),
        outputTokensPerSecond: cfg.maxOutputTokensPerSecond,
        now,
      });
      const stream = anthropic.beta.messages.stream(buildUpstreamParams(cfg, req), { signal: abort.signal });
      // 不让 SDK 在没人监听时把错误抛成未处理的 rejection。
      stream.on('error', () => {});
      // 上游一发出 message_start 就先记输入侧——之后无论怎么结束，这部分已经计费。
      // 同一个事件里 usage.inference_geo 报这次实际在哪儿运行：记下来，settle 时写日志（中止的请求也有）。
      let startGeo: string | null | undefined;
      stream.on('streamEvent', (ev) => {
        if (ev.type === 'message_start') {
          startGeo = ev.message.usage.inference_geo;
          meter.onStart(ev.message.usage);
        }
      });
      // 连 message_start 都没收到就结束的，记不记——按「谁结束的」分（第四轮 W6，对方复查之后总控定的）：
      //  · 客户端断开 ⇒ 不记（对方用提示词缓存当旁证：发出 0.15 / 0.4 秒后断开的请求，上游没处理完输入）；
      //  · 上游明确回了错、根本没连上（`upstreamDeclined`）⇒ 不记；
      //  · 我们自己的总时限到点（上游一直没有任何事件）、SDK 超时、解析错 ⇒ 记（上游可能已经在算）。
      // `err`：没拿到最终 message 时抛的错（不给 = 我们这头断的，例如写给客户端失败——那时一定收到过 message_start，用不上这一条）。
      const chargeUnstarted = (err: unknown) => abortCause !== 'client' && !(err !== undefined && upstreamDeclined(err));
      let geoNoted = false;
      const settle = (message: Anthropic.Beta.BetaMessage | undefined, err?: unknown) => {
        // 运行地点先记（记账那一步万一抛了，日志里至少有它）；最终 message 报了就用它，没报沿用 message_start 的。
        if (!geoNoted) {
          geoNoted = true;
          noteGeo(c.get('reqId'), log, message?.usage?.inference_geo ?? startGeo);
        }
        const r = message ? meter.finish(message.usage) : meter.abort(stream.currentMessage, chargeUnstarted(err));
        if (r) record(r, message, log, convKey);
      };

      if (!req.stream) {
        try {
          const message = await stream.finalMessage();
          settle(message);
          return c.json(toWireMessage(message));
        } catch (e) {
          settle(undefined, e);
          throw mapError(e);
        } finally {
          cleanup();
        }
      }

      // SSE 透传：先等到第一个事件再回 200，这样连接期的错误还能用正常的 HTTP 状态码回。
      const it = stream[Symbol.asyncIterator]();
      let first: IteratorResult<unknown>;
      try {
        first = await it.next();
      } catch (e) {
        settle(undefined, e);
        cleanup();
        throw mapError(e);
      }
      c.set('deferLog', true);
      handedToStream = true;
      const started = performance.now();
      return streamSSE(c, async (sse) => {
        const ping = setInterval(() => {
          sse.writeSSE({ event: 'ping', data: '{"type":"ping"}' }).catch(() => {});
        }, SSE_PING_MS);
        let status = 200;
        let settled = false;
        let failure: unknown; // 流中途抛的错（没有 = 我们这头断的）：settle 拿它判上游被调到没有
        try {
          let cur = first;
          while (!cur.done) {
            const ev = cur.value as { type: string };
            await sse.writeSSE({ event: ev.type, data: JSON.stringify(ev) });
            cur = await it.next();
          }
          const message = await stream.finalMessage();
          settle(message);
          settled = true;
        } catch (e) {
          failure = e;
          const err = mapError(e);
          status = err.status;
          log.code = err.code;
          if (err.opts.upstreamStatus !== undefined) log.upstream_status = err.opts.upstreamStatus;
          if (err.opts.upstreamType !== undefined) log.upstream_type = err.opts.upstreamType;
          await sse
            .writeSSE({ event: 'error', data: JSON.stringify({ type: 'error', ...errorBody(err, c.get('reqId')) }) })
            .catch(() => {});
        } finally {
          clearInterval(ping);
          try {
            if (!settled) {
              abort.abort(); // 写给客户端失败（断开）时，确保上游也停下
              settle(undefined, failure);
            }
          } catch (e) {
            // 补记这一笔时库写不进去：吞掉、记一条（不带错误原文），下面的收尾照做。原来这里一抛，cleanup 和这一行日志都不跑，
            // 这台设备的并发名额就一直占着（审查清单 E3 第二项，第四轮 W6）。
            logger.error({ event: 'meter_failed', req_id: c.get('reqId'), detail: e instanceof Error ? e.name : 'unknown' });
          } finally {
            cleanup();
            logger.request({
              req_id: c.get('reqId'),
              path: KEEPER_PATH,
              status,
              ms: Math.round(performance.now() - started),
              ...log,
            });
          }
        }
      });
    } catch (e) {
      if (!handedToStream) cleanup();
      throw e;
    }
  });

  interface QwenCall {
    c: Context<{ Variables: Vars }>;
    req: KeeperRequest;
    bytes: number;
    caller: Caller;
    otid: string | undefined;
    day: string;
    abort: AbortController;
    abortCause: () => 'deadline' | 'client' | undefined;
    /** 并发名额 / 总时限计时器 / 客户端断开监听的收尾（幂等；掌柜端点那头 Anthropic 路用的是同一个）。 */
    cleanup: () => void;
    log: Partial<RequestLogFields>;
  }

  /**
   * 千问这一路的整段胶水（设计稿 B2；领班定的几条在 PROTOCOL §8）：在「记一次请求」之后被调，替掉 Anthropic 的「硬闸 → 记账 → 转发 → 回包」：
   *  1. 硬闸（**不调计数接口**，千问没有）：请求体字节 ≥ QWEN_MAX_PROMPT_BYTES ⇒ 422（`prompt_bytes` / `limit_bytes`，日志 gate:'bytes'）；
   *     tools 路线同会话记着的规模 ≥ QWEN_MAX_PROMPT_TOKENS ⇒ 422（`prompt_tokens` / `limit`，gate:'context'）。不设 X-Relay-Prompt-Tokens。
   *  2. 记账：千问的美元价目；补记上界 = 路线 max_tokens ＋ 思考的那一份；输入估算 = min(QWEN_MAX_PROMPT_BYTES, max(请求体字节, 会话记忆))。
   *  3. 转发（非 beta 的 stream，一律先收整条）；总时限 / 客户端断开 / 并发名额的收尾与 Anthropic 路是同一套（调用方传进来的 abort / cleanup）。
   *  4. 内容审查拦截（任一种错误体形状、流里的 error 事件）⇒ **200 合成拒答**，日志 code=upstream_content_blocked、stop=refusal；记不记账照现有规则
   *     （没收到 message_start 就被拦 ⇒ 不记；收到之后被拦 ⇒ 按中止补记那一档记）。
   *  5. 其余上游错误 ⇒ mapQwenError，照常回 JSON 错误。成功 ⇒ 剥掉 thinking 块再回；`"stream": true` 回合成的 SSE（回包之前的错误都在上面，不会有 SSE 里的 error 事件）。
   * 返回时 cleanup 已经调过（合成的 SSE 写给客户端不再需要总时限与并发名额）。
   */
  async function forwardQwen(k: QwenCall): Promise<Response> {
    const { c, req, bytes, caller, otid, day, abort, log } = k;
    const q = cfg.qwen;
    const client = deps.qwen;
    const prices = q.prices;
    // 没有客户端 / 没有汇率（开着总开关时配置已保证有；这里是最后一道）：拒绝，绝不按 0 价记账。
    if (!client || !prices) throw new RelayError(503, 'relay_misconfigured', '服务器没有配置千问上游');
    const t = now();
    const mapQwen = (e: unknown): RelayError => {
      const cause = k.abortCause();
      if (cause === 'client') return new RelayError(499, 'client_closed', '客户端已断开');
      if (cause === 'deadline') return new RelayError(504, 'upstream_timeout', '上游超时', { retryAfterSeconds: 10 });
      return mapQwenError(e);
    };

    // 1. 硬闸：不数 token，按请求体字节与同会话上一轮的真实规模卡（只封成本，千问上下文 100 万）。
    const convKey = req.route === 'tools' && req.conversationId ? `${caller.deviceId}|${req.conversationId}` : undefined;
    const remembered = convKey ? conversations.get(convKey, t) : undefined;
    if (bytes >= q.maxPromptBytes) {
      log.gate = 'bytes';
      throw new RelayError(422, 'context_too_large', '这段对话太长了，请新开一段', { extra: { prompt_bytes: bytes, limit_bytes: q.maxPromptBytes } });
    }
    if (remembered !== undefined && remembered >= q.maxPromptTokens) {
      log.gate = 'context';
      throw new RelayError(422, 'context_too_large', '这段对话太长了，请新开一段', { extra: { prompt_tokens: remembered, limit: q.maxPromptTokens } });
    }
    // 客户端在这之前就走了（或者总时限已经到点）：请求还没发给上游，到此为止、不记账。
    if (abort.signal.aborted) throw mapQwen(undefined);

    // 2. 记账。
    const meter = new RequestMeter(store, prices, caller.deviceId, day, otid, {
      maxOutputTokens: qwenMaxOutputTokens(q, req.route),
      inputEstimate: Math.min(q.maxPromptBytes, Math.max(bytes, remembered ?? 0)),
      outputTokensPerSecond: cfg.maxOutputTokensPerSecond,
      now,
    });

    // 3. 转发。KeeperRequest 的参数是 Beta 类型、SDK 非 beta 的 message / usage 是另一套类型：JSON 形状一样，meter 吃 Beta 的，这里在边界转换。
    const stream = client.messages.stream(buildQwenParams(q, req), { signal: abort.signal });
    stream.on('error', () => {}); // 不让 SDK 在没人监听时把错误抛成未处理的 rejection
    stream.on('streamEvent', (ev) => {
      if (ev.type === 'message_start') meter.onStart(ev.message.usage as unknown as Anthropic.Beta.BetaUsage);
    });
    // 连 message_start 都没收到就结束的，记不记：与 Anthropic 路同一条规则（客户端断开 / 上游明确回了错 ⇒ 不记；总时限到点、SDK 超时这类 ⇒ 记）。
    const chargeUnstarted = (err: unknown) => k.abortCause() !== 'client' && !(err !== undefined && upstreamDeclined(err));
    const settle = (message: Anthropic.Message | undefined, err?: unknown) => {
      log.geo = QWEN_GEO_LABEL; // 常量：运行地点由接入点（北京）决定，不是回包报的；inference_geo_mismatch 只对 Anthropic 路
      const r = message
        ? meter.finish(message.usage as unknown as Anthropic.Beta.BetaUsage)
        : meter.abort(stream.currentMessage as unknown as Anthropic.Beta.BetaMessage | undefined, chargeUnstarted(err));
      if (r) record(r, message as unknown as Anthropic.Beta.BetaMessage | undefined, log, convKey, { limit: q.maxPromptTokens, name: 'QWEN_MAX_PROMPT_TOKENS' });
    };

    let wire: QwenWireMessage;
    try {
      try {
        const message = await stream.finalMessage();
        settle(message);
        wire = toQwenWireMessage(message);
      } catch (e) {
        settle(undefined, e);
        // 内容审查拦截：回 200 合成拒答（不是错误；App 现成的拒答落点接得住）。我们自己中止的（客户端断开 / 总时限）不算。
        if (!k.abortCause() && isQwenContentBlocked(e)) {
          const mapped = mapQwenError(e);
          log.code = 'upstream_content_blocked';
          log.stop = 'refusal';
          if (mapped.opts.upstreamStatus !== undefined) log.upstream_status = mapped.opts.upstreamStatus;
          if (mapped.opts.upstreamType !== undefined) log.upstream_type = mapped.opts.upstreamType;
          wire = syntheticRefusal(q.model);
        } else {
          if (isQwenBillingProblem(e)) {
            logger.warn({ event: 'qwen_billing_problem', req_id: c.get('reqId'), detail: '千问上游回 403（欠费 / 免费额度用完）：部署者要处理，充值或换付费方案' });
          }
          throw mapQwen(e);
        }
      }
    } finally {
      k.cleanup();
    }
    // 4. 回包：一律先收整条、剥掉 thinking 之后再回；stream:true 回合成的 SSE。
    if (!req.stream) return c.json(wire);
    return streamSSE(c, async (sse) => {
      try {
        for (const ev of toQwenSseEvents(wire)) await sse.writeSSE({ event: ev.event, data: JSON.stringify(ev.data) });
      } catch {
        // 写给客户端失败（断开）：上游早就收完了，没有要中止的，也没有要补记的。
      }
    });
  }

  /**
   * SDK 的 finalMessage() 会在顶层多挂一个 parsed_output（结构化输出的解析结果，上游并没有这个字段）。
   * 去掉它，回给 App 的就是上游原样的 message。content 里的块 SDK 只加了不可枚举属性，序列化时本来就不出现。
   */
  function toWireMessage(message: Anthropic.Beta.BetaMessage): Anthropic.Beta.BetaMessage {
    const { parsed_output: _sdkOnly, ...wire } = message as Anthropic.Beta.BetaMessage & { parsed_output?: unknown };
    return wire;
  }

  /**
   * 上游回包报的运行地点写进请求日志的 geo（过 sanitizeGeo；没报就不写）。配置要求 us、回包报了别的值：记一条告警，不拦请求
   * （钱已经花了、答案照常回给 App）。配置是 global 时不告警。每个请求最多调一次（调用方管）。
   */
  function noteGeo(reqId: string, log: Partial<RequestLogFields>, reported: string | null | undefined) {
    const geo = sanitizeGeo(reported);
    if (geo === undefined) return;
    log.geo = geo;
    if (cfg.inferenceGeo === 'us' && geo !== 'us') {
      logger.warn({ event: 'inference_geo_mismatch', req_id: reqId, geo, detail: '上游回包报的运行地点不是 us（INFERENCE_GEO=us）' });
    }
  }

  /** 把记账结果写进日志、会话记忆；顺带查硬闸有没有漏。 */
  function record(
    r: MeterResult,
    message: Anthropic.Beta.BetaMessage | undefined,
    log: Partial<RequestLogFields>,
    convKey: string | undefined,
    hardGate: { limit: number; name: string } = { limit: cfg.maxPromptTokens, name: 'MAX_PROMPT_TOKENS' }, // 千问那一路比它自己的 QWEN_MAX_PROMPT_TOKENS
  ) {
    log.in_tok = r.inputTokens;
    log.out_tok = r.outputTokens;
    log.cache_r = r.cacheReadTokens;
    log.cache_w = r.cacheWriteTokens;
    log.compactions = r.compactions;
    log.cost_usd = Math.round(r.costUsd * 1_000_000) / 1_000_000;
    if (r.estimated) log.est = true;
    if (message?.stop_reason) log.stop = message.stop_reason;
    // 会话规模只记真的用量（第四轮 W6，对方复查的问题 1）：估算的那一笔（中止的请求，App 也不会把它接进历史）写进去的话，
    // 下一次断开的输入估算就成了「这一笔的输入 + 估的输出」，一次比一次大，过了 60,000 这段对话之后每句都先数一次 token。
    if (convKey && !r.estimated) conversations.set(convKey, r.contextTokens, now());
    const prompt = r.inputTokens + r.cacheReadTokens + r.cacheWriteTokens;
    if (prompt > hardGate.limit) {
      logger.warn({ event: 'hard_gate_miss', detail: `一次转发的输入超过了 ${hardGate.name}`, n_prompt_tokens: prompt });
    }
  }

  function sweep() {
    // 定时清理出错不能打崩进程：吞掉并记一条（不带错误原文）。
    try {
      const t = now();
      const keep = [utcDay(t), utcDay(t - 86_400_000)];
      store.purgeExpired(t, keep);
      // 数据保留期（设备 90 天没来、订阅到期或退款后 90 天，天数可配）：到期的行在这里删。日志只记数量，不带 key id / 交易号 / hash。
      const purged = store.purgeStaleRecords(t, cfg.deviceRetentionDays * 86_400_000, cfg.subscriptionRetentionDays * 86_400_000);
      if (purged.devices > 0 || purged.subscriptions > 0) {
        logger.info({ event: 'retention_purged', n_devices: purged.devices, n_subscriptions: purged.subscriptions });
      }
      deviceLimiter.sweep(t);
      sessionDeviceLimiter.sweep(t);
      sessionSubscriptionLimiter.sweep(t);
      conversations.sweep(t);
    } catch (e) {
      logger.error({ event: 'sweep_failed', detail: e instanceof Error ? e.name : 'unknown' });
    }
  }

  return { app, sweep };
}

export type { KeeperRequest };

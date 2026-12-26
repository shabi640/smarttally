// SQLite 落盘：设备公钥与计数器、一次性挑战、每台设备每天的用量、全局每天的花费；
// 订阅（原始交易号、状态、票的代数、眼下这一期的起止与花费）、每笔订阅在用的设备、每笔订阅每天的用量与花费、收到过的苹果通知。
// 用 Node 自带的 node:sqlite（零依赖）。不存任何对话内容。

import { DatabaseSync } from 'node:sqlite';
import { mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import type { AttestEnv } from './config.js';

export interface DeviceRow {
  keyId: string;
  publicKeySpkiDer: Buffer;
  counter: number;
  environment: AttestEnv;
  revoked: boolean;
}

export interface DeviceUsage {
  requests: number;
  tokens: number;
}

/** 服务器上记的订阅状态。能不能用不看它（看的是票的代数 + 建会话时苹果的回答）；它用来给被作废的票回对的错误码、给运维看。 */
export type SubscriptionStatus = 'active' | 'grace' | 'billing_retry' | 'expired' | 'revoked' | 'unknown';

export interface SubscriptionRow {
  otid: string;
  environment: string;
  status: SubscriptionStatus;
  /** 票的代数：收紧类的通知每来一条加一，票上的代数对不上就作废。 */
  sessionGen: number;
  accessUntilMs: number | undefined;
  autoRenew: boolean | undefined;
  /** 眼下这一期（RULINGS F9-53）：苹果回的那笔最新交易的 purchaseDate → expiresDate。建会话问完苹果时记；没问过 = undefined。 */
  periodStartMs: number | undefined;
  periodEndMs: number | undefined;
  /** 这一期已经花了多少（微美元，与全局日预算同一套单价）。换了一期从零记。 */
  periodCostMicroUsd: number;
}

/** 每笔订阅每天的用量：请求数、token 数，外加估算的花费（微美元）。 */
export interface SubscriptionUsage extends DeviceUsage {
  costMicroUsd: number;
}

/** 这一期的起止（毫秒）。 */
export interface SubscriptionPeriod {
  startMs: number;
  endMs: number;
}

/** 通知的去重记录留多久（工程取值：比苹果重投的时间窗宽得多即可；过了这个期限的旧通知再来，也只会收紧、不会放行）。 */
export const NOTIFICATION_DEDUP_RETENTION_MS = 30 * 86_400_000;

const SCHEMA = `
CREATE TABLE IF NOT EXISTS devices (
  key_id TEXT PRIMARY KEY,
  public_key BLOB NOT NULL,
  counter INTEGER NOT NULL,
  environment TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  revoked INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS used_challenges (
  challenge TEXT PRIMARY KEY,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS registrations (
  day TEXT PRIMARY KEY,
  n INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS device_usage (
  key_id TEXT NOT NULL,
  day TEXT NOT NULL,
  requests INTEGER NOT NULL DEFAULT 0,
  tokens INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (key_id, day)
);
CREATE TABLE IF NOT EXISTS global_usage (
  day TEXT PRIMARY KEY,
  requests INTEGER NOT NULL DEFAULT 0,
  cost_microusd INTEGER NOT NULL DEFAULT 0,
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS subscriptions (
  otid TEXT PRIMARY KEY,
  environment TEXT NOT NULL,
  status TEXT NOT NULL,
  session_gen INTEGER NOT NULL DEFAULT 0,
  access_until INTEGER,
  auto_renew INTEGER,
  last_checked_at INTEGER,
  last_notification_at INTEGER,
  last_notification_type TEXT,
  updated_at INTEGER NOT NULL,
  period_start INTEGER,
  period_end INTEGER,
  period_cost_microusd INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS subscription_devices (
  otid TEXT NOT NULL,
  key_id TEXT NOT NULL,
  slot_expires_at INTEGER NOT NULL,
  PRIMARY KEY (otid, key_id)
);
CREATE TABLE IF NOT EXISTS subscription_usage (
  otid TEXT NOT NULL,
  day TEXT NOT NULL,
  requests INTEGER NOT NULL DEFAULT 0,
  tokens INTEGER NOT NULL DEFAULT 0,
  cost_microusd INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (otid, day)
);
CREATE TABLE IF NOT EXISTS appstore_notifications (
  uuid TEXT PRIMARY KEY,
  received_at INTEGER NOT NULL,
  type TEXT NOT NULL,
  subtype TEXT
);
`;

export class Store {
  readonly db: DatabaseSync;

  constructor(path: string) {
    if (path !== ':memory:') mkdirSync(dirname(path), { recursive: true });
    this.db = new DatabaseSync(path);
    this.db.exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000;');
    this.db.exec(SCHEMA);
    // 早期库少的列：补上（只加列，不动数据）。
    this.addColumnIfMissing('devices', 'receipt', 'receipt BLOB');
    this.addColumnIfMissing('subscriptions', 'period_start', 'period_start INTEGER');
    this.addColumnIfMissing('subscriptions', 'period_end', 'period_end INTEGER');
    this.addColumnIfMissing('subscriptions', 'period_cost_microusd', 'period_cost_microusd INTEGER NOT NULL DEFAULT 0');
    this.addColumnIfMissing('subscription_usage', 'cost_microusd', 'cost_microusd INTEGER NOT NULL DEFAULT 0');
  }

  private addColumnIfMissing(table: string, column: string, ddl: string) {
    const cols = this.db.prepare(`PRAGMA table_info(${table})`).all() as Array<{ name: string }>;
    if (!cols.some((c) => c.name === column)) this.db.exec(`ALTER TABLE ${table} ADD COLUMN ${ddl}`);
  }

  close() {
    this.db.close();
  }

  /** 在一个事务里跑一段同步代码：抛错就整个回滚。 */
  transaction<T>(fn: () => T): T {
    this.db.exec('BEGIN IMMEDIATE');
    try {
      const out = fn();
      this.db.exec('COMMIT');
      return out;
    } catch (e) {
      this.db.exec('ROLLBACK');
      throw e;
    }
  }

  // ---- 挑战（无状态签发，这里只记「已用过」的，直到过期）----
  /** 第一次用返回 true；已经用过返回 false。 */
  markChallengeUsed(challenge: string, expiresAtMs: number): boolean {
    const res = this.db
      .prepare('INSERT OR IGNORE INTO used_challenges (challenge, expires_at) VALUES (?, ?)')
      .run(challenge, expiresAtMs);
    return Number(res.changes) === 1;
  }

  // ---- 每天新登记数（全局）----
  getRegistrations(day: string): number {
    const row = this.db.prepare('SELECT n FROM registrations WHERE day = ?').get(day) as { n: number } | undefined;
    return row?.n ?? 0;
  }

  addRegistration(day: string) {
    this.db
      .prepare('INSERT INTO registrations (day, n) VALUES (?, 1) ON CONFLICT(day) DO UPDATE SET n = n + 1')
      .run(day);
  }

  purgeExpired(nowMs: number, keepDays: string[]) {
    this.db.prepare('DELETE FROM used_challenges WHERE expires_at <= ?').run(nowMs);
    // 用量只留最近几天（今天和昨天），够做额度判断即可。
    const placeholders = keepDays.map(() => '?').join(',');
    this.db.prepare(`DELETE FROM device_usage WHERE day NOT IN (${placeholders})`).run(...keepDays);
    this.db.prepare(`DELETE FROM registrations WHERE day NOT IN (${placeholders})`).run(...keepDays);
    this.db.prepare(`DELETE FROM subscription_usage WHERE day NOT IN (${placeholders})`).run(...keepDays);
    this.db.prepare('DELETE FROM subscription_devices WHERE slot_expires_at <= ?').run(nowMs);
    this.db.prepare('DELETE FROM appstore_notifications WHERE received_at <= ?').run(nowMs - NOTIFICATION_DEDUP_RETENTION_MS);
  }

  /**
   * 数据到期自动删（所有者 2026-11-16 定）：设备编号那张表「90 天没来就删」，订阅那张表「到期或退款后 90 天删」。返回各删了几行。
   *
   * 设备：`last_seen_at <= nowMs − deviceRetentionMs` 的行。「来过」= last_seen_at：登记时写，每次设备签名验过（`advanceCounter`：换票、每个掌柜请求）更新。
   * 被停用（revoked）的设备同样按这条删：停用本来只管那一把 key，删掉之后这把 key 再来是 device_unknown，App 会新建 key 重新登记（PROTOCOL §5）。
   *
   * 订阅：「结束的时刻」E 定义为
   *  · `status = 'revoked'`（收到退款 / 撤销通知）：E = updated_at，即记这一行的那一刻——⛔ 不看 access_until，退款后 90 天就删，
   *    不会因为那一期本来还有几天而多留；
   *  · 其余状态：E = MAX(updated_at, COALESCE(access_until, updated_at))，即到期时刻与最后一次记这一行的时刻取晚的
   *    （还在有效期里的订阅 E 在将来，无论 updated_at 多旧都不会被删）。
   * `E <= nowMs − subscriptionRetentionMs` 的行删掉。之后又来一条通知（记 updated_at）就从那一刻重新算。
   *
   * ⛔ 不连带删 subscription_devices / subscription_usage / device_usage：它们各有自己的短期限（在用设备的名额最长 30 天、用量只留今天和昨天，
   * 见 purgeExpired），留着它们，「一天最多 3 台设备」「每天限量」照样管得住——订阅行删了再建，这几张表里还没到期的记录接着算。
   *
   * 两项保留天数的下限都是 1 天，理由：会话票最长 1 小时（SESSION_TTL_SECONDS 上限）；发票那一刻 `/v1/session` 已经写过
   * `devices.last_seen_at`（`advanceCounter`）和 `subscriptions.updated_at`（`recordSubscriptionCheck`），
   * 所以只要还有票活着，那台设备 / 那笔订阅的行就不可能被删（1 天 > 1 小时）——不然订阅行删了再建、代数归 0，
   * 旧票上的代数可能又对上。
   */
  purgeStaleRecords(nowMs: number, deviceRetentionMs: number, subscriptionRetentionMs: number): { devices: number; subscriptions: number } {
    const devices = this.db.prepare('DELETE FROM devices WHERE last_seen_at <= ?').run(nowMs - deviceRetentionMs);
    const subscriptions = this.db
      .prepare(
        `DELETE FROM subscriptions WHERE
           (CASE WHEN status = 'revoked' THEN updated_at ELSE MAX(updated_at, COALESCE(access_until, updated_at)) END) <= ?`,
      )
      .run(nowMs - subscriptionRetentionMs);
    return { devices: Number(devices.changes), subscriptions: Number(subscriptions.changes) };
  }

  // ---- 设备 ----
  getDevice(keyId: string): DeviceRow | undefined {
    const row = this.db
      .prepare('SELECT key_id, public_key, counter, environment, revoked FROM devices WHERE key_id = ?')
      .get(keyId) as
      | { key_id: string; public_key: Uint8Array; counter: number; environment: AttestEnv; revoked: number }
      | undefined;
    if (!row) return undefined;
    return {
      keyId: row.key_id,
      publicKeySpkiDer: Buffer.from(row.public_key),
      counter: row.counter,
      environment: row.environment,
      revoked: row.revoked !== 0,
    };
  }

  /** 新登记一台设备；key id 已存在时返回 false。 */
  insertDevice(keyId: string, publicKeySpkiDer: Buffer, environment: AttestEnv, nowMs: number, receipt?: Buffer): boolean {
    // receipt 先存着：以后要向苹果查风险指标（同一台机器生成了多少把 key）时用，现在不查。
    const res = this.db
      .prepare(
        'INSERT OR IGNORE INTO devices (key_id, public_key, counter, environment, created_at, last_seen_at, receipt) VALUES (?, ?, 0, ?, ?, ?, ?)',
      )
      .run(keyId, publicKeySpkiDer, environment, nowMs, nowMs, receipt ?? null);
    return Number(res.changes) === 1;
  }

  /** 只在新计数器更大时才写入（并发下也不会回退）。 */
  advanceCounter(keyId: string, counter: number, nowMs: number): boolean {
    const res = this.db
      .prepare('UPDATE devices SET counter = ?, last_seen_at = ? WHERE key_id = ? AND counter < ?')
      .run(counter, nowMs, keyId, counter);
    return Number(res.changes) === 1;
  }

  setRevoked(keyId: string, revoked: boolean) {
    this.db.prepare('UPDATE devices SET revoked = ? WHERE key_id = ?').run(revoked ? 1 : 0, keyId);
  }

  // ---- 用量 ----
  getDeviceUsage(keyId: string, day: string): DeviceUsage {
    const row = this.db
      .prepare('SELECT requests, tokens FROM device_usage WHERE key_id = ? AND day = ?')
      .get(keyId, day) as DeviceUsage | undefined;
    return row ?? { requests: 0, tokens: 0 };
  }

  addDeviceRequest(keyId: string, day: string) {
    this.db
      .prepare(
        'INSERT INTO device_usage (key_id, day, requests, tokens) VALUES (?, ?, 1, 0) ON CONFLICT(key_id, day) DO UPDATE SET requests = requests + 1',
      )
      .run(keyId, day);
  }

  addDeviceTokens(keyId: string, day: string, tokens: number) {
    this.db
      .prepare(
        'INSERT INTO device_usage (key_id, day, requests, tokens) VALUES (?, ?, 0, ?) ON CONFLICT(key_id, day) DO UPDATE SET tokens = tokens + excluded.tokens',
      )
      .run(keyId, day, tokens);
  }

  getGlobalCostMicroUsd(day: string): number {
    const row = this.db.prepare('SELECT cost_microusd FROM global_usage WHERE day = ?').get(day) as
      | { cost_microusd: number }
      | undefined;
    return row?.cost_microusd ?? 0;
  }

  /** 累加全局用量。一次请求可能分两次记（先输入侧、后输出侧），requests 只在第一次记 1。 */
  addGlobalUsage(day: string, costMicroUsd: number, inputTokens: number, outputTokens: number, requests = 1) {
    this.db
      .prepare(
        `INSERT INTO global_usage (day, requests, cost_microusd, input_tokens, output_tokens) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(day) DO UPDATE SET requests = requests + excluded.requests, cost_microusd = cost_microusd + excluded.cost_microusd,
         input_tokens = input_tokens + excluded.input_tokens, output_tokens = output_tokens + excluded.output_tokens`,
      )
      .run(day, requests, costMicroUsd, inputTokens, outputTokens);
  }

  getDeviceReceipt(keyId: string): Buffer | undefined {
    const row = this.db.prepare('SELECT receipt FROM devices WHERE key_id = ?').get(keyId) as { receipt: Uint8Array | null } | undefined;
    return row?.receipt ? Buffer.from(row.receipt) : undefined;
  }

  // ---- 订阅 ----
  getSubscription(otid: string): SubscriptionRow | undefined {
    const row = this.db
      .prepare(
        `SELECT otid, environment, status, session_gen, access_until, auto_renew, period_start, period_end, period_cost_microusd
         FROM subscriptions WHERE otid = ?`,
      )
      .get(otid) as
      | {
          otid: string;
          environment: string;
          status: SubscriptionStatus;
          session_gen: number;
          access_until: number | null;
          auto_renew: number | null;
          period_start: number | null;
          period_end: number | null;
          period_cost_microusd: number;
        }
      | undefined;
    if (!row) return undefined;
    return {
      otid: row.otid,
      environment: row.environment,
      status: row.status,
      sessionGen: row.session_gen,
      accessUntilMs: row.access_until ?? undefined,
      autoRenew: row.auto_renew === null ? undefined : row.auto_renew !== 0,
      periodStartMs: row.period_start ?? undefined,
      periodEndMs: row.period_end ?? undefined,
      periodCostMicroUsd: row.period_cost_microusd,
    };
  }

  /** 这笔订阅眼下的票的代数（没有记录 = 0）。建会话时在去问苹果**之前**读，票按读到的这一代发。 */
  getSubscriptionGen(otid: string): number {
    return this.getSubscription(otid)?.sessionGen ?? 0;
  }

  /**
   * 服务器刚问过苹果、苹果说订着：记下状态与眼下这一期。⛔ 不动代数（放行只来自这一路，收紧只来自通知）。
   * 这一期（RULINGS F9-53）= 苹果回的那笔最新交易的 purchaseDate → expiresDate：
   *  · 开始时刻比记着的晚（续订了：苹果回了新一期的交易）或者还没记过 ⇒ 换成新的一期，花费从零记；
   *  · 开始时刻一样（同一期；扣款没成的宽限期 / 重试期里苹果回的还是旧的那笔）⇒ 花费接着记，结束时刻照苹果的改（苹果延了期就跟着延）；
   *  · 开始时刻比记着的早（不该出现）⇒ 什么都不动，花费不清零。
   */
  recordSubscriptionCheck(
    otid: string,
    environment: string,
    status: 'active' | 'grace',
    accessUntilMs: number,
    autoRenew: boolean | undefined,
    nowMs: number,
    period: SubscriptionPeriod,
  ) {
    const renew = autoRenew === undefined ? null : autoRenew ? 1 : 0;
    // ON CONFLICT 里不带表名的列 = 这一行原来的值；SQLite 先把右边全部算完再赋值，所以三个 CASE 看到的都是旧的 period_start。
    this.db
      .prepare(
        `INSERT INTO subscriptions (otid, environment, status, session_gen, access_until, auto_renew, last_checked_at, updated_at,
           period_start, period_end, period_cost_microusd)
         VALUES (?, ?, ?, 0, ?, ?, ?, ?, ?, ?, 0)
         ON CONFLICT(otid) DO UPDATE SET environment = excluded.environment, status = excluded.status, access_until = excluded.access_until,
           auto_renew = excluded.auto_renew, last_checked_at = excluded.last_checked_at, updated_at = excluded.updated_at,
           period_cost_microusd = CASE WHEN period_start IS NULL OR excluded.period_start > period_start THEN 0 ELSE period_cost_microusd END,
           period_end = CASE WHEN period_start IS NULL OR excluded.period_start >= period_start THEN excluded.period_end ELSE period_end END,
           period_start = CASE WHEN period_start IS NULL OR excluded.period_start > period_start THEN excluded.period_start ELSE period_start END`,
      )
      .run(otid, environment, status, accessUntilMs, renew, nowMs, nowMs, period.startMs, period.endMs);
  }

  /**
   * 收紧（退款 / 撤销 / 到期 / 扣款没成且无宽限期）：记状态，代数加一 —— 这笔订阅之前发的会话票当场全部作废；
   * 在用的设备名额一并清掉。还没有这笔订阅的记录也照记（代数从 1 起，比任何「问苹果之前读到的 0」都大）。
   */
  tightenSubscription(otid: string, environment: string, status: 'revoked' | 'expired' | 'billing_retry', nowMs: number, type: string) {
    this.db
      .prepare(
        `INSERT INTO subscriptions (otid, environment, status, session_gen, last_notification_at, last_notification_type, updated_at)
         VALUES (?, ?, ?, 1, ?, ?, ?)
         ON CONFLICT(otid) DO UPDATE SET status = excluded.status, session_gen = session_gen + 1,
           last_notification_at = excluded.last_notification_at, last_notification_type = excluded.last_notification_type, updated_at = excluded.updated_at`,
      )
      .run(otid, environment, status, nowMs, type, nowMs);
    this.db.prepare('DELETE FROM subscription_devices WHERE otid = ?').run(otid);
  }

  /** 不影响放行的通知（宽限期、开 / 关自动续、好消息）：只记一笔，不动代数；`status` / `autoRenew` 给了才改。 */
  noteSubscriptionNotification(
    otid: string,
    environment: string,
    nowMs: number,
    type: string,
    change: { status?: 'grace'; autoRenew?: boolean } = {},
  ) {
    const renew = change.autoRenew === undefined ? null : change.autoRenew ? 1 : 0;
    this.db
      .prepare(
        `INSERT INTO subscriptions (otid, environment, status, session_gen, auto_renew, last_notification_at, last_notification_type, updated_at)
         VALUES (?, ?, ?, 0, ?, ?, ?, ?)
         ON CONFLICT(otid) DO UPDATE SET status = COALESCE(?, status), auto_renew = COALESCE(excluded.auto_renew, auto_renew),
           last_notification_at = excluded.last_notification_at, last_notification_type = excluded.last_notification_type, updated_at = excluded.updated_at`,
      )
      .run(otid, environment, change.status ?? 'unknown', renew, nowMs, type, nowMs, change.status ?? null);
  }

  /**
   * 给（订阅, 设备）占一个「在用」的名额，占到 `slotExpiresAtMs`（调用方给「此刻 + 窗口」，RULINGS F9-52 按一天算）。
   * 别的设备里还占着名额的已有 max 台 ⇒ 不给，返回最早空出一个名额还要多少毫秒。已经占着名额的设备续期不受限；
   * 续期只往后延、不往前缩（MAX）。
   */
  claimDeviceSlot(otid: string, keyId: string, slotExpiresAtMs: number, nowMs: number, max: number): { ok: true } | { ok: false; retryAfterMs: number } {
    const others = this.db
      .prepare('SELECT slot_expires_at FROM subscription_devices WHERE otid = ? AND key_id != ? AND slot_expires_at > ? ORDER BY slot_expires_at')
      .all(otid, keyId, nowMs) as Array<{ slot_expires_at: number }>;
    if (others.length >= max) return { ok: false, retryAfterMs: Math.max(1, others[0]!.slot_expires_at - nowMs) };
    this.db
      .prepare(
        `INSERT INTO subscription_devices (otid, key_id, slot_expires_at) VALUES (?, ?, ?)
         ON CONFLICT(otid, key_id) DO UPDATE SET slot_expires_at = MAX(slot_expires_at, excluded.slot_expires_at)`,
      )
      .run(otid, keyId, slotExpiresAtMs);
    return { ok: true };
  }

  activeDeviceCount(otid: string, nowMs: number): number {
    const row = this.db.prepare('SELECT COUNT(*) AS n FROM subscription_devices WHERE otid = ? AND slot_expires_at > ?').get(otid, nowMs) as { n: number };
    return row.n;
  }

  getSubscriptionUsage(otid: string, day: string): SubscriptionUsage {
    const row = this.db
      .prepare('SELECT requests, tokens, cost_microusd FROM subscription_usage WHERE otid = ? AND day = ?')
      .get(otid, day) as { requests: number; tokens: number; cost_microusd: number } | undefined;
    return row ? { requests: row.requests, tokens: row.tokens, costMicroUsd: row.cost_microusd } : { requests: 0, tokens: 0, costMicroUsd: 0 };
  }

  addSubscriptionRequest(otid: string, day: string) {
    this.db
      .prepare(
        'INSERT INTO subscription_usage (otid, day, requests, tokens) VALUES (?, ?, 1, 0) ON CONFLICT(otid, day) DO UPDATE SET requests = requests + 1',
      )
      .run(otid, day);
  }

  /**
   * 一次转发记到这笔订阅名下的增量（`RequestMeter` 每记一笔全局花费就跟着记一笔，同一批增量）：
   * token 与花费记进「这一天」，花费同时记进「这一期」（RULINGS F9-53）。
   */
  addSubscriptionSpend(otid: string, day: string, tokens: number, costMicroUsd: number) {
    if (tokens <= 0 && costMicroUsd <= 0) return;
    this.db
      .prepare(
        `INSERT INTO subscription_usage (otid, day, requests, tokens, cost_microusd) VALUES (?, ?, 0, ?, ?)
         ON CONFLICT(otid, day) DO UPDATE SET tokens = tokens + excluded.tokens, cost_microusd = cost_microusd + excluded.cost_microusd`,
      )
      .run(otid, day, Math.max(0, tokens), Math.max(0, costMicroUsd));
    if (costMicroUsd > 0) {
      this.db.prepare('UPDATE subscriptions SET period_cost_microusd = period_cost_microusd + ? WHERE otid = ?').run(costMicroUsd, otid);
    }
  }

  // ---- 苹果的服务器通知 ----
  /** 第一次见到这条通知返回 true 并记下；见过返回 false（幂等：重复投递不重复生效）。 */
  markNotificationSeen(uuid: string, nowMs: number, type: string, subtype: string | undefined): boolean {
    const res = this.db
      .prepare('INSERT OR IGNORE INTO appstore_notifications (uuid, received_at, type, subtype) VALUES (?, ?, ?, ?)')
      .run(uuid, nowMs, type, subtype ?? null);
    return Number(res.changes) === 1;
  }
}

// 配置：全部来自环境变量。启动时一次性校验，有问题就列出全部问题后退出。
// 默认值里凡是「额度 / 价格 / 上限」都是占位或出处已注明的数，部署者按自己的情况改（见 .env.example）。
// 只读下面点了名的变量，不认识的一律不看：第三轮 RS3 去掉的四个旧配置项（三道按 IP 的限与读代理来源头的开关）留在旧 .env 里也照常启动。

export type Effort = 'low' | 'medium' | 'high' | 'xhigh' | 'max';
export type AttestEnv = 'production' | 'development';

export interface RouteConfig {
  effort: Effort;
  maxTokens: number;
}

/** 掌柜请求转给哪一家上游：`anthropic`（默认，所有地区）或 `qwen`（阿里云百炼的通义千问，只给订阅店面在内地的用户，见 CN_STOREFRONTS）。 */
export type Upstream = 'anthropic' | 'qwen';

/** 千问的思考开关：`enabled` / `disabled`（Anthropic 兼容接口的 `thinking.type`；千问没有 `adaptive`）。 */
export type QwenThinking = 'enabled' | 'disabled';

/**
 * 内地店面 + 通义千问这一路（默认整个关着：QWEN_ENABLED=false 时千问的代码一行不进、不建千问客户端，Anthropic 那一路与没有这一路逐字节相同）。
 * 设计稿：2026-11-24 的 cn-qwen DESIGN.md B1 / B2；接口事实在它的 A 段（出处 URL 都在那里）。
 * `buildQwenParams` 只吃这一个子对象和请求（探针脚本不用整套配置就能用）。
 */
export interface QwenConfig {
  /** 总开关 `QWEN_ENABLED`（默认 false）。关着 ⇒ 换票不读店面、不比店面、票里不带 `up`、一律走 Anthropic。 */
  enabled: boolean;
  /** 哪些 App Store 店面（ISO 3166-1 三字母大写码）走千问：`CN_STOREFRONTS`，默认 `CHN`。只在 enabled 时看。 */
  cnStorefronts: string[];
  /** 阿里云百炼的 API Key（`QWEN_API_KEY`）。enabled 时必填。 */
  apiKey: string;
  /**
   * 千问的 Anthropic 兼容接口地址（SDK 自己接 `/v1/messages`）。默认北京（华北2）的旧域名；生产推荐换成业务空间专属域名
   * `https://{WorkspaceId}.cn-beijing.maas.aliyuncs.com/apps/anthropic`。出处：https://help.aliyun.com/model-studio/base-url 与
   * https://help.aliyun.com/zh/model-studio/anthropic-api-messages（2026-11-24 读）。
   */
  baseUrl: string;
  model: string;
  /** 抽取路线 / 工具路线要不要思考（千问没有 adaptive）。 */
  extractThinking: QwenThinking;
  toolsThinking: QwenThinking;
  /** 工具路线开着思考时的预算（`thinking.budget_tokens`）；undefined = 不发 `budget_tokens`（兼容页写着它「即将废弃」，对非 qwen4 模型 max_tokens 也不限制思考长度）。 */
  toolsThinkingBudget: number | undefined;
  extractMaxTokens: number;
  toolsMaxTokens: number;
  /** 千问没有计数接口：同会话上一轮的真实规模 ≥ 它 ⇒ 422 context_too_large（只封成本，千问上下文 100 万）。 */
  maxPromptTokens: number;
  /** 请求体字节 ≥ 它 ⇒ 422（中文 1 字 3 字节，按字节卡 95,000 会把对话砍到三分之一长，所以默认是 3 × 95,000）。 */
  maxPromptBytes: number;
  /** 一美元兑多少人民币（`CNY_PER_USD`，部署时填）。没填 = undefined（只在总开关关着时可能）。 */
  cnyPerUsd: number | undefined;
  /** 千问的美元价目（人民币价 ÷ 汇率；没有长上下文档；地点倍数 1）。没有汇率 = undefined：用到它的地方一律拒绝（relay_misconfigured），不会按 0 价记账。 */
  prices: Prices | undefined;
  /**
   * 内地这一路（票上是千问的订阅）的花费上限，人民币元：每天 / 每一期。**数待所有者定**。不填 = 与 `SUBSCRIPTION_DAILY_BUDGET_USD` / `SUBSCRIPTION_PERIOD_BUDGET_USD` 相同
   * （即现行值）；填了就必须有 `CNY_PER_USD`，比较时换成微美元：round(元 ÷ 汇率 × 1e6)。
   */
  cnSubscriptionDailyBudgetCny: number | undefined;
  cnSubscriptionPeriodBudgetCny: number | undefined;
}

/** 模型的运行地点（顶层参数 `inference_geo`）：`us` = 只在美国的基础设施上运行，`global` = 不限（不写时用工作区的默认）。 */
export type InferenceGeo = 'us' | 'global';

/**
 * 运行地点为 `us` 时，所有类别的 token（输入、输出、缓存写、缓存读）都按标准价的 1.1 倍计费。
 * 出处：https://platform.claude.com/docs/en/manage-claude/data-residency（2026-11-17 核）。
 * 单价（`PRICE_*`）仍填官方标准价；乘数由代码按 `INFERENCE_GEO` 自动乘（见 keeper/pricing.ts 的 priceOf）。
 */
export const US_INFERENCE_PRICE_MULTIPLIER = 1.1;

export interface Prices {
  // 每百万 token 的美元价（标准价）。normal = 提示 ≤ longContextThreshold；long = 超过那一档。
  normal: { input: number; cacheWrite: number; cacheRead: number; output: number };
  long: { input: number; cacheWrite: number; cacheRead: number; output: number };
  longContextThreshold: number;
  /** 算出来的美元数再乘它：`us` ⇒ US_INFERENCE_PRICE_MULTIPLIER，`global` ⇒ 1。 */
  inferenceGeoMultiplier: number;
}

export interface Config {
  host: string;
  port: number;
  databasePath: string;
  maxBodyBytes: number;

  anthropicApiKey: string;
  upstreamBaseUrl: string | undefined;
  upstreamTimeoutMs: number;
  upstreamMaxRetries: number;

  appId: string;
  attestEnvs: AttestEnv[];
  attestRootCaPath: string;
  attestRootCaSha256: string | undefined;

  sessionSecret: string;
  sessionTtlSeconds: number;
  /** 逐请求签名里的时间戳与服务器时钟最多差多少秒（PROTOCOL §8.0）。 */
  requestSignatureMaxSkewSeconds: number;
  /**
   * 生产配置 = NODE_ENV=production（Docker 镜像默认）**或** APP_ATTEST_ENV 含 production（接受正式包的设备）。
   * 生产配置下：开发旁路不存在（设了也不生效，而且服务拒绝启动）；苹果根证书指纹、App Store Server API 凭据必须齐。
   */
  production: boolean;
  devBypassToken: string | undefined; // 生效的旁路令牌（生产配置下一律 undefined）
  devBypassRejectedInProduction: boolean; // 生产配置下设了 DEV_BYPASS_TOKEN：不生效，startupProblems 让服务拒绝启动
  devBypassLegacySwitchSet: boolean; // 还留着已经取消的 DEV_BYPASS_ALLOW_IN_PRODUCTION
  /** 开发旁路的请求走哪家上游（`DEV_BYPASS_UPSTREAM`，没设 = undefined = anthropic）。生产配置下一律 undefined。 */
  devBypassUpstream: Upstream | undefined;
  devBypassUpstreamRejectedInProduction: boolean; // 生产配置下设了 DEV_BYPASS_UPSTREAM（任何非空值）：不生效，startupProblems 让服务拒绝启动
  devBypassDailyRequests: number;
  devBypassDailyTokens: number;

  model: string;
  /** 模型在哪儿运行（`INFERENCE_GEO`，默认 `us`）：每个发给上游的消息请求都显式带它；计数请求不带（参数表里没有这一项）。 */
  inferenceGeo: InferenceGeo;
  routes: { extract: RouteConfig; tools: RouteConfig };
  compactTriggerTokens: number;
  /**
   * 假定的最快生成速度（每秒 token）：收到 message_start 之后没拿到最终用量就结束的请求，输出按「经过的秒数 × 它」估（不超过 max_tokens）。
   * 第四轮 W6 对方复查之后加的；默认 400 的出处见下面 loadConfig 里那一行。
   */
  maxOutputTokensPerSecond: number;
  maxPromptTokens: number;
  countTokensAboveBytes: number;
  countTokensAboveContextTokens: number;
  conversationMemoryTtlSeconds: number;
  conversationMemoryMax: number;
  promptCache: boolean;
  extractPromptCache: boolean;

  // ---- 订阅（RULINGS F8-46 / F8-47）----
  /** bundle id（从 APP_ID 去掉 Team ID 得来）：核订阅凭据、给 App Store Server API 的令牌写 bid 用。 */
  bundleId: string;
  appStoreProductId: string;
  appStoreAllowSandbox: boolean;
  appStoreRootCaPath: string;
  appStoreRootCaSha256: string | undefined;
  appStoreIssuerId: string | undefined;
  appStoreKeyId: string | undefined;
  appStorePrivateKeyPath: string | undefined;
  appStoreTimeoutMs: number;
  /**
   * true = App Store Server API 用旧的那一对主机名（api.storekit.itunes.apple.com 一族），false（默认）= 苹果 2026-05-05 起推荐的那一对。
   * 只能在代码里写死的两张表里二选一（serverApi.ts），不是能配任意地址的项。留给「新主机名连不上」时改 .env 重启就回退。
   */
  appStoreApiLegacyHosts: boolean;
  subscriptionDailyRequests: number;
  subscriptionDailyTokens: number;
  subscriptionMaxDevices: number;
  /** 「同时在用的设备」按多长的窗口算（秒，RULINGS F9-52：一天）：一台设备每换一次票，名额占到「此刻 + 这么久」。 */
  subscriptionDeviceWindowSeconds: number;
  /** 每笔订阅每天最多花多少美元（估算，与全局日预算同一套单价；RULINGS F9-53）。 */
  subscriptionDailyBudgetUsd: number;
  /** 每笔订阅每一期（跟续费日走）最多花多少美元（同上）。 */
  subscriptionPeriodBudgetUsd: number;

  deviceDailyRequests: number;
  deviceDailyTokens: number;
  deviceRequestsPerMinute: number;
  deviceMaxConcurrent: number;
  globalDailyBudgetUsd: number;
  registrationsPerDay: number;
  /**
   * 设备编号（devices 表）这么多天没来就删（所有者 2026-11-16 定：90 天）。「来过」= last_seen_at：登记时写，每次设备签名验过（换票、每个掌柜请求）更新。
   * 下限 1 天的理由见 store.ts 的 purgeStaleRecords。
   */
  deviceRetentionDays: number;
  /** 订阅（subscriptions 表）到期或退款之后这么多天删（所有者 2026-11-16 定：90 天）；「到期 / 退款」的算法见 store.ts 的 purgeStaleRecords。 */
  subscriptionRetentionDays: number;
  /** 换票（POST /v1/session）每把设备钥匙每分钟最多几次：设备签名验过之后才数（第三轮 RS3，总控定的）。 */
  sessionExchangesPerMinutePerDevice: number;
  /** 换票每笔订阅（原始交易号）每分钟最多几次，几把钥匙合计：手机带来的订阅凭据本机验过之后才数。 */
  sessionExchangesPerMinutePerSubscription: number;

  prices: Prices;

  /** 内地店面 + 通义千问（默认关）。 */
  qwen: QwenConfig;
}

export class ConfigError extends Error {
  constructor(readonly problems: string[]) {
    super(`配置有误：\n- ${problems.join('\n- ')}`);
  }
}

const EFFORTS: readonly Effort[] = ['low', 'medium', 'high', 'xhigh', 'max'];
const INFERENCE_GEOS: readonly InferenceGeo[] = ['us', 'global'];
/** App Store 店面码的形状：ISO 3166-1 三字母、大写（苹果交易体的 `storefront`；内地是 CHN，凭已有知识，没在苹果页上看到）。 */
export const STOREFRONT_SHAPE = /^[A-Z]{3}$/;

/** 订阅商品编号（RULINGS F8-33，不可变；要和 App Store Connect 里建的一字不差）。 */
export const DEFAULT_PRODUCT_ID = 'mingzhouli.paylog.personal.finance.monthly';

// 服务端压缩触发线的下限（RULINGS C 段：最小 50,000）。
export const COMPACT_TRIGGER_MIN = 50_000;
// Haiku 5.5 的输出上限 128K（claude-api 技能 shared/model-migration.md「Migrating to Claude Haiku 5.5」）。
export const MAX_TOKENS_CEILING = 128_000;

type Env = Record<string, string | undefined>;

export function loadConfig(env: Env = process.env): Config {
  const problems: string[] = [];

  const str = (name: string, def?: string): string => {
    const v = env[name];
    if (v === undefined || v.trim() === '') return def ?? '';
    return v.trim();
  };
  const required = (name: string): string => {
    const v = str(name);
    if (!v) problems.push(`${name} 必须设置`);
    return v;
  };
  const int = (name: string, def: number, min = 0, max = Number.MAX_SAFE_INTEGER): number => {
    const raw = str(name);
    if (!raw) return def;
    const n = Number(raw.replaceAll('_', ''));
    if (!Number.isInteger(n) || n < min || n > max) {
      problems.push(`${name} 必须是 ${min}–${max} 之间的整数（现在是 "${raw}"）`);
      return def;
    }
    return n;
  };
  const num = (name: string, def: number): number => {
    const raw = str(name);
    if (!raw) return def;
    const n = Number(raw);
    if (!Number.isFinite(n) || n < 0) {
      problems.push(`${name} 必须是不小于 0 的数（现在是 "${raw}"）`);
      return def;
    }
    return n;
  };
  const bool = (name: string, def: boolean): boolean => {
    const raw = str(name).toLowerCase();
    if (!raw) return def;
    if (['1', 'true', 'yes', 'on'].includes(raw)) return true;
    if (['0', 'false', 'no', 'off'].includes(raw)) return false;
    problems.push(`${name} 只能是 true / false（现在是 "${raw}"）`);
    return def;
  };
  const effort = (name: string, def: Effort): Effort => {
    const raw = str(name, def) as Effort;
    if (!EFFORTS.includes(raw)) {
      problems.push(`${name} 只能是 ${EFFORTS.join(' / ')}（现在是 "${raw}"）`);
      return def;
    }
    return raw;
  };

  // 运行地点：只认 us / global（小写、逐字；首尾空白由 str 去掉），没设或空串 = us。别的值（US、eu、true…）让服务拒绝启动，
  // 免得手滑写成一个上游不认或我们没算价的值。出处：https://platform.claude.com/docs/en/manage-claude/data-residency（2026-11-17 核）。
  const inferenceGeoRaw = str('INFERENCE_GEO', 'us');
  const inferenceGeoOk = (INFERENCE_GEOS as readonly string[]).includes(inferenceGeoRaw);
  if (!inferenceGeoOk) problems.push(`INFERENCE_GEO 只能是 ${INFERENCE_GEOS.join(' / ')}（现在是 "${inferenceGeoRaw}"）`);
  const inferenceGeo: InferenceGeo = inferenceGeoOk ? (inferenceGeoRaw as InferenceGeo) : 'us';

  const anthropicApiKey = required('ANTHROPIC_API_KEY');
  const appId = required('APP_ID');
  if (appId && !/^[A-Z0-9]{10}\.[A-Za-z0-9.-]+$/.test(appId)) {
    problems.push('APP_ID 的格式应是「<10 位 Team ID>.<bundle id>」，例如 ABCDE12345.com.example.app');
  }

  const attestEnvs: AttestEnv[] = [];
  for (const part of str('APP_ATTEST_ENV', 'production').split(',')) {
    const p = part.trim();
    if (p === 'production' || p === 'development') {
      if (!attestEnvs.includes(p)) attestEnvs.push(p);
    } else {
      problems.push(`APP_ATTEST_ENV 只能是 production、development 或二者用逗号连写（现在有 "${p}"）`);
    }
  }

  const sessionSecret = required('SESSION_SECRET');
  if (sessionSecret && Buffer.byteLength(sessionSecret, 'utf8') < 32) {
    problems.push('SESSION_SECRET 至少 32 个字节（建议用 `openssl rand -base64 48` 生成）');
  }

  const devBypassRaw = str('DEV_BYPASS_TOKEN');
  if (devBypassRaw && devBypassRaw.length < 24) {
    problems.push('DEV_BYPASS_TOKEN 若要设置，至少 24 个字符');
  }
  // 生产配置下没有开发旁路（RULINGS F8-46「最严」）：NODE_ENV=production（Docker 镜像里就是）或接受正式包的设备，
  // 二者占一条就是生产配置。以前的第二道开关 DEV_BYPASS_ALLOW_IN_PRODUCTION 取消了——它等于在生产里留一个绕过五层的口子。
  const effectiveAttestEnvs: AttestEnv[] = attestEnvs.length ? attestEnvs : ['production'];
  const production = str('NODE_ENV') === 'production' || effectiveAttestEnvs.includes('production');
  const devBypassRejectedInProduction = Boolean(devBypassRaw) && production;
  const devBypassLegacySwitchSet = str('DEV_BYPASS_ALLOW_IN_PRODUCTION') !== '' && bool('DEV_BYPASS_ALLOW_IN_PRODUCTION', false);

  // ---- 内地店面 + 通义千问（默认关）----
  const qwenEnabled = bool('QWEN_ENABLED', false);
  const cnStorefronts: string[] = [];
  for (const part of str('CN_STOREFRONTS', 'CHN').split(',')) {
    const p = part.trim();
    if (!STOREFRONT_SHAPE.test(p)) {
      problems.push(`CN_STOREFRONTS 的每一项必须是 3 个大写字母的店面码，用逗号隔开（现在有 "${p}"）`);
    } else if (!cnStorefronts.includes(p)) {
      cnStorefronts.push(p);
    }
  }
  // 千问本身：总开关开着时 key 与汇率必填（任何配置下，不只生产）——没 key 什么都发不出去，没汇率封不了花费的顶。
  const qwenApiKey = str('QWEN_API_KEY');
  if (qwenEnabled && !qwenApiKey) problems.push('QWEN_ENABLED=true 时必须设置 QWEN_API_KEY（阿里云百炼的 API Key）');
  // ⛔ ANTHROPIC_CUSTOM_HEADERS：Anthropic 的 SDK 构造客户端时无条件读 process.env.ANTHROPIC_CUSTOM_HEADERS，把里面的头并进 defaultHeaders，
  // **每个客户端都带**（出处：node_modules/@anthropic-ai/sdk 1.8.0 的 client.js 构造函数，2026-11-24 读）——千问的客户端也是同一个 SDK，
  // 所以它设了就会把这些头发给阿里云百炼。开着千问时不许设（读 process.env 与传进来的 env 两处，都算）。
  // 顺带（同一处）：构造时给了非 null 的 apiKey（createQwenClient 给的是 QWEN_API_KEY），SDK 就**不读** ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN、也不走默认凭据链；
  // 不给（undefined）会读环境里的 ANTHROPIC_API_KEY 与 ANTHROPIC_AUTH_TOKEN；给 `apiKey: null` 不读 ANTHROPIC_API_KEY，但照样读 ANTHROPIC_AUTH_TOKEN，两样都没有就走默认凭据链（config / profile）
  // ——服务器上的 Anthropic 凭据都可能被发给百炼，所以千问的客户端永远要传非 null 的 apiKey。
  const customHeaders = str('ANTHROPIC_CUSTOM_HEADERS') || (globalThis.process?.env?.ANTHROPIC_CUSTOM_HEADERS ?? '').trim();
  if (qwenEnabled && customHeaders) {
    problems.push(
      'QWEN_ENABLED=true 时不能设置环境变量 ANTHROPIC_CUSTOM_HEADERS：Anthropic 的 SDK 构造客户端时会无条件读它、把里面的头并进每个请求，千问的客户端也会把这些头发给阿里云百炼。把它去掉再启动',
    );
  }
  const qwenBaseUrl = str('QWEN_BASE_URL', 'https://dashscope.aliyuncs.com/apps/anthropic');
  try {
    const u = new URL(qwenBaseUrl);
    if (u.protocol !== 'https:' && u.protocol !== 'http:') problems.push(`QWEN_BASE_URL 必须是 http / https 开头的地址（现在是 "${qwenBaseUrl}"）`);
  } catch {
    problems.push(`QWEN_BASE_URL 必须是合法的 http / https 地址（现在是 "${qwenBaseUrl}"）`);
  }
  const thinking = (name: string, def: QwenThinking): QwenThinking => {
    const raw = str(name, def);
    if (raw !== 'enabled' && raw !== 'disabled') {
      problems.push(`${name} 只能是 enabled / disabled（现在是 "${raw}"）`);
      return def;
    }
    return raw;
  };
  /** 可留空的数：留空 = undefined。 */
  const optNum = (name: string, min: number, max = Number.MAX_SAFE_INTEGER, integer = false): number | undefined => {
    const raw = str(name);
    if (!raw) return undefined;
    const n = Number(raw.replaceAll('_', ''));
    if (!Number.isFinite(n) || n < min || n > max || (integer && !Number.isInteger(n))) {
      problems.push(`${name} 若要设置，必须是 ${min}–${max} 之间的${integer ? '整' : ''}数（现在是 "${raw}"）`);
      return undefined;
    }
    return n;
  };
  // 汇率：一美元兑多少人民币，必须 > 0（没填 = undefined）。
  let cnyPerUsd: number | undefined;
  const cnyPerUsdRaw = str('CNY_PER_USD');
  if (cnyPerUsdRaw) {
    const n = Number(cnyPerUsdRaw);
    if (Number.isFinite(n) && n > 0) cnyPerUsd = n;
    else problems.push(`CNY_PER_USD 必须是大于 0 的数（现在是 "${cnyPerUsdRaw}"）`);
  }
  if (qwenEnabled && !cnyPerUsdRaw) {
    problems.push('QWEN_ENABLED=true 时必须设置 CNY_PER_USD（一美元兑多少人民币，要大于 0；没有汇率就封不了花费的顶）');
  }
  const cnDailyBudgetCny = optNum('CN_SUBSCRIPTION_DAILY_BUDGET_CNY', 0);
  const cnPeriodBudgetCny = optNum('CN_SUBSCRIPTION_PERIOD_BUDGET_CNY', 0);
  if ((cnDailyBudgetCny !== undefined || cnPeriodBudgetCny !== undefined) && !cnyPerUsdRaw) {
    problems.push('设了 CN_SUBSCRIPTION_DAILY_BUDGET_CNY / CN_SUBSCRIPTION_PERIOD_BUDGET_CNY 就必须同时设置 CNY_PER_USD（人民币上限要换成美元账才能比）');
  }
  // 单价：官方人民币价（北京，元 / 百万 token，原价；https://help.aliyun.com/zh/model-studio/qwen3-8-flash，2026-11-24 读）：
  // 输入 0.8、输出 2.7、缓存命中 0.1、显式缓存创建 1.25。价格变了就改 .env。换成美元 = 人民币价 ÷ 汇率。
  const qwenCny = {
    input: num('QWEN_PRICE_INPUT_PER_MTOK_CNY', 0.8),
    cacheWrite: num('QWEN_PRICE_CACHE_WRITE_PER_MTOK_CNY', 1.25),
    cacheRead: num('QWEN_PRICE_CACHE_READ_PER_MTOK_CNY', 0.1),
    output: num('QWEN_PRICE_OUTPUT_PER_MTOK_CNY', 2.7),
  };
  const qwenUsd = (rate: number) => ({
    input: qwenCny.input / rate,
    cacheWrite: qwenCny.cacheWrite / rate,
    cacheRead: qwenCny.cacheRead / rate,
    output: qwenCny.output / rate,
  });
  const qwen: QwenConfig = {
    enabled: qwenEnabled,
    cnStorefronts,
    apiKey: qwenApiKey,
    baseUrl: qwenBaseUrl,
    model: str('QWEN_MODEL', 'qwen3.8-flash'),
    extractThinking: thinking('QWEN_EXTRACT_THINKING', 'disabled'),
    toolsThinking: thinking('QWEN_TOOLS_THINKING', 'enabled'),
    // 最大思维链 262,144（qwen3.8-flash 官方页，https://help.aliyun.com/zh/model-studio/qwen3-8-flash，2026-11-24 读）；最大输出 131,072（同页）。
    toolsThinkingBudget: optNum('QWEN_TOOLS_THINKING_BUDGET', 1, 262_144, true),
    extractMaxTokens: int('QWEN_EXTRACT_MAX_TOKENS', 8_000, 1, 131_072),
    toolsMaxTokens: int('QWEN_TOOLS_MAX_TOKENS', 12_000, 1, 131_072),
    maxPromptTokens: int('QWEN_MAX_PROMPT_TOKENS', 95_000, 1_000, 1_000_000),
    maxPromptBytes: int('QWEN_MAX_PROMPT_BYTES', 285_000, 1_000, 100_000_000),
    cnyPerUsd,
    prices:
      cnyPerUsd === undefined
        ? undefined
        : {
            normal: qwenUsd(cnyPerUsd),
            long: qwenUsd(cnyPerUsd), // 没有长上下文档
            longContextThreshold: Number.MAX_SAFE_INTEGER,
            inferenceGeoMultiplier: 1,
          },
    cnSubscriptionDailyBudgetCny: cnDailyBudgetCny,
    cnSubscriptionPeriodBudgetCny: cnPeriodBudgetCny,
  };

  // 开发旁路走哪家上游：只认 anthropic / qwen；qwen 要总开关开着（任何配置下，不只生产）；生产配置下设了（任何非空值）= 拒绝启动（见 startupProblems）。
  const devBypassUpstreamRaw = str('DEV_BYPASS_UPSTREAM');
  let devBypassUpstreamValue: Upstream | undefined;
  if (devBypassUpstreamRaw) {
    if (devBypassUpstreamRaw === 'anthropic' || devBypassUpstreamRaw === 'qwen') {
      devBypassUpstreamValue = devBypassUpstreamRaw;
      if (devBypassUpstreamValue === 'qwen' && !qwenEnabled) problems.push('DEV_BYPASS_UPSTREAM=qwen 需要同时设置 QWEN_ENABLED=true');
    } else {
      problems.push(`DEV_BYPASS_UPSTREAM 只能是 anthropic / qwen（现在是 "${devBypassUpstreamRaw}"）`);
    }
  }
  const devBypassUpstreamRejectedInProduction = Boolean(devBypassUpstreamRaw) && production;

  // 计数是估算值，留 5,000 余量，保证实际计费的提示长度不过 100,000（RULINGS A6 + 总控裁定 9）。
  const maxPromptTokens = int('MAX_PROMPT_TOKENS', 95_000, 1_000, 1_000_000);
  // 压缩线默认 74,000（RULINGS H3-83，原来 80,000）= 硬闸 95,000 − 单步新增上限 20,000（RULINGS A6）− 1,000 留给用户那句话与上下文头：
  // 计数接口不触发新的压缩（Anthropic 文档；对方 2026-11-13 实测 96,845 token 的对话量出来就是 96,845），压缩线下面最高的一轮加满一步也到不了硬闸，
  // 不会再「没压缩就 422、丢上下文」（第四轮 W6，审查清单 E3 第四项）。
  const compactTriggerTokens = int('COMPACT_TRIGGER_TOKENS', 74_000, 0, 1_000_000);
  if (compactTriggerTokens < COMPACT_TRIGGER_MIN) {
    problems.push(`COMPACT_TRIGGER_TOKENS 不能小于 ${COMPACT_TRIGGER_MIN}（服务端压缩的最小触发线）`);
  }
  if (compactTriggerTokens >= maxPromptTokens) {
    problems.push('COMPACT_TRIGGER_TOKENS 必须小于 MAX_PROMPT_TOKENS，否则硬闸会先于压缩生效');
  }

  // 默认 90,000：工具路线首轮请求体 R3 时实测 42,468 字节（对拍样本；2026-11-13 晚重录后是 53,106），60,000 时第二三轮起几乎每次都多一次计数往返。
  // 90,000 仍 ≤ MAX_PROMPT_TOKENS，并给请求体之外由上游注入的 token（工具调用的系统提示等）留 5,000 余量。
  const countTokensAboveBytes = int('COUNT_TOKENS_ABOVE_BYTES', 90_000, 0, 100_000_000);
  if (countTokensAboveBytes > maxPromptTokens) {
    // 内容块只剩纯文本类，纯文本下 1 token 至少 1 字节：字节数不超过上限的请求，token 数也不会超过——这个推理只在阈值 ≤ 上限时成立。
    problems.push('COUNT_TOKENS_ABOVE_BYTES 不能大于 MAX_PROMPT_TOKENS（否则字节阈值不能保证 token 不越线）');
  }

  const cfg: Config = {
    host: str('HOST', '0.0.0.0'),
    port: int('PORT', 8080, 1, 65535),
    databasePath: str('DATABASE_PATH', '/data/relay.sqlite'),
    // tools 会话整段原样发（压缩之后 App 不裁历史），请求体会一直长；4 MiB 的理由见 .env.example。
    maxBodyBytes: int('MAX_BODY_BYTES', 4 * 1024 * 1024, 1024, 32 * 1024 * 1024),

    anthropicApiKey,
    upstreamBaseUrl: str('UPSTREAM_BASE_URL') || undefined,
    // 一次掌柜请求的总时限 90 秒、SDK 重试 1 次（RULINGS H3-82；原来 180 秒、2 次）。依据是 Windows 评测会话 2026-11-13 实测（直连 API 15,017 次调用）：
    // 工具路线首轮最长 7.70 秒、后续轮最长 8.02 秒，带压缩的一轮 6.5 / 11 秒，跑满 12,000 上限的两次 63.8 / 66.6 秒——90 秒让跑满上限的也能自然结束。
    // App 那头的请求超时跟着是 100 秒（PROTOCOL §1「App ≥ 服务器 + 10 秒」，`RelayHTTP.keeperTimeout`）。
    upstreamTimeoutMs: int('UPSTREAM_TIMEOUT_MS', 90_000, 1_000, 3_600_000),
    upstreamMaxRetries: int('UPSTREAM_MAX_RETRIES', 1, 0, 5),

    appId,
    attestEnvs: effectiveAttestEnvs,
    attestRootCaPath: str('APP_ATTEST_ROOT_CA_PATH', '/app/certs/Apple_App_Attestation_Root_CA.pem'),
    attestRootCaSha256: str('APP_ATTEST_ROOT_CA_SHA256') || undefined,

    sessionSecret,
    // 会话票「几分钟到一小时」有效（RULINGS F8-46 第 4 层）：上限就是一小时，配不出更长的。
    sessionTtlSeconds: int('SESSION_TTL_SECONDS', 3600, 60, 3600),
    requestSignatureMaxSkewSeconds: int('REQUEST_SIGNATURE_MAX_SKEW_SECONDS', 300, 30, 900),
    production,
    devBypassToken: devBypassRaw && !devBypassRejectedInProduction ? devBypassRaw : undefined,
    devBypassRejectedInProduction,
    devBypassLegacySwitchSet,
    devBypassUpstream: production ? undefined : devBypassUpstreamValue,
    devBypassUpstreamRejectedInProduction,
    devBypassDailyRequests: int('DEV_BYPASS_DAILY_REQUESTS', 50, 1),
    devBypassDailyTokens: int('DEV_BYPASS_DAILY_TOKENS', 500_000, 1),

    model: str('MODEL', 'claude-haiku-5-5'),
    inferenceGeo,
    routes: {
      extract: {
        // 抽取那一跳 low（RULINGS H4-94，用户 2026-11-13 定；原来 high，了结 H1-79）。依据是 Windows 评测会话在真 Claude 上的数（WIN-014）：
        // 仍走抽取的 44 句 high / medium / low 各两遍，动词全同；耗时中位 2.73 / 2.23 / 1.17 秒。工具循环那一跳照旧 high（下面）。
        effort: effort('EXTRACT_EFFORT', 'low'),
        maxTokens: int('EXTRACT_MAX_TOKENS', 8_000, 1, MAX_TOKENS_CEILING),
      },
      tools: {
        effort: effort('TOOLS_EFFORT', 'high'),
        maxTokens: int('TOOLS_MAX_TOKENS', 12_000, 1, MAX_TOKENS_CEILING),
      },
    },
    compactTriggerTokens,
    // Windows 评测会话 2026-11-13 实测：3,054 次输出不少于 400 token 的调用，生成速度中位每秒 237、P99 307、最快 348；
    // 跑满 12,000 上限的两次是每秒 182–190。取 400：比实测最快的还快，按它估不会少记（docs/v7/ai/win/win-w6-review-20261113.zh-CN.md 问题 2）。
    maxOutputTokensPerSecond: int('MAX_OUTPUT_TOKENS_PER_SECOND', 400, 1, 100_000),
    maxPromptTokens,
    countTokensAboveBytes,
    countTokensAboveContextTokens: int('COUNT_TOKENS_ABOVE_CONTEXT_TOKENS', 60_000, 0, 1_000_000),
    conversationMemoryTtlSeconds: int('CONVERSATION_MEMORY_TTL_SECONDS', 1800, 60, 7 * 86_400),
    conversationMemoryMax: int('CONVERSATION_MEMORY_MAX', 20_000, 100, 10_000_000),
    promptCache: bool('PROMPT_CACHE', true),
    // extract 路线默认不加顶层自动缓存（第四轮 W6，审查清单 E3 第一项）：抽取是单次请求，顶层断点落在每次都不同的那句话后面，
    // 写进去的那段永远读不到——Windows 评测会话 2026-11-13 实测每句多写约 110 token。固定前缀靠 App 在 system 末尾放的显式断点照样缓存。
    extractPromptCache: bool('EXTRACT_PROMPT_CACHE', false),

    bundleId: appId.includes('.') ? appId.slice(appId.indexOf('.') + 1) : '',
    appStoreProductId: str('APPSTORE_PRODUCT_ID', DEFAULT_PRODUCT_ID),
    appStoreAllowSandbox: bool('APPSTORE_ALLOW_SANDBOX', false),
    appStoreRootCaPath: str('APPSTORE_ROOT_CA_PATH', '/app/certs/AppleRootCA-G3.cer'),
    appStoreRootCaSha256: str('APPSTORE_ROOT_CA_SHA256') || undefined,
    appStoreIssuerId: str('APPSTORE_ISSUER_ID') || undefined,
    appStoreKeyId: str('APPSTORE_KEY_ID') || undefined,
    appStorePrivateKeyPath: str('APPSTORE_PRIVATE_KEY_PATH') || undefined,
    appStoreTimeoutMs: int('APPSTORE_TIMEOUT_MS', 10_000, 1_000, 60_000),
    // 默认用新主机名；true 才回到旧的一对（两对都写死在 serverApi.ts，这里只是二选一）。
    appStoreApiLegacyHosts: bool('APPSTORE_API_LEGACY_HOSTS', false),
    // 每笔订阅每天：默认与「每台设备每天」同一个数（RULINGS F8 末尾总控推的默认值）。
    subscriptionDailyRequests: int('SUBSCRIPTION_DAILY_REQUESTS', 1000, 1),
    subscriptionDailyTokens: int('SUBSCRIPTION_DAILY_TOKENS', 10_000_000, 1),
    // 同时在用的设备数：默认 3（用户举的例子，RULINGS F8-46 第 5 层）。
    subscriptionMaxDevices: int('SUBSCRIPTION_MAX_DEVICES', 3, 1, 100),
    // 「同时在用」按一天算（RULINGS F9-52）。下限 3600 = 会话票最长能活多久（SESSION_TTL_SECONDS 的上限）：窗口不短于票，
    // 手里还有没过期的票的设备就一定还占着名额；上限 30 天是工程取值。
    subscriptionDeviceWindowSeconds: int('SUBSCRIPTION_DEVICE_WINDOW_SECONDS', 86_400, 3600, 30 * 86_400),
    // 每笔订阅按花费封顶（RULINGS F9-53，用户定的数）：每天 $1、每一期 $3（首月免费那一期同样）。
    subscriptionDailyBudgetUsd: num('SUBSCRIPTION_DAILY_BUDGET_USD', 1),
    subscriptionPeriodBudgetUsd: num('SUBSCRIPTION_PERIOD_BUDGET_USD', 3),

    // 一句话最多 8 次请求（1 抽取 + 6 轮工具 + 1 次重发）；算式见 .env.example（复审 R3-06）。
    deviceDailyRequests: int('DEVICE_DAILY_REQUESTS', 1000, 1),
    deviceDailyTokens: int('DEVICE_DAILY_TOKENS', 10_000_000, 1),
    deviceRequestsPerMinute: int('DEVICE_REQUESTS_PER_MINUTE', 60, 1),
    deviceMaxConcurrent: int('DEVICE_MAX_CONCURRENT', 2, 1, 100),
    globalDailyBudgetUsd: num('GLOBAL_DAILY_BUDGET_USD', 5),
    registrationsPerDay: int('REGISTRATIONS_PER_DAY', 500, 1),
    // 数据保留期（所有者 2026-11-16 定：设备 90 天没来就删、订阅到期或退款后 90 天删）。1–3650 天是工程取值；下限 1 天 > 会话票最长的 1 小时，理由见 store.ts。
    deviceRetentionDays: int('DEVICE_RETENTION_DAYS', 90, 1, 3650),
    subscriptionRetentionDays: int('SUBSCRIPTION_RETENTION_DAYS', 90, 1, 3650),
    // 换票的两道限速（第三轮 RS3，总控定的数）：正常一小时换一次票（票最长一小时），加上重启 App、被 401 之后重握手，一分钟到不了 6 次（总控估）；
    // 一笔订阅一天最多 3 台设备，所以每笔订阅给 12。范围 1–600 是工程取值。
    sessionExchangesPerMinutePerDevice: int('SESSION_EXCHANGES_PER_MINUTE_PER_DEVICE', 6, 1, 600),
    sessionExchangesPerMinutePerSubscription: int('SESSION_EXCHANGES_PER_MINUTE_PER_SUBSCRIPTION', 12, 1, 600),

    prices: {
      // 定价页原文（RULINGS C 段，2026-11-10 核）：claude-haiku-5-5，每百万 token，标准价。运行地点为 us 时的 1.1 倍在 inferenceGeoMultiplier 里。
      normal: {
        input: num('PRICE_INPUT_PER_MTOK', 0.1),
        cacheWrite: num('PRICE_CACHE_WRITE_PER_MTOK', 0.125),
        cacheRead: num('PRICE_CACHE_READ_PER_MTOK', 0.01),
        output: num('PRICE_OUTPUT_PER_MTOK', 0.5),
      },
      long: {
        input: num('PRICE_LONG_INPUT_PER_MTOK', 0.5),
        cacheWrite: num('PRICE_LONG_CACHE_WRITE_PER_MTOK', 0.625),
        cacheRead: num('PRICE_LONG_CACHE_READ_PER_MTOK', 0.05),
        output: num('PRICE_LONG_OUTPUT_PER_MTOK', 2.5),
      },
      longContextThreshold: int('PRICE_LONG_CONTEXT_THRESHOLD', 100_000, 1),
      inferenceGeoMultiplier: inferenceGeo === 'us' ? US_INFERENCE_PRICE_MULTIPLIER : 1,
    },

    qwen,
  };

  if (problems.length) throw new ConfigError(problems);
  return cfg;
}

/**
 * 只在真正起服务时检查（不放进 loadConfig，测试与工具脚本照常能读配置）。默认拒绝：缺一样就不起。
 * - 接受生产环境设备时，必须钉住苹果 App Attest 根证书的指纹（总控裁定 10）；
 * - 生产配置下不许有开发旁路的任何痕迹；
 * - 生产配置下验订阅要的东西必须齐：苹果根证书（Apple Root CA - G3）的指纹、App Store Server API 的三样凭据。
 */
export function startupProblems(cfg: Config): string[] {
  const problems: string[] = [];
  if (cfg.attestEnvs.includes('production') && !cfg.attestRootCaSha256) {
    problems.push(
      'APP_ATTEST_ENV 含 production 时必须设置 APP_ATTEST_ROOT_CA_SHA256（苹果 App Attest 根证书的 SHA-256 指纹，核对方法见 README 第 3 节）',
    );
  }
  if (cfg.devBypassRejectedInProduction) {
    problems.push(
      '生产配置（NODE_ENV=production，或 APP_ATTEST_ENV 含 production）下不允许设置 DEV_BYPASS_TOKEN：把这一行从 .env 删掉再启动。' +
        '要用开发旁路，另起一台只收开发设备的服务（NODE_ENV=development 且 APP_ATTEST_ENV=development）',
    );
  }
  if (cfg.devBypassUpstreamRejectedInProduction) {
    problems.push(
      '生产配置（NODE_ENV=production，或 APP_ATTEST_ENV 含 production）下不允许设置 DEV_BYPASS_UPSTREAM（它只给开发旁路选上游，生产里没有旁路）：把这一行从 .env 删掉再启动',
    );
  }
  if (cfg.devBypassLegacySwitchSet) {
    problems.push('DEV_BYPASS_ALLOW_IN_PRODUCTION 已经取消（生产配置下不再有任何办法打开开发旁路）：把这一行从 .env 删掉');
  }
  if (cfg.production) {
    if (!cfg.appStoreRootCaSha256) {
      problems.push('生产配置下必须设置 APPSTORE_ROOT_CA_SHA256（Apple Root CA - G3 的 SHA-256 指纹，核对方法见 README「订阅」一节）');
    }
    const missing = [
      ['APPSTORE_ISSUER_ID', cfg.appStoreIssuerId],
      ['APPSTORE_KEY_ID', cfg.appStoreKeyId],
      ['APPSTORE_PRIVATE_KEY_PATH', cfg.appStorePrivateKeyPath],
    ].filter(([, v]) => !v);
    if (missing.length) {
      problems.push(
        `生产配置下必须设置 ${missing.map(([k]) => k).join('、')}（App Store Server API 的凭据：服务器要自己去苹果查订阅，缺了就一个会话都发不出去）`,
      );
    }
  }
  return problems;
}

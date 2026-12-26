// 通义千问接口探针（设计稿 U3）：把 DESIGN.md「没查到」的那几处，在真接口上各核一次，**只打印字段级结论**。
// 它是个手动跑的小工具，**不是服务的一部分**（服务不 import 它），跟 src/admin.ts 同一个套路：
//   cd relay && npm run build && QWEN_API_KEY=… node dist/probe-qwen.js [--fixture <relay/test/review2/fixtures/tools-round1.body.json>]
// ⛔ 真跑要所有者点头（每次约 16 次调用、几分钱），key 由他自己填在命令行 / 环境里；本仓库里任何人（含自动化）都不要代他跑，也不要把 key 写进任何文件。
// 环境变量：只读 QWEN_* 与 CNY_PER_USD；环境里设了 ANTHROPIC_CUSTOM_HEADERS ⇒ 拒绝（SDK 无条件读它、会把里面的头发给百炼）。
// 两个客户端都给了非 null 的 apiKey，所以 SDK 不读 ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN（出处：SDK 1.8.0 client.js 构造函数）。
// 配置：用 loadConfig 取 `cfg.qwen`（复用全部默认值与校验：QWEN_BASE_URL、QWEN_MODEL、思考开关、max_tokens…，环境里只读 QWEN_* 与 CNY_PER_USD）。
// 与千问无关的必填项（ANTHROPIC_API_KEY / APP_ID / SESSION_SECRET）用下面写死的、一眼认得出来的占位补齐，强制 QWEN_ENABLED=true，
// CNY_PER_USD 没给就补一个占位 7（探针不算钱）；UPSTREAM_MAX_RETRIES 强制 0（探针的调用次数要精确，不让 SDK 悄悄重发）。这些占位从不发给任何人。
// 参数一律从 buildQwenParams 出（再按每一项要核的东西改一两个键），客户端用 createQwenClient（P0 的第二个客户端除外）。
//
// 要核的 13 项（每项一行 `<id>: key=value …`；括号里是调用次数，合计约 16 次）：
//   P0 auth（2）                    Authorization: Bearer 与只带 x-api-key 两种认证写法各通不通；都不通 ⇒ 后面不跑、exit 1
//   P1 extract_basic（1）           思考关 + json_schema 输出结构 + max_tokens 8000：状态、停因、文字能不能 JSON.parse、message_start / 最终 usage 有哪些字段、见到的事件与 delta 类型
//   P2 thinking_enabled_no_budget   thinking {type:enabled} 不带预算：收不收、有没有 thinking 块、signature 是 有 / 空串 / 没有、思考文字的字符数
//   P3 thinking_budget              thinking {type:enabled, budget_tokens:1024}：收不收
//   P4 effort                       output_config.effort:"low"：收不收
//   P5 tools_with_thinking          system + 工具 + 思考开：状态、停因、tool_use 个数、工具名是否都在工具表里、input 是不是对象、耗时
//   P6 tool_choice_any（2）         tool_choice {type:any}，思考开 / 关各一次：收不收（文档说 qwen 思考模式不支持 required = any）
//   P7 cache_block（2）             同一个带块级 cache_control 的请求连发两次：两次的 cache_creation / cache_read 各多少
//   P8 cache_top_level              顶层 cache_control {type:ephemeral}：收不收
//   P9 json_truncation              json_schema + max_tokens 32：停因、文字能不能 parse（设了很小的 max_tokens 会不会把 JSON 截断）
//   P10 error_shape                 model 换成不存在的名字：HTTP 状态、错误体顶层键名、error 里的键名、码、回包头有没有 retry-after / 请求号
//   P11 count_tokens                /v1/messages/count_tokens：通不通（设计稿按「没有」设计）
//   P12 history_thinking_block      历史里放一条带「没有签名的 thinking 块」的 assistant 消息：收不收
// 末尾一行 `summary: calls=<实发次数> ms=<总耗时>`。
//
// 不在探针里触发、所以**没核**的两样：
//   · 内容审查拦截（DataInspectionFailed 的 HTTP 状态与错误体形状、流里被拦怎么报）：不能故意发违规内容；
//   · 限流（429 / Retry-After 回不回）：打不出来，也不该去打。
//   这两样 upstream-qwen.ts 的 mapQwenError / isQwenContentBlocked 按两种错误体形状都认、拿不准落最保守的码，上线后看日志里的 upstream_status / upstream_type 再收紧。
//
// 输出纪律（test/cn/probe-qwen.test.ts 钉着）：**绝不打印 key、模型回的文字 / 思考 / 工具参数的值、上游错误的 message 原文**；
// 只打印状态码、布尔、计数、字段名、过了形状检查（/^[A-Za-z0-9._-]{1,64}$/，不过写 other）的码。每一行都匹配 /^[a-z0-9_]+: /。
// --fixture 给的样本（App 真代码写出来的请求体：静态规则 + 40 个工具 + 稿图数据集里的一句话，没有任何用户数据）会原样发给真接口；P1 用同目录的 extract-one.body.json（没有就用内置的小样本）。

import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import Anthropic from '@anthropic-ai/sdk';
import { ConfigError, loadConfig, type QwenConfig } from './config.js';
import { createQwenClient, buildQwenParams, qwenErrorCode, qwenErrorCodes } from './keeper/upstream-qwen.js';
import { sanitizeKeeperBody, type KeeperRequest } from './keeper/sanitize.js';

const SHAPE = /^[A-Za-z0-9._-]{1,64}$/;
/** 上游给的任何名字 / 码（外部输入）过形状检查才能打印，否则写 other。 */
const safe = (v: unknown): string => (typeof v === 'string' && SHAPE.test(v) ? v : 'other');
/** 一组名字 → 去重、逗号连起来（没有 = none）。 */
const names = (xs: Iterable<unknown>): string => {
  const out = [...new Set([...xs].map(safe))];
  return out.length ? out.join(',') : 'none';
};

type Field = string | number | boolean | undefined;
const line = (id: string, fields: Record<string, Field>): string =>
  `${id}: ${Object.entries(fields)
    .filter(([, v]) => v !== undefined)
    .map(([k, v]) => `${k}=${String(v)}`)
    .join(' ')}`;

// ---- 与千问无关的必填项：写死的占位（不是任何真值）----
const PLACEHOLDER_ENV = {
  ANTHROPIC_API_KEY: 'probe-placeholder-NOT-A-REAL-KEY-0000',
  APP_ID: 'PROBE00000.probe.placeholder',
  SESSION_SECRET: 'probe-placeholder-session-secret-0123456789-abcdef',
};
const PLACEHOLDER_CNY_PER_USD = '7';

/** 内置的小样本（没给 --fixture 时用）。system 要够长：显式缓存至少 1,024 token（context-cache 页）。 */
const BUILTIN_SYSTEM_TEXT = 'You are a bookkeeping assistant. Answer with the requested JSON only. '.repeat(120);
const BUILTIN_FORMAT = {
  type: 'json_schema',
  schema: { type: 'object', properties: { verb: { type: 'string' } }, required: ['verb'], additionalProperties: false },
};
const BUILTIN_TOOLS = [
  { name: 'get_spending', description: 'Total spending in a range', input_schema: { type: 'object', properties: { range: { type: 'string' } } } },
  { name: 'show_receipts', description: 'List recent receipts', input_schema: { type: 'object', properties: { limit: { type: 'number' } } } },
];

interface Samples {
  extract: KeeperRequest;
  extractLabel: 'extract_one' | 'none';
  tools: KeeperRequest;
  toolsLabel: 'tools_round1' | 'none';
}

function loadSamples(fixturePath: string | undefined): Samples {
  const builtinExtract = sanitizeKeeperBody({
    route: 'extract',
    request: {
      system: [{ type: 'text', text: BUILTIN_SYSTEM_TEXT, cache_control: { type: 'ephemeral' } }],
      messages: [{ role: 'user', content: '电费 120' }],
      output_config: { format: BUILTIN_FORMAT },
    },
  });
  const builtinTools = sanitizeKeeperBody({
    route: 'tools',
    conversation_id: 'probe_tools',
    request: { system: 'Use the tools when needed.', tools: BUILTIN_TOOLS, messages: [{ role: 'user', content: '这个月花了多少，再列最近三笔小票' }] },
  });
  if (!fixturePath) return { extract: builtinExtract, extractLabel: 'none', tools: builtinTools, toolsLabel: 'none' };
  const tools = sanitizeKeeperBody(JSON.parse(readFileSync(fixturePath, 'utf8')));
  let extract = builtinExtract;
  let extractLabel: Samples['extractLabel'] = 'none';
  try {
    extract = sanitizeKeeperBody(JSON.parse(readFileSync(join(dirname(fixturePath), 'extract-one.body.json'), 'utf8')));
    extractLabel = 'extract_one';
  } catch {
    // 同目录没有 extract-one 样本：P1 用内置的小样本（输出里写 fixture=none）
  }
  return { extract, extractLabel, tools, toolsLabel: 'tools_round1' };
}

// ---- 一次调用（流式，与服务一样用 messages.stream），收字段级结论 ----
interface CallResult {
  ok: boolean;
  /** HTTP 状态（成功 = 200 一类；连不上 = undefined）。 */
  status: number | undefined;
  ms: number;
  message?: Anthropic.Message;
  eventTypes: string[];
  deltaTypes: string[];
  startUsageKeys: string[];
  /** 出错时：错误对象（只在探针里取字段，不打印原文）。 */
  error?: unknown;
}

let callCounter = 0;
async function call(client: Anthropic, params: Record<string, unknown>): Promise<CallResult> {
  callCounter++;
  const t0 = performance.now();
  const eventTypes: string[] = [];
  const deltaTypes: string[] = [];
  let startUsageKeys: string[] = [];
  const stream = client.messages.stream(params as unknown as Anthropic.MessageCreateParamsStreaming);
  stream.on('error', () => {});
  stream.on('streamEvent', (ev) => {
    eventTypes.push(ev.type);
    const delta = (ev as unknown as { delta?: { type?: unknown } }).delta;
    if (delta && typeof delta.type === 'string') deltaTypes.push(delta.type);
    if (ev.type === 'message_start') startUsageKeys = Object.keys(ev.message.usage ?? {});
  });
  try {
    const message = await stream.finalMessage();
    return { ok: true, status: stream.response?.status ?? 200, ms: Math.round(performance.now() - t0), message, eventTypes, deltaTypes, startUsageKeys };
  } catch (error) {
    const status = error instanceof Anthropic.APIError && typeof error.status === 'number' ? error.status : undefined;
    return { ok: false, status, ms: Math.round(performance.now() - t0), eventTypes, deltaTypes, startUsageKeys, error };
  }
}

const statusText = (r: CallResult) => (r.status === undefined ? 'none' : String(r.status));
/** 被上游收下了吗：2xx = 收；4xx / 5xx / 连不上 = 没收（错误细节另报）。 */
const errorCode = (r: CallResult): string | undefined => (r.ok ? undefined : safe(qwenErrorCode(r.error) ?? 'none'));
const textOf = (m: Anthropic.Message) => m.content.map((b) => (b.type === 'text' ? b.text : '')).join('');
const parses = (text: string): boolean => {
  try {
    JSON.parse(text);
    return true;
  } catch {
    return false;
  }
};
const toolUses = (m: Anthropic.Message) => m.content.filter((b): b is Anthropic.ToolUseBlock => b.type === 'tool_use');
/** 失败时多报一个码（只在失败时出现，成功就不写）。 */
const failFields = (r: CallResult): Record<string, Field> => (r.ok ? {} : { code: errorCode(r) });

export async function runProbe(argv: string[], env: Record<string, string | undefined>, out: (s: string) => void): Promise<number> {
  const key = (env.QWEN_API_KEY ?? '').trim();
  if (!key) {
    out('usage: QWEN_API_KEY=… node dist/probe-qwen.js [--fixture <tools-round1.body.json 的路径>]（key 没设：一个请求都没发）');
    return 2;
  }
  // Anthropic 的 SDK 构造客户端时无条件读 process.env.ANTHROPIC_CUSTOM_HEADERS、并进每个请求的头（SDK 1.8.0 client.js 构造函数）：设了它，探针的请求会把这些头发给百炼。
  // 探针的两个客户端都给了非 null 的 apiKey，所以 SDK 不会去读 ANTHROPIC_API_KEY / ANTHROPIC_AUTH_TOKEN（同一处）；这一个读不掉，只能拒绝。
  if ((env.ANTHROPIC_CUSTOM_HEADERS ?? '').trim() || (globalThis.process?.env?.ANTHROPIC_CUSTOM_HEADERS ?? '').trim()) {
    out('custom_headers: ok=false reason=ANTHROPIC_CUSTOM_HEADERS_is_set（SDK 会把它里面的头也发给百炼；先把它从环境里去掉。一个请求都没发）');
    return 2;
  }
  const fi = argv.indexOf('--fixture');
  const fixturePath = fi >= 0 ? argv[fi + 1] : undefined;
  if (fi >= 0 && !fixturePath) {
    out('usage: --fixture 后面要跟样本文件的路径（一个请求都没发）');
    return 2;
  }
  let samples: Samples;
  try {
    samples = loadSamples(fixturePath);
  } catch {
    out('fixture: ok=false reason=unreadable_or_invalid（一个请求都没发）');
    return 2;
  }

  // 只读 QWEN_* 与 CNY_PER_USD；别的环境变量（尤其是真的 Anthropic key）一概不看。
  const passthrough = Object.fromEntries(Object.entries(env).filter(([k, v]) => v !== undefined && (k.startsWith('QWEN_') || k === 'CNY_PER_USD')));
  let cfg;
  try {
    cfg = loadConfig({
      ...PLACEHOLDER_ENV,
      ...passthrough,
      QWEN_ENABLED: 'true',
      QWEN_API_KEY: key,
      CNY_PER_USD: (env.CNY_PER_USD ?? '').trim() || PLACEHOLDER_CNY_PER_USD,
      UPSTREAM_MAX_RETRIES: '0',
    });
  } catch (e) {
    if (e instanceof ConfigError) {
      out(line('config_error', { problems: e.problems.length, hint: 'check_QWEN_vars' }));
      return 2;
    }
    throw e;
  }
  const q: QwenConfig = cfg.qwen;
  callCounter = 0;
  const t0 = performance.now();

  // ---- P0：两种认证写法 ----
  const bearerClient = createQwenClient(cfg); // SDK 默认：Authorization: Bearer
  // 只带 x-api-key：apiKey 仍交给 SDK（这样它不会去走默认凭据链、读本机别的凭据），再把 Authorization 头显式去掉（null = 不发），另加 x-api-key。
  const xKeyClient = new Anthropic({
    apiKey: key,
    baseURL: q.baseUrl,
    maxRetries: 0,
    timeout: cfg.upstreamTimeoutMs,
    logLevel: 'off',
    defaultHeaders: { 'x-api-key': key, Authorization: null },
  });
  const tiny = (extra: Record<string, unknown> = {}) => ({ model: q.model, max_tokens: 16, thinking: { type: 'disabled' }, messages: [{ role: 'user', content: 'hi' }], ...extra });
  const bearer = await call(bearerClient, tiny());
  const xKey = await call(xKeyClient, tiny());
  const authOk = bearer.ok || xKey.ok;
  out(line('auth', { bearer: statusText(bearer), x_api_key: statusText(xKey), ok: authOk, use: bearer.ok ? 'bearer' : xKey.ok ? 'x_api_key' : 'none' }));
  if (!authOk) {
    out(line('summary', { calls: callCounter, ms: Math.round(performance.now() - t0) }));
    return 1;
  }
  const client = bearer.ok ? bearerClient : xKeyClient;

  /** 每一项：一个 try，一项出意外不影响后面的（只报异常的类名）。 */
  const probe = async (id: string, fn: () => Promise<Record<string, Field>>) => {
    try {
      out(line(id, await fn()));
    } catch (e) {
      out(line(id, { error: 'exception', name: safe(e instanceof Error ? e.name : 'unknown') }));
    }
  };
  const p1 = buildQwenParams(q, samples.extract) as Record<string, unknown>; // 思考关 + 输出结构 + max_tokens 8000
  const tools = buildQwenParams(q, samples.tools) as Record<string, unknown>; // 思考开（QWEN_TOOLS_THINKING）
  const think = (type: 'enabled' | 'disabled', budget?: number) => ({ thinking: budget === undefined ? { type } : { type, budget_tokens: budget } });

  await probe('extract_basic', async () => {
    const r = await call(client, p1);
    const m = r.message;
    return {
      status: statusText(r),
      stop_reason: m ? safe(m.stop_reason) : undefined,
      json_parse: m ? parses(textOf(m)) : undefined,
      start_usage_keys: names(r.startUsageKeys),
      final_usage_keys: m ? names(Object.keys(m.usage ?? {})) : undefined,
      events: names(r.eventTypes),
      deltas: names(r.deltaTypes),
      fixture: samples.extractLabel,
      ms: r.ms,
      ...failFields(r),
    };
  });

  await probe('thinking_enabled_no_budget', async () => {
    const r = await call(client, { ...p1, ...think('enabled') });
    const blocks = (r.message?.content ?? []).filter((b): b is Anthropic.ThinkingBlock => b.type === 'thinking');
    const sigs = new Set(
      blocks.map((b) => {
        const s = (b as unknown as { signature?: unknown }).signature;
        return typeof s === 'string' ? (s.length > 0 ? 'present' : 'empty') : 'absent';
      }),
    );
    return {
      status: statusText(r),
      accepted: r.ok,
      thinking_blocks: blocks.length,
      signature: blocks.length === 0 ? 'n/a' : sigs.size === 1 ? [...sigs][0] : 'mixed',
      thinking_chars: blocks.reduce((n, b) => n + (typeof b.thinking === 'string' ? b.thinking.length : 0), 0),
      deltas: names(r.deltaTypes),
      ms: r.ms,
      ...failFields(r),
    };
  });

  await probe('thinking_budget', async () => {
    const r = await call(client, { ...p1, ...think('enabled', 1024) });
    return { status: statusText(r), accepted: r.ok, thinking_blocks: (r.message?.content ?? []).filter((b) => b.type === 'thinking').length, ms: r.ms, ...failFields(r) };
  });

  await probe('effort', async () => {
    const r = await call(client, { ...p1, output_config: { ...(p1.output_config as object), effort: 'low' } });
    return { status: statusText(r), accepted: r.ok, ms: r.ms, ...failFields(r) };
  });

  await probe('tools_with_thinking', async () => {
    const r = await call(client, tools);
    const m = r.message;
    const uses = m ? toolUses(m) : [];
    const known = new Set((samples.tools.tools ?? []).map((t) => (t as { name?: string }).name));
    return {
      status: statusText(r),
      stop_reason: m ? safe(m.stop_reason) : undefined,
      tool_use_count: m ? uses.length : undefined,
      tool_names_known: m ? (uses.length === 0 ? 'n/a' : uses.every((u) => known.has(u.name))) : undefined,
      input_is_object: m ? (uses.length === 0 ? 'n/a' : uses.every((u) => typeof u.input === 'object' && u.input !== null && !Array.isArray(u.input))) : undefined,
      thinking_blocks: m ? m.content.filter((b) => b.type === 'thinking').length : undefined,
      fixture: samples.toolsLabel,
      ms: r.ms,
      ...failFields(r),
    };
  });

  await probe('tool_choice_any', async () => {
    const on = await call(client, { ...tools, tool_choice: { type: 'any' }, ...think('enabled') });
    const off = await call(client, { ...tools, tool_choice: { type: 'any' }, ...think('disabled') });
    return {
      thinking_on_status: statusText(on),
      thinking_on_accepted: on.ok,
      thinking_on_code: on.ok ? undefined : errorCode(on),
      thinking_off_status: statusText(off),
      thinking_off_accepted: off.ok,
      thinking_off_code: off.ok ? undefined : errorCode(off),
      ms: on.ms + off.ms,
    };
  });

  await probe('cache_block', async () => {
    const params = { ...p1, max_tokens: 64 }; // system 末尾的块上带 cache_control（内置样本与 extract-one 样本都带）
    const a = await call(client, params);
    const b = await call(client, params);
    const u = (r: CallResult) => (r.message?.usage ?? {}) as unknown as Record<string, unknown>;
    const n = (v: unknown) => (typeof v === 'number' && Number.isFinite(v) ? v : 'none');
    return {
      first_status: statusText(a),
      first_cache_creation: n(u(a).cache_creation_input_tokens),
      first_cache_read: n(u(a).cache_read_input_tokens),
      second_status: statusText(b),
      second_cache_creation: n(u(b).cache_creation_input_tokens),
      second_cache_read: n(u(b).cache_read_input_tokens),
      fixture: samples.extractLabel,
      ms: a.ms + b.ms,
    };
  });

  await probe('cache_top_level', async () => {
    const r = await call(client, { ...p1, max_tokens: 64, cache_control: { type: 'ephemeral' } });
    return { status: statusText(r), accepted: r.ok, ms: r.ms, ...failFields(r) };
  });

  await probe('json_truncation', async () => {
    const r = await call(client, { ...p1, max_tokens: 32 });
    const m = r.message;
    return { status: statusText(r), stop_reason: m ? safe(m.stop_reason) : undefined, json_parse: m ? parses(textOf(m)) : undefined, ms: r.ms, ...failFields(r) };
  });

  await probe('error_shape', async () => {
    const r = await call(client, { ...p1, max_tokens: 16, model: 'qwen-probe-no-such-model' });
    if (r.ok) return { status: statusText(r), unexpected_success: true };
    const err = r.error instanceof Anthropic.APIError ? r.error : undefined;
    const body = err && typeof err.error === 'object' && err.error !== null ? (err.error as Record<string, unknown>) : undefined;
    const inner = body && typeof body.error === 'object' && body.error !== null ? (body.error as Record<string, unknown>) : undefined;
    const has = (h: string) => err?.headers?.get?.(h) != null;
    return {
      status: statusText(r),
      body_keys: names(Object.keys(body ?? {})),
      error_keys: inner ? names(Object.keys(inner)) : 'n/a',
      code: safe(qwenErrorCode(err) ?? 'none'),
      codes: names(qwenErrorCodes(err)),
      retry_after_header: has('retry-after'),
      request_id_header: has('x-request-id') || has('request-id') || has('x-dashscope-request-id'),
      ms: r.ms,
    };
  });

  await probe('count_tokens', async () => {
    callCounter++;
    const t1 = performance.now();
    try {
      const res = await client.messages.countTokens({ model: q.model, messages: [{ role: 'user', content: 'hi' }] });
      return { status: 200, ok: true, input_tokens: typeof res.input_tokens === 'number' ? res.input_tokens : 'none', ms: Math.round(performance.now() - t1) };
    } catch (e) {
      const status = e instanceof Anthropic.APIError && typeof e.status === 'number' ? e.status : 'none';
      return { status, ok: false, code: safe(qwenErrorCode(e) ?? 'none'), ms: Math.round(performance.now() - t1) };
    }
  });

  await probe('history_thinking_block', async () => {
    const messages = [
      { role: 'user', content: '电费 120' },
      { role: 'assistant', content: [{ type: 'thinking', thinking: '先想一想。' }, { type: 'text', text: '{"verb":"log"}' }] }, // 没有 signature
      { role: 'user', content: '再记一笔 水费 30' },
    ];
    const r = await call(client, { ...p1, max_tokens: 256, messages });
    return { status: statusText(r), accepted: r.ok, ms: r.ms, ...failFields(r) };
  });

  out(line('summary', { calls: callCounter, ms: Math.round(performance.now() - t0) }));
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = await runProbe(process.argv.slice(2), process.env, (s) => process.stdout.write(s + '\n'));
}

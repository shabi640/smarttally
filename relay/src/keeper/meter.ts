// 一次转发的记账（复审 · 高 2；第四轮 W6 改了中止那一半，审查清单 E1；对方复查之后又收紧了一次）：
// - 收到 message_start（上游已经开始处理、已经计费）就先记输入侧（input + 缓存读写）；
// - 正常结束时按最终 usage 补足差额（输出、压缩步、上游在 message_delta 里修正的输入）；
// - 没拿到最终用量就结束的（客户端断开 / 总时限到点 / 流中途出错），按上限补记：
//   · 收到过 message_delta ⇒ 最终用量其实已经到了（它的计数是累计值，Anthropic 流式文档原话 "cumulative"），就按它记；
//   · 收到过 message_start、没收到 message_delta ⇒ 输入照 message_start；输出 = min(max_tokens, max(已知的 output_tokens,
//     ⌈收到 message_start 之后经过的秒数 × 每秒最多生成的 token⌉))。每秒多少是配置 MAX_OUTPUT_TOKENS_PER_SECOND（默认 400，
//     Windows 评测会话 2026-11-13 实测最快每秒 348，按它估不会少记）。第一版一律按 max_tokens 记，对方用真上游量出来一次断开是正常请求的 28 倍。
//     原来更早的做法是按「已收到的字节」估：思考文本默认不返回，模型在「想」的那一段一个字节都看不见，估出来是 0；
//   · 连 message_start 都没收到 ⇒ 由调用方说记不记（app.ts 按「谁结束的」分：客户端断开的不记——对方的旁证是发出 0.15 / 0.4 秒后断开时
//     上游没处理完输入；上游明确回了错、根本没连上的不记；我们自己的总时限到点、SDK 超时这类上游可能已经在算的，才记）：
//     记的话输入按 `inputEstimate`、输出按 max_tokens。
// 三本账（设备日 token、订阅的每天 / 每期花费、全局日预算）都从下面的 add() 记同一批增量，所以上面每一种都三本一起记。
// 已知还看不见的：压缩那一步（usage.iterations 里 type=compaction）的用量只在最终 usage 里出现，中止时补不进来。

import type Anthropic from '@anthropic-ai/sdk';
import type { Prices } from '../config.js';
import type { Store } from '../store.js';
import { priceOf, summarizeUsage } from './pricing.js';

export interface MeterResult {
  inputTokens: number;
  cacheReadTokens: number;
  cacheWriteTokens: number;
  outputTokens: number;
  compactions: number;
  costUsd: number;
  contextTokens: number; // 本轮结束时的上下文规模：输入侧之和 + 输出（给会话记忆用；estimated 的不进会话记忆，见 app.ts 的 record）
  estimated: boolean;
}

/** 没拿到最终用量时按什么上限记（调用方按路线与这次请求给）。 */
export interface MeterLimits {
  /** 这条路线钉死的 max_tokens：输出的上限。 */
  maxOutputTokens: number;
  /** 连 message_start 都没收到、调用方又说要记时，输入按这个数记（调用方算：量过 token 就用量的数，否则按请求体估，不超过硬闸）。 */
  inputEstimate: number;
  /** 每秒最多生成多少 token（`MAX_OUTPUT_TOKENS_PER_SECOND`）：收到 message_start 之后中止的，输出按「经过的秒数 × 它」估。 */
  outputTokensPerSecond: number;
  /** 钟（Unix 毫秒）：生产是 Date.now，测试注入。 */
  now: () => number;
}

export class RequestMeter {
  private tokens = 0;
  private micro = 0;
  private started = false;
  private finished = false;
  /** message_start 里的用量（输入侧）：中止时 SDK 的快照可能已经清掉了，从这里接着算。 */
  private startUsage: Anthropic.Beta.BetaUsage | undefined;
  /** 收到 message_start 的时刻（毫秒）。 */
  private startedAtMs = 0;

  constructor(
    private readonly store: Store,
    private readonly prices: Prices,
    private readonly deviceId: string,
    private readonly day: string,
    /** 这次请求记在哪笔订阅名下（原始交易号）；开发旁路没有订阅 = undefined。 */
    private readonly subscriptionId: string | undefined,
    private readonly limits: MeterLimits,
  ) {}

  get hasStarted() {
    return this.started;
  }

  private add(tokens: number, micro: number, inTok: number, outTok: number) {
    const dTok = Math.max(0, tokens - this.tokens);
    const dMicro = Math.max(0, micro - this.micro);
    if (dTok) this.store.addDeviceTokens(this.deviceId, this.day, dTok);
    // 订阅名下：token 与花费都记，花费与下一行全局预算是同一批增量、同一套单价（RULINGS F9-53 的每天 / 每期两道限看它）。
    if (this.subscriptionId && (dTok || dMicro)) this.store.addSubscriptionSpend(this.subscriptionId, this.day, dTok, dMicro);
    this.store.addGlobalUsage(this.day, dMicro, inTok, outTok, this.started ? 0 : 1);
    this.tokens = Math.max(this.tokens, tokens);
    this.micro = Math.max(this.micro, micro);
  }

  /** message_start：先把输入侧记上。 */
  onStart(usage: Anthropic.Beta.BetaUsage) {
    if (this.started || this.finished) return;
    this.startUsage = usage;
    this.startedAtMs = this.limits.now();
    const part = {
      input_tokens: usage.input_tokens,
      cache_creation_input_tokens: usage.cache_creation_input_tokens,
      cache_read_input_tokens: usage.cache_read_input_tokens,
      output_tokens: 0,
    };
    const p = priceOf(part, this.prices);
    const inTok = (usage.input_tokens ?? 0) + (usage.cache_creation_input_tokens ?? 0) + (usage.cache_read_input_tokens ?? 0);
    this.add(p.tokens, Math.round(p.usd * 1_000_000), inTok, 0);
    this.started = true;
  }

  /** 正常结束：按最终 usage 补差额。 */
  finish(usage: Anthropic.Beta.BetaUsage, estimated = false): MeterResult {
    if (!this.started) this.onStart(usage);
    const s = summarizeUsage(usage, this.prices);
    const already = this.finished;
    this.finished = true;
    if (!already) {
      const startIn = this.tokens; // onStart 时记的输入侧 token
      // 全局表里的 input_tokens 只补差（onStart 已经记过一份输入侧）；压缩步的 token 也算在这里
      const extraIn = Math.max(0, s.totalTokens - s.outputTokens - startIn);
      this.add(s.totalTokens, Math.round(s.costUsd * 1_000_000), extraIn, s.outputTokens);
    }
    return {
      inputTokens: s.inputTokens,
      cacheReadTokens: s.cacheReadTokens,
      cacheWriteTokens: s.cacheWriteTokens,
      outputTokens: s.outputTokens,
      compactions: s.compactions,
      costUsd: s.costUsd,
      contextTokens: s.inputTokens + s.cacheReadTokens + s.cacheWriteTokens + s.outputTokens,
      estimated,
    };
  }

  /**
   * 没拿到最终用量就结束了（中止 / 超时 / 出错 / 客户端断开）：按文件头那三档补记。
   * `chargeUnstarted`：连 message_start 都没收到时记不记（调用方判；收到过 message_start 就不看它）。
   */
  abort(snapshot: Anthropic.Beta.BetaMessage | undefined, chargeUnstarted: boolean): MeterResult | undefined {
    if (this.finished) return undefined;
    // message_delta 到过（stop_reason 有值）：最终用量已经在快照里了。
    if (snapshot?.stop_reason) return this.finish(snapshot.usage);
    const seen = snapshot?.usage ?? this.startUsage;
    if (this.started && seen) {
      // 整数毫秒乘每秒 token 再除以 1000 向上取整：0.2 秒 × 400 = 80，不出浮点的零头。
      const elapsedMs = Math.max(0, this.limits.now() - this.startedAtMs);
      const byTime = Math.ceil((elapsedMs * this.limits.outputTokensPerSecond) / 1000);
      const output = Math.min(this.limits.maxOutputTokens, Math.max(seen.output_tokens ?? 0, byTime));
      return this.finish({ ...seen, output_tokens: output } as Anthropic.Beta.BetaUsage, true);
    }
    if (!chargeUnstarted) return undefined;
    const usage = {
      input_tokens: this.limits.inputEstimate,
      cache_creation_input_tokens: 0,
      cache_read_input_tokens: 0,
      output_tokens: this.limits.maxOutputTokens,
    };
    return this.finish(usage as Anthropic.Beta.BetaUsage, true);
  }
}

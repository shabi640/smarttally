// 内存里的限速器：每分钟滑动窗口 + 同时进行中的请求数。
// 只在单实例部署下准确（compose 里就是一个 relay 容器）；重启后清零，日额度在 SQLite 里不受影响。

export class SlidingWindowLimiter {
  private readonly hits = new Map<string, number[]>();

  constructor(
    private readonly limit: number,
    private readonly windowMs: number,
  ) {}

  /** 记一次；超限时不记，返回需要等待的秒数（≥1）。没超限返回 0。 */
  hit(key: string, nowMs: number): number {
    const from = nowMs - this.windowMs;
    const list = (this.hits.get(key) ?? []).filter((t) => t > from);
    if (list.length >= this.limit) {
      this.hits.set(key, list);
      return Math.max(1, Math.ceil((list[0]! + this.windowMs - nowMs) / 1000));
    }
    list.push(nowMs);
    this.hits.set(key, list);
    return 0;
  }

  sweep(nowMs: number) {
    const from = nowMs - this.windowMs;
    for (const [k, list] of this.hits) {
      const kept = list.filter((t) => t > from);
      if (kept.length) this.hits.set(k, kept);
      else this.hits.delete(k);
    }
  }
}

export class ConcurrencyLimiter {
  private readonly active = new Map<string, number>();

  constructor(private readonly limit: number) {}

  tryAcquire(key: string): boolean {
    const n = this.active.get(key) ?? 0;
    if (n >= this.limit) return false;
    this.active.set(key, n + 1);
    return true;
  }

  release(key: string) {
    const n = (this.active.get(key) ?? 1) - 1;
    if (n <= 0) this.active.delete(key);
    else this.active.set(key, n);
  }
}

/** UTC 日期 YYYY-MM-DD。日额度按 UTC 零点翻篇。 */
export function utcDay(nowMs: number): string {
  return new Date(nowMs).toISOString().slice(0, 10);
}

export function secondsUntilUtcMidnight(nowMs: number): number {
  const d = new Date(nowMs);
  const next = Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
  return Math.max(1, Math.ceil((next - nowMs) / 1000));
}

/**
 * 会话记忆（总控裁定 8）：按（设备, conversation_id）记住上一次响应结束时的真实上下文规模（usage 输入侧之和 + 输出），
 * 下次同一会话的请求若记下的规模已经不小，就先数 token 再转发。带 TTL 与容量上限；只在内存里，重启清零。
 */
export class ConversationMemory {
  private readonly map = new Map<string, { tokens: number; expiresAt: number }>();

  constructor(
    private readonly ttlMs: number,
    private readonly max: number,
  ) {}

  get(key: string, nowMs: number): number | undefined {
    const e = this.map.get(key);
    if (!e) return undefined;
    if (e.expiresAt <= nowMs) {
      this.map.delete(key);
      return undefined;
    }
    return e.tokens;
  }

  set(key: string, tokens: number, nowMs: number) {
    this.map.delete(key); // 重新插入，保持「最近用过的在最后」
    if (this.map.size >= this.max) {
      const oldest = this.map.keys().next().value;
      if (oldest !== undefined) this.map.delete(oldest);
    }
    this.map.set(key, { tokens, expiresAt: nowMs + this.ttlMs });
  }

  sweep(nowMs: number) {
    for (const [k, e] of this.map) if (e.expiresAt <= nowMs) this.map.delete(k);
  }

  get size() {
    return this.map.size;
  }
}

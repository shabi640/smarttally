// 运维小工具（在容器里跑）：看设备、停用 / 恢复设备、看今天的花费。
// 日志里设备只以 hash 出现，所以这里也按 hash 指认设备。
//   docker compose exec relay node dist/admin.js devices
//   docker compose exec relay node dist/admin.js revoke <设备 hash>
//   docker compose exec relay node dist/admin.js unrevoke <设备 hash>
//   docker compose exec relay node dist/admin.js today
//   docker compose exec relay node dist/admin.js subscriptions   # 订阅（只显示 hash）：状态、票的代数、在用设备数、今天的用量、今天 / 这一期的估算花费

import { pathToFileURL } from 'node:url';
import { Store } from './store.js';
import { deviceHash, subscriptionHash } from './log.js';
import { utcDay } from './limits.js';

export function runAdmin(argv: string[], env: Record<string, string | undefined>, out: (s: string) => void): number {
  // 设备 hash 由 SESSION_SECRET 派生：必须与服务用的是同一个值（loadConfig 也会 trim）。
  const secret = (env.SESSION_SECRET ?? '').trim();
  if (!secret) {
    out('需要 SESSION_SECRET（与服务同一个值）才能算出日志里的设备 hash');
    return 2;
  }
  const store = new Store(env.DATABASE_PATH || '/data/relay.sqlite');
  try {
    const [cmd, arg] = argv;
    const day = utcDay(Date.now());
    const rows = store.db
      .prepare('SELECT key_id, environment, created_at, last_seen_at, revoked FROM devices ORDER BY created_at')
      .all() as Array<{ key_id: string; environment: string; created_at: number; last_seen_at: number; revoked: number }>;
    const withHash = rows.map((r) => ({ ...r, hash: deviceHash(secret, r.key_id) }));

    if (cmd === 'devices') {
      out('hash          env          created               last_session          revoked  today_req  today_tok');
      for (const r of withHash) {
        const u = store.getDeviceUsage(r.key_id, day);
        out(
          [
            r.hash,
            r.environment.padEnd(12),
            new Date(r.created_at).toISOString().slice(0, 19),
            new Date(r.last_seen_at).toISOString().slice(0, 19),
            (r.revoked ? 'yes' : 'no').padEnd(7),
            String(u.requests).padStart(9),
            String(u.tokens).padStart(10),
          ].join('  '),
        );
      }
      return 0;
    }
    if (cmd === 'revoke' || cmd === 'unrevoke') {
      const hit = withHash.filter((r) => r.hash === arg);
      if (hit.length !== 1) {
        out(`找不到 hash 为 ${arg ?? '(空)'} 的设备`);
        return 1;
      }
      store.setRevoked(hit[0]!.key_id, cmd === 'revoke');
      out(`${cmd === 'revoke' ? '已停用' : '已恢复'} ${arg}`);
      return 0;
    }
    if (cmd === 'today') {
      const g = store.db.prepare('SELECT requests, cost_microusd, input_tokens, output_tokens FROM global_usage WHERE day = ?').get(day) as
        | { requests: number; cost_microusd: number; input_tokens: number; output_tokens: number }
        | undefined;
      out(`${day}（UTC）请求 ${g?.requests ?? 0} 次，估算花费 $${((g?.cost_microusd ?? 0) / 1e6).toFixed(4)}，输入 ${g?.input_tokens ?? 0} token，输出 ${g?.output_tokens ?? 0} token`);
      return 0;
    }
    if (cmd === 'subscriptions') {
      const subs = store.db
        .prepare('SELECT otid, environment, status, session_gen, period_cost_microusd FROM subscriptions ORDER BY updated_at')
        .all() as Array<{
        otid: string;
        environment: string;
        status: string;
        session_gen: number;
        period_cost_microusd: number;
      }>;
      // today_usd / period_usd：这笔订阅今天（UTC）/ 眼下这一期的估算花费（美元，与 today 同一套单价；每天 / 每期两道限看的就是它们）。
      out('hash          env         status         gen  devices  today_req  today_tok  today_usd  period_usd');
      for (const r of subs) {
        const u = store.getSubscriptionUsage(r.otid, day);
        out(
          [
            subscriptionHash(secret, r.otid),
            r.environment.padEnd(10),
            r.status.padEnd(13),
            String(r.session_gen).padStart(4),
            String(store.activeDeviceCount(r.otid, Date.now())).padStart(7),
            String(u.requests).padStart(9),
            String(u.tokens).padStart(10),
            (u.costMicroUsd / 1e6).toFixed(4).padStart(9),
            (r.period_cost_microusd / 1e6).toFixed(4).padStart(10),
          ].join('  '),
        );
      }
      return 0;
    }
    out('用法：node dist/admin.js devices | revoke <hash> | unrevoke <hash> | today | subscriptions');
    return 2;
  } finally {
    store.close();
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = runAdmin(process.argv.slice(2), process.env, (s) => process.stdout.write(s + '\n'));
}

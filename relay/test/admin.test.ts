import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { runAdmin } from '../src/admin.js';
import { Store } from '../src/store.js';
import { deviceHash, subscriptionHash } from '../src/log.js';

describe('运维小工具', () => {
  it('按日志里的设备 hash 停用 / 恢复设备', () => {
    const dir = mkdtempSync(join(tmpdir(), 'relay-admin-'));
    const env = { DATABASE_PATH: join(dir, 'r.sqlite'), SESSION_SECRET: 'admin-test-secret-admin-test-secret-0000' };
    const keyId = 'Q'.repeat(43) + '=';
    const s = new Store(env.DATABASE_PATH);
    s.insertDevice(keyId, Buffer.from('k'), 'production', Date.now());
    s.close();
    const hash = deviceHash(env.SESSION_SECRET, keyId);
    const out: string[] = [];
    expect(runAdmin(['devices'], env, (l) => out.push(l))).toBe(0);
    expect(out.join('\n')).toContain(hash);
    expect(out.join('\n')).not.toContain(keyId);
    expect(runAdmin(['revoke', hash], env, (l) => out.push(l))).toBe(0);
    const s2 = new Store(env.DATABASE_PATH);
    expect(s2.getDevice(keyId)?.revoked).toBe(true);
    s2.close();
    expect(runAdmin(['unrevoke', hash], env, () => {})).toBe(0);
    expect(runAdmin(['revoke', 'nope'], env, () => {})).toBe(1);
    expect(runAdmin(['today'], env, (l) => out.push(l))).toBe(0);
  });

  it('subscriptions：只显示订阅的 hash（不显示原始交易号），带状态、票的代数、在用设备数、今天的用量、今天 / 这一期的估算花费', () => {
    const dir = mkdtempSync(join(tmpdir(), 'relay-admin-'));
    const env = { DATABASE_PATH: join(dir, 'r.sqlite'), SESSION_SECRET: 'admin-test-secret-admin-test-secret-0000' };
    const otid = '2000000000001001';
    const now = Date.now();
    const day = new Date(now).toISOString().slice(0, 10);
    const yesterday = new Date(now - 86_400_000).toISOString().slice(0, 10);
    const s = new Store(env.DATABASE_PATH);
    s.recordSubscriptionCheck(otid, 'Production', 'active', now + 86_400_000, true, now, { startMs: now - 86_400_000, endMs: now + 86_400_000 });
    s.claimDeviceSlot(otid, 'A'.repeat(43) + '=', now + 86_400_000, now, 3);
    s.addSubscriptionRequest(otid, day);
    // 昨天花了 $0.25、今天花了 $0.125：今天那一栏只算今天，这一期那一栏两天合计
    s.addSubscriptionSpend(otid, yesterday, 1000, 250_000);
    s.addSubscriptionSpend(otid, day, 500, 125_000);
    s.tightenSubscription('2000000000002002', 'Sandbox', 'revoked', now, 'REFUND');
    s.close();
    const out: string[] = [];
    expect(runAdmin(['subscriptions'], env, (l) => out.push(l))).toBe(0);
    const text = out.join('\n');
    expect(text).not.toContain(otid);
    expect(out[0]!.split(/\s+/).slice(-2)).toEqual(['today_usd', 'period_usd']);
    const line = out.find((l) => l.startsWith(subscriptionHash(env.SESSION_SECRET, otid)))!;
    expect(line.split(/\s+/)).toEqual([subscriptionHash(env.SESSION_SECRET, otid), 'Production', 'active', '0', '1', '1', '500', '0.1250', '0.3750']);
    const revoked = out.find((l) => l.startsWith(subscriptionHash(env.SESSION_SECRET, '2000000000002002')))!;
    expect(revoked.split(/\s+/).slice(1, 5)).toEqual(['Sandbox', 'revoked', '1', '0']);
    expect(revoked.split(/\s+/).slice(-2)).toEqual(['0.0000', '0.0000']);
  });
});

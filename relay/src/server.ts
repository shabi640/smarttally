// 入口：读配置 → 载入两张苹果根证书与 App Store Server API 的私钥 → 打开 SQLite → 起 HTTP 服务。
// 默认拒绝：生产配置下缺任何一样（根证书、指纹、API 凭据），服务不启动。

import { serve } from '@hono/node-server';
import { existsSync } from 'node:fs';
import { createApp } from './app.js';
import { ConfigError, loadConfig, startupProblems } from './config.js';
import { createLogger } from './log.js';
import { Store } from './store.js';
import { loadRootCa } from './attest/appAttest.js';
import { createAnthropicClient } from './keeper/upstream.js';
import { createQwenClient } from './keeper/upstream-qwen.js';
import { loadAppStoreRootCa } from './appstore/jws.js';
import { AppStoreServerApi, loadApiPrivateKey, type FetchLike } from './appstore/serverApi.js';
import { SubscriptionVerifier } from './appstore/subscription.js';

const logger = createLogger();

function main() {
  let cfg;
  try {
    cfg = loadConfig();
  } catch (e) {
    if (e instanceof ConfigError) {
      process.stderr.write(e.message + '\n');
      process.exit(2);
    }
    throw e;
  }

  const problems = startupProblems(cfg);
  if (problems.length) {
    process.stderr.write(new ConfigError(problems).message + '\n');
    process.exit(2);
  }

  // 走到这里的旁路只可能出现在非生产配置（生产配置下设了 DEV_BYPASS_TOKEN，上面的 startupProblems 已经让服务退出）。
  if (cfg.devBypassToken) {
    const banner = '!'.repeat(72);
    process.stderr.write(
      `${banner}\n!! 警告：DEV_BYPASS_TOKEN 已设置 —— 持有这串字符的人不用设备证明、不用订阅就能调用掌柜接口。\n` +
        `!! 只在开发配置（NODE_ENV 不是 production，且 APP_ATTEST_ENV 不含 production）下存在。\n${banner}\n`,
    );
    logger.warn({ event: 'dev_bypass_enabled', detail: 'DEV_BYPASS_TOKEN 已设置（开发配置）' });
  }
  if (cfg.appStoreAllowSandbox) {
    process.stderr.write('!! APPSTORE_ALLOW_SANDBOX=true：沙盒（TestFlight / 审核员 / 开发包）的订阅现在收。送审那几天才该开，过审后关掉。\n');
    logger.warn({ event: 'appstore_sandbox_allowed', detail: 'APPSTORE_ALLOW_SANDBOX=true，沙盒订阅现在收' });
  }

  let rootCa;
  if (existsSync(cfg.attestRootCaPath)) {
    try {
      rootCa = loadRootCa(cfg.attestRootCaPath, cfg.attestRootCaSha256);
    } catch (e) {
      process.stderr.write(`App Attest 根证书校验失败：${e instanceof Error ? e.message : String(e)}\n`);
      process.exit(2);
    }
    logger.info({ event: 'attest_root_loaded', detail: `${rootCa.subject.replaceAll('\n', ', ')} | sha256=${rootCa.fingerprint256}` });
  } else if (cfg.attestEnvs.includes('production')) {
    process.stderr.write(`找不到 App Attest 根证书 ${cfg.attestRootCaPath}；接受 production 设备时它是必需的，服务拒绝启动。\n`);
    process.exit(2);
  } else {
    logger.error({ event: 'attest_root_missing', detail: `找不到 ${cfg.attestRootCaPath}：设备登记会一律失败，只有开发旁路能用` });
  }

  // ---- 订阅：苹果根证书（Apple Root CA - G3）+ App Store Server API 的凭据 ----
  // 生产配置下任何一样缺了 / 读不出来 / 指纹不对，服务拒绝启动。非生产配置下缺了照样能起，但建会话一律 relay_misconfigured（只有旁路能用）。
  const fatalOrWarn = (message: string) => {
    if (cfg.production) {
      process.stderr.write(`${message}；生产配置下它是必需的，服务拒绝启动。\n`);
      process.exit(2);
    }
    logger.error({ event: 'subscription_verification_unavailable', detail: `${message}：建会话会一律失败，只有开发旁路能用` });
  };
  let appStoreRootCa;
  if (existsSync(cfg.appStoreRootCaPath)) {
    try {
      appStoreRootCa = loadAppStoreRootCa(cfg.appStoreRootCaPath, cfg.appStoreRootCaSha256);
    } catch (e) {
      process.stderr.write(`苹果根证书（Apple Root CA - G3）校验失败：${e instanceof Error ? e.message : String(e)}\n`);
      process.exit(2);
    }
    logger.info({ event: 'appstore_root_loaded', detail: `${appStoreRootCa.subject.replaceAll('\n', ', ')} | sha256=${appStoreRootCa.fingerprint256}` });
  } else {
    fatalOrWarn(`找不到苹果根证书 ${cfg.appStoreRootCaPath}`);
  }
  let subscriptions;
  if (appStoreRootCa) {
    if (cfg.appStoreIssuerId && cfg.appStoreKeyId && cfg.appStorePrivateKeyPath) {
      let privateKey;
      try {
        privateKey = loadApiPrivateKey(cfg.appStorePrivateKeyPath);
      } catch {
        // 不打印原始错误：它可能带着密钥文件的内容片段。
        process.stderr.write(`读不出 App Store Server API 的私钥 ${cfg.appStorePrivateKeyPath}（要 .p8 文件，P-256）。\n`);
        process.exit(2);
      }
      const api = new AppStoreServerApi(
        { issuerId: cfg.appStoreIssuerId, keyId: cfg.appStoreKeyId, privateKey, bundleId: cfg.bundleId },
        fetch as unknown as FetchLike,
        cfg.appStoreTimeoutMs,
        Date.now,
        { hostSet: cfg.appStoreApiLegacyHosts ? 'legacy' : 'current' }, // 只在写死的两对主机里二选一
      );
      subscriptions = new SubscriptionVerifier(
        { bundleId: cfg.bundleId, productId: cfg.appStoreProductId, allowSandbox: cfg.appStoreAllowSandbox },
        appStoreRootCa,
        api,
      );
    } else {
      fatalOrWarn('没有配齐 APPSTORE_ISSUER_ID / APPSTORE_KEY_ID / APPSTORE_PRIVATE_KEY_PATH');
    }
  }

  const store = new Store(cfg.databasePath);
  // 千问的客户端只在总开关开着时建（关着时千问的代码一行不进）。
  const qwen = cfg.qwen.enabled ? createQwenClient(cfg) : undefined;
  const { app, sweep } = createApp({ cfg, store, logger, anthropic: createAnthropicClient(cfg), qwen, rootCa, subscriptions, appStoreRootCa });
  const sweeper = setInterval(sweep, 60_000); // sweep 内部吞掉异常，不会打崩进程
  sweeper.unref();

  const server = serve({ fetch: app.fetch, hostname: cfg.host, port: cfg.port }, (info) => {
    logger.info({
      event: 'listening',
      detail: `model=${cfg.model} attest_env=${cfg.attestEnvs.join(',')} prompt_cache=${cfg.promptCache} production=${cfg.production} sandbox=${cfg.appStoreAllowSandbox} appstore_hosts=${cfg.appStoreApiLegacyHosts ? 'legacy' : 'current'} inference_geo=${cfg.inferenceGeo}`,
      n_port: info.port,
      n_max_prompt_tokens: cfg.maxPromptTokens,
      n_compact_trigger_tokens: cfg.compactTriggerTokens,
    });
  });

  const shutdown = () => {
    logger.info({ event: 'shutdown' });
    server.close(() => {
      store.close();
      process.exit(0);
    });
    setTimeout(() => process.exit(0), 10_000).unref();
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

main();

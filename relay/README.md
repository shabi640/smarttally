# Smart Tally — Keeper Relay Service

> [English](README.md) | [简体中文部署文档](README.zh-CN.md) | [Wire Protocol](PROTOCOL.md)

The TypeScript relay service connecting the Smart Tally iOS app to upstream LLM providers (Anthropic Claude, with optional regional routing). It keeps upstream API keys exclusively on the server, enforces **5-layer cryptographic & StoreKit 2 verification**, and operates with **zero visitor IP logging**.

---

## 5-Layer Defense-in-Depth

| Layer | Mechanism | Protection |
|---|---|---|
| **L1** | **Apple App Attest** | Hardware-backed Secure Enclave key registration + per-request cryptographic assertion signature; rejects tampered binaries and scripted abuse. |
| **L2** | **App Store Server API** | Verifies StoreKit 2 JWS chains against `Apple Root CA - G3` and independently queries Apple's servers for live subscription status. |
| **L3** | **Realtime Revocation Webhooks** | Processes App Store Server Notifications (refunds, revocations, expiries) to immediately invalidate active session tokens. |
| **L4** | **Device-Bound Short Tokens** | Issues `≤ 1h` signed session tokens pinned to the attested hardware key ID and subscription transaction ID (max 3 devices/day). |
| **L5** | **Cost, Rate & 95K Token Hard Gate** | Server-pins model & `max_tokens`, rejects oversized inputs (> 95,000 tokens), enforces per-subscription daily/cycle USD caps + global daily budget ceiling. |

---

## Quick Start (Docker + Cloudflare Tunnel)

Default deployment uses an outbound **Cloudflare Tunnel** (`cloudflared`) — no public IP, no open inbound ports, and no manual TLS certificates required.

```bash
cd relay
cp .env.example .env
chmod 600 .env
```

Fill in `.env` with your `TUNNEL_TOKEN`, `ANTHROPIC_API_KEY`, `SESSION_SECRET`, `APP_ATTEST_ROOT_CA_SHA256`, and App Store Server API credentials (`APPSTORE_ISSUER_ID`, `APPSTORE_KEY_ID`, `APPSTORE_PRIVATE_KEY_PATH`, `APPSTORE_ROOT_CA_SHA256`), then start:

```bash
docker compose up -d
```

### Local Development & Tests

```bash
cd relay
npm ci
npm test
```

For full production deployment instructions, certificate fingerprint verification, and operational runbooks, see [README.zh-CN.md](README.zh-CN.md) and [PROTOCOL.md](PROTOCOL.md).

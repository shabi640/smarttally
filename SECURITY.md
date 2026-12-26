# Security & Privacy Policy

Smart Tally is engineered around **local-first financial privacy** and **zero-trust cloud relay verification**.

## Privacy Guarantees

- **Local-First Ledger**: Your transactions, receipts, photos, IOUs, budgets, and backups live locally on your iPhone in SwiftData (`street.store`). There is no account creation, no cloud ledger sync, no advertising SDK, and no third-party analytics.
- **On-Device AI by Default**: Receipt parsing and natural-language logging run locally using Apple Intelligence (`FoundationModels`) with zero API keys bundled in the app.
- **Explicit Cloud Consent**: Optional **Keeper Online** features send only your current prompt and the specific ledger slices requested by its tool calls through our relay to the upstream AI provider — and only after you explicitly accept the in-app consent card. You can disable Keeper Online anytime in Settings.
- **Zero Visitor IP Logging**: The `relay/` server does not log client IP addresses and runs behind a Cloudflare Tunnel with zero open inbound ports.
- **Hardware-Backed Relay Security**: Every cloud request is signed by a Secure Enclave key via **Apple App Attest**, verified server-side against Apple's **App Store Server API** for active StoreKit 2 subscriptions, bound to short-lived (`≤ 1h`) device tokens, and protected by real-time refund/revocation webhooks and strict token/cost gates.
- **Zero Secrets in Source**: No Anthropic keys, App Store `.p8` private keys, or Cloudflare tunnel tokens are ever committed to this repository.

## Reporting a Vulnerability

If you discover a security issue in the iOS app or the `relay/` service, please do **not** open a public GitHub issue with exploit details.

Instead, report it privately via:
- **Email**: [limingzhou53@gmail.com](mailto:limingzhou53@gmail.com)
- **Website**: [https://smarttally.bid](https://smarttally.bid)

Please include steps to reproduce and affected component/file paths. We aim to acknowledge reports within 48 hours.

<div align="center">

<p>
  <strong>English</strong> &nbsp;·&nbsp;
  <a href="README.zh-CN.md">简体中文</a> &nbsp;·&nbsp;
  <a href="https://smarttally.bid">Website</a> &nbsp;·&nbsp;
  <a href="#launch-trailer">Watch 1080p Trailer</a> &nbsp;·&nbsp;
  <a href="docs/ARCHITECTURE.md">Architecture</a> &nbsp;·&nbsp;
  <a href="docs/DESIGN-SYSTEM.md">Design System</a> &nbsp;·&nbsp;
  <a href="SECURITY.md">Security</a> &nbsp;·&nbsp;
  <a href="LICENSE">License (MITNC-1.0)</a>
</p>

<a href="#launch-trailer">
  <img src="docs/media/hero-en.png" alt="Smart Tally — AI-driven minimalist expense tracking" width="100%" />
</a>

<br /><br />

<p>
  <img src="https://img.shields.io/badge/iOS-27.0%2B-0C0C0E?style=for-the-badge&logo=apple&logoColor=D8FF2A&labelColor=0C0C0E&color=D8FF2A" alt="iOS 27+" />
  <img src="https://img.shields.io/badge/SwiftUI_+_SwiftData-Native-0C0C0E?style=for-the-badge&logo=swift&logoColor=D8FF2A&labelColor=0C0C0E&color=1E1E22" alt="SwiftUI + SwiftData" />
  <img src="https://img.shields.io/badge/Hybrid_AI-Apple_Intelligence_+_Claude-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=D8FF2A" alt="Hybrid AI" />
  <img src="https://img.shields.io/badge/Keeper_Agent-40_Tools-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=1E1E22" alt="40 Tools" />
  <img src="https://img.shields.io/badge/Relay-App_Attest_+_StoreKit_2-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=D8FF2A" alt="App Attest Relay" />
  <img src="https://img.shields.io/badge/Tests-4,250%2B-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=1E1E22" alt="4250+ Tests" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT_%2B_NO_CLAUDE_(MITNC--1.0)-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=FF6B1A" alt="MIT + NO CLAUDE License (MITNC-1.0)" /></a>
</p>

<h3>AI-driven minimalist expense tracking.</h3>

<p>
  Say <code>"Coffee 3.50"</code>, drop a payment screenshot, or tap Apple Pay.<br />
  AI drafts the receipt in one beat — glance, tap <strong>Pay</strong>, and watch your spending street light up.
</p>

</div>

---

## Launch Trailer

https://github.com/user-attachments/assets/ee77e156-0fc8-4a0f-a2da-62b9191b8ccf

<div align="center">
  <p>
    <sub>
      <strong>Direct Web Stream (smarttally.bid):</strong>
      &nbsp;<a href="https://smarttally.bid/assets/promo-en.mp4">▶ English 1080p Trailer</a>
      &nbsp;|&nbsp;
      <a href="https://smarttally.bid/assets/promo-zh.mp4">▶ 中文 1080p 宣传片</a>
    </sub>
  </p>
  <img src="docs/media/demo-keeper-en.gif" alt="Smart Tally AI Keeper Live Demo" width="92%" />
</div>

---

## The Minimalist AI Flow

| | Step | How It Feels |
|---|---|---|
| **01** | **One-Beat Capture** | Type or dictate in the Keeper bar, trigger **Siri & Shortcuts** (including `"fronted 50 for Sam"` IOUs), auto-log **Apple Pay** via Wallet automation, or scan payment screenshots with Vision OCR. |
| **02** | **Hybrid Dual-Brain AI** | **Apple Intelligence (`FoundationModels`)** runs on-device for instant receipt drafting matched directly to your shops. Enable **Keeper Online** to unlock a **40-tool Claude agent** for ledger Q&A, splits, trends, and bulk edits. |
| **03** | **Draft, Glance, Confirm** | Every AI action renders as a crisp in-chat **Draft Card**. One tap commits it to SwiftData, and every change records a reversible history entry with instant **Undo**. |
| **04** | **Living Street & 22:00 Close** | Every category is a storefront that lights up as you log. At **22:00**, pull the shutter down to print a thermal **Daily Close** slip with your offline route map and collect daily stamps & seals. |
| **05** | **Hardware-Attested Relay** | Keeper Online runs through a self-hostable TypeScript relay (`relay/`) behind **Cloudflare Tunnel** with **Apple App Attest** per-request signing, live **App Store Server API** StoreKit 2 verification, and real-time webhook revocation. |
| **06** | **Local-First & Portable** | Your ledger lives natively in on-device SwiftData (`street.store`) with one-tap **CSV**, full **JSON backup & restore**, and **Tax Shoebox PDF** exports with attached receipt photos. |

---

## Paper Day ↔ 22:00 Night Street

Warm thermal receipt paper (`#EDEBE4`) and crisp `3pt` ink borders by day; midnight street (`#0C0C0E`) and acid lime (`#D8FF2A`) at **22:00** when it's time to print your Daily Close slip and seal the day.

<div align="center">
  <img src="docs/media/demo-day-night.gif" alt="Day Paper to 22:00 Night Street Closing Transition" width="92%" />
</div>

---

## Native iPhone Duo Dual-Pane

Crafted for **iPhone Duo**, standard iPhones, and 320pt Display Zoom (`develop` · v1.1). Folded, it flows smoothly one-handed. Unfolded, **The Keeper** sits live on the left while your **Street, Board, Ledger, and Daily Close** update side-by-side on the right.

<div align="center">
  <img src="docs/media/demo-duo.gif" alt="Smart Tally on iPhone Duo Dual-Pane" width="92%" />
</div>

---

## App Tour

### Core Loop — One Sentence to Closing Up

<div align="center">
  <img src="docs/media/gallery-core-en.png" alt="Smart Tally Core Experience Screens" width="100%" />
</div>

### Full Personal Finance Suite

- **Multi-Currency Streets**: Each currency gets its own dedicated street alongside a live `≈` reference total in your home currency.
- **The Bank**: Income, peer-to-peer **IOUs & AA splits** (whether you paid or someone else did), reimbursement claims, and **Vault** savings goals.
- **Tax Shoebox & Warranties**: Tag receipts with `TAX` or `WARRANTY` stickers, export tax-year PDFs with receipt photos, and get notified ahead of warranty expiry.
- **Home & Lock Screen Widgets**: Live street & monthly totals with Lock Screen privacy masking and an interactive **Close up** action.

<div align="center">
  <img src="docs/media/gallery-power-en.png" alt="Smart Tally Power Toolkit Screens" width="100%" />
</div>

---

## Inside the 40-Tool Keeper Agent

Keeper Online orchestrates **40 typed tools** (`finance/V7/Assistant/Resources/AssistantTools.json`) paired with native SwiftUI cards and interactive confirmation flows:

| Category | Count | Capabilities |
|---|---:|---|
| **Ledger Queries** | **16** | Overview, currency-scoped spending totals, day status, single receipt, filtered search, shops, monthly Power & shop limits, Bank/IOUs, fixed bills, tax box, warranties, stamps/rewards, cached FX rates, merchant rules, history, settings |
| **Interactive Proposals** | **14** | Draft receipts/splits/IOUs, edit or delete entries, bulk edit, close day, configure Power/shop limits, create/rename/merge/close shops, manage bills, settle IOUs, Vault goals, standalone warranties, merchant rules, toggles, **one-tap Undo**, structured quick choices |
| **Generative UI & Navigation** | **8** | Inline receipt row card, multi-receipt answer card, day summary card, monthly statement card, 12-period trend chart, deep links across **35 app destinations**, export sheet, in-app help |
| **Built-In Help RAG** | **2** | Offline bilingual section search (`help_search`) and chunk fetch (`help_get`) |

<details>
<summary><strong>View all 40 Keeper tool identifiers</strong></summary>

- **Read (16)**: `get_overview`, `get_spending`, `get_day`, `get_receipt`, `find_receipts`, `get_shops`, `get_budget`, `get_bank`, `get_bills`, `get_tax_box`, `get_warranties`, `get_rewards`, `get_exchange_rate`, `get_rules`, `get_history`, `get_settings`
- **Propose (14)**: `propose_receipt`, `propose_receipt_edit`, `propose_bulk_edit`, `propose_day_close`, `propose_budget`, `propose_shop`, `propose_bill`, `propose_iou`, `propose_vault`, `propose_warranty`, `propose_rule`, `propose_setting`, `propose_undo`, `ask_choice`
- **UI & Navigation (8)**: `show_receipt`, `show_receipts`, `show_day`, `show_statement`, `show_trend`, `show_page`, `show_export`, `show_help`
- **Help RAG (2)**: `help_search`, `help_get`

</details>

---

## Architecture & Relay

<div align="center">
  <img src="docs/media/architecture-en.png" alt="Smart Tally System Architecture" width="100%" />
</div>

Deep dives: **[System Architecture](docs/ARCHITECTURE.md)** · **[Neo-Brutalist `ST` Design System](docs/DESIGN-SYSTEM.md)** · **[Relay Deployment & Protocol](relay/README.md)**

---

## Codebase & Quality Gates

| Dimension | Specification |
|---|---|
| **iOS Codebase** | Pure Swift / SwiftUI / SwiftData — **590+ Swift files (~174K LOC)** on `main` (v1.0) and **655 Swift files (~203K LOC)** on `develop` (v1.1) |
| **Automated Tests** | **4,250+ unit tests** (Swift Testing + XCTest across iOS 26 & 27 runtimes) + **146+ UI & smoke tests** (including iPhone Duo & 320pt Display Zoom) |
| **Static Checks** | **17 automated verification scripts** (`scripts/check-*.py`) validating localization parity, WCAG contrast, App Intents metadata, SwiftUI type-depth, locale formatting, and widget privacy |
| **Relay Service (`relay/`)** | TypeScript + Vitest suite covering App Attest chains, StoreKit 2 JWS validation, webhook revocation, token binding, and spend/token budgets |

---

## Quick Start

### 1. Build the iOS App
- **Requirements**: macOS with **Xcode 27+**, **iOS 27.0 SDK**, Apple Silicon Mac (for Simulator Apple Intelligence / `FoundationModels`).
- Open `finance.xcodeproj` in Xcode, pick an iOS 27 iPhone simulator, and press **Run (`⌘R`)**, or build from CLI:

```bash
bash scripts/v7/build-check.sh
bash scripts/v7/build-check.sh widget
```

### 2. Deploy the Keeper Relay (Optional)

```bash
cd relay
cp .env.example .env && chmod 600 .env
# Add TUNNEL_TOKEN, ANTHROPIC_API_KEY, SESSION_SECRET, App Attest & App Store Server API settings
docker compose up -d
```

Run the relay tests locally:

```bash
cd relay && npm ci && npm test
```

---

## Repository Layout

```text
.
├── finance/                 # Main iOS 27 SwiftUI + SwiftData app
│   ├── App/                 # App entry point & lifecycle
│   ├── Services/            # On-device FoundationModels, Vision OCR & extraction
│   ├── Resources/Fonts/     # Bundled Anton, Space Mono & Noto Sans SC typography
│   └── V7/                  # v7 "Street · Closing Time" architecture
│       ├── Assistant/       # 40-tool Keeper agent, Cloud relay client & Draft cards
│       ├── Design/          # Neo-Brutalist ST design tokens, components & Duo/320pt tiers
│       ├── Domain/          # 13 SwiftData models & 20+ pure Swift domain engines
│       ├── Keeper/          # Deterministic on-device rules & notifications
│       ├── Screens/         # Street, Board, Ledger, Bank, Shoebox, Widgets & Duo views
│       └── Subscription/    # StoreKit 2 subscription state & paywall
├── PayLogWidget/            # Home Screen & Lock Screen WidgetKit extension
├── relay/                   # 5-layer App Attest + StoreKit 2 TypeScript relay
├── financeTests/            # 4,250+ unit tests & AI evaluation harnesses
├── financeUITests/          # End-to-end UI, AI smoke & iPhone Duo tests
├── scripts/                 # Build helpers, contrast checker & 17 static quality gates
└── docs/                    # Architecture, Design System & rendered showcase media
```

---

## Branches

- **`main`** — v1.0 release baseline.
- **`develop`** — v1.1 release candidate: **iPhone Duo dual-pane**, **320pt Display Zoom layout**, **receipt photos & Shoebox photo PDF export**, **cloud AI screenshot fallback**, **Siri fronted-money IOUs**, **long-press shop sign**, **22:00 Close-Up notification action**, and **in-app backup restore**.

---

## Links & License

- **Website**: [smarttally.bid](https://smarttally.bid) · **Privacy**: [smarttally.bid/privacy](https://smarttally.bid/privacy) · **Terms**: [smarttally.bid/terms](https://smarttally.bid/terms) · **Security**: [SECURITY.md](SECURITY.md)
- **License**: Licensed under the **[MIT + NO CLAUDE License (`MITNC-1.0`)](LICENSE)** (`SPDX-License-Identifier: LicenseRef-MITNC-1.0`). Copyright © 2026 **Mingzhou Li**.

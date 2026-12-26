# Smart Tally — System Architecture

Smart Tally is a local-first iOS 27 personal finance app paired with a zero-trust, zero-IP cloud relay for its optional online AI agent (**The Keeper**).

<p align="center">
  <img src="media/architecture-en.png" alt="Smart Tally System Architecture Blueprint" width="100%" />
</p>

---

## 1. High-Level Data Flow

```mermaid
flowchart LR
    subgraph Capture["01 · Capture Layer"]
        KB["Keeper Bar\n(Voice & Text)"]
        SI["Siri & Shortcuts\n(App Intents)"]
        WP["Apple Pay\nWallet Automation"]
        OCR["Screenshot OCR &\nReceipt Camera"]
        SHOP["Direct Shop Tap &\n22:00 Close Alert"]
    end

    subgraph Router["02 · Hybrid AI Router"]
        ON["On-Device Brain\nApple FoundationModels\n+ Deterministic Rules"]
        CL["Cloud Brain (Opt-In)\nClaude Agent\n40 Structured Tools"]
        GATE["Mandatory Human-in-the-Loop\nDraft & Confirm Card Gate"]
    end

    subgraph Core["03 · Local-First Core (SwiftData)"]
        TX["TransactionManager &\n20+ Pure Swift Engines"]
        DB[("street.store\n13 SwiftData Models")]
        HIST["ChangeRecord Log\n(One-Tap Undo)"]
        AG["App Group Snapshot\nHome & Lock Widgets"]
    end

    subgraph Relay["04 · 5-Layer Zero-IP Relay (TypeScript)"]
        L1["L1 · App Attest\nHardware Key Signing"]
        L2["L2 · App Store Server API\nLive StoreKit 2 Verify"]
        L3["L3 · Realtime Webhook\nRefund / Expiry Revoke"]
        L4["L4 · Device-Bound Token\n≤ 1h Short TTL"]
        L5["L5 · 95K Token Hard Gate\nSpend Caps · Zero IP"]
        LLM["Anthropic Claude API\n(Server-Side Key Only)"]
    end

    Capture --> Router
    ON --> GATE
    CL <--> L1
    L1 --> L2 --> L3 --> L4 --> L5 --> LLM
    CL --> GATE
    GATE -- "User taps Pay / Confirm" --> TX
    TX --> DB
    TX --> HIST
    DB --> AG
```

---

## 2. Hybrid Dual-Brain AI ("The Keeper")

Smart Tally strictly separates **inference** from **ledger mutation**:

### On-Device Brain (Free · Zero Key · Private)
- Built on Apple's `FoundationModels` framework (`finance/Services/` + `finance/V7/Keeper/`).
- Uses `DynamicGenerationSchema` (`anyOf:`) to constrain AI category extraction strictly to existing user shops (`TransactionCategory` rows in SwiftData), preventing hallucinated categories.
- Deterministic Swift rules (`RulesEngine`) answer balance, IOU, reimbursement, and Vault queries locally with zero latency and exact numeric precision.

### Cloud Agent Brain — Keeper Online (Opt-In · 40 Tools)
- Activated only after explicit user consent (`AssistantConsent.swift`) and verified subscription entitlement.
- Runs a bounded multi-step tool loop (`AssistantToolLoop.swift`) over **40 typed JSON tools** (`finance/V7/Assistant/Resources/AssistantTools.json`):

| Tool Group | Count | Representative Tools | Behavior |
|---|---:|---|---|
| **Read & Query** | 16 | `get_overview`, `get_spending`, `get_day`, `find_receipts`, `get_shops`, `get_budget`, `get_bank`, `get_bills`, `get_tax_box`, `get_warranties`, `get_exchange_rate`, `get_history` | Read-only ledger inspection with clean per-currency scoping. |
| **Write Proposals** | 14 | `propose_receipt`, `propose_receipt_edit`, `propose_bulk_edit`, `propose_day_close`, `propose_budget`, `propose_shop`, `propose_bill`, `propose_iou`, `propose_vault`, `propose_warranty`, `propose_rule`, `propose_setting`, `propose_undo`, `ask_choice` | Constructs a typed preview payload rendered as an interactive in-chat confirmation card. |
| **Generative UI & Nav** | 8 | `show_receipt`, `show_receipts`, `show_day`, `show_statement`, `show_trend`, `show_page` (35 routes), `show_export`, `show_help` | Renders native SwiftUI cards inline inside the conversation or navigates to exact app destinations. |
| **Built-In Help RAG** | 2 | `help_search`, `help_get` | Searches bundled bilingual help corpus so the Keeper accurately explains app mechanics. |

### Human-in-the-Loop Write Invariant
1. Every state-changing tool only constructs an `AssistantPreviewDraft`.
2. Nothing is persisted to `street.store` until the user explicitly taps **Pay / Confirm** on the rendered card.
3. Every committed write flows through `TransactionManager` / domain engines and emits a `ChangeRecord`, powering full **History + One-Tap Undo** (`HistoryEngine+Undo.swift`).

---

## 3. Local-First Data & Domain Layer

All financial data lives locally inside an App Group-shared SwiftData container (`group.personal.finance`, `street.store`) with zero cloud account requirement:

- **13 Domain Models** (`finance/V7/Domain/Models/`): `Transaction`, `TransactionCategory`, `DayClose`, `MonthStatement`, `PowerPlan`, `IncomeSource`, `VaultGoal`, `WarrantyItem`, `BulletinTask`, `Award`, `StreetItemState`, `ChangeRecord`, `RecurringTemplate`.
- **20+ Focused Domain Engines** (`finance/V7/Domain/Engines/`): `StreetEngine`, `DayCloseEngine`, `StatementEngine`, `PowerEngine`, `ShopsEngine`, `IOUEngine` (AA splits, lending/borrowing, reimbursements), `VaultEngine`, `BillsEngine`, `StampEngine`, `BulletinEngine`, `StickerEngine` (Tax Shoebox & Warranties), `ExportEngine` (CSV, JSON backup/restore, Tax PDF with receipt photos), `SearchEngine`, `HistoryEngine`, `RouteEngine` (offline spending route map), `PhotoStore`.
- **Financial Precision**:
  - Multi-currency totals stay cleanly scoped per currency — each currency runs its own street.
  - Converted reference estimates carry an explicit `≈` indicator and exchange-rate date.
  - All monetary formatting funnels through a single source of truth (`STMoney` / `MoneyFormatter`).
  - Widget monetary views apply `.privacySensitive()` by default.

---

## 4. Adaptive Multi-Form-Factor Shell

Smart Tally's UI layer (`finance/V7/Shell/` & `finance/V7/Design/`) adapts cleanly across three hardware classes:
- **Standard iPhone (375–440pt)**: Signature right-edge vertical channel spine (`Street | Board | Ledger | Keeper`) + bottom persistent Keeper input bar.
- **Compact / Display Zoom (320pt)**: Dedicated `STNarrow` / `STPhoneTier` responsive layout tier ensuring keyboards, action rows, and confirmation cards never clip or shift.
- **iPhone Duo (Foldable)**: Single-pane when folded; seamless **dual-pane** when unfolded — persistent **Keeper AI** on the left pane paired live with **Street, Board, or Ledger** on the right pane.

---

## 5. 5-Layer Zero-IP Relay (`relay/`)

Keeper Online routes through a self-hostable TypeScript relay deployed behind a **Cloudflare Tunnel**, keeping upstream API keys exclusively on the server:

1. **Layer 1 — Apple App Attest**: Every device registers a Secure Enclave hardware key; every subsequent HTTP request carries a per-request cryptographic assertion verified against Apple's App Attest Root CA.
2. **Layer 2 — Server-Side App Store Server API Verification**: Verifies StoreKit 2 JWS payloads against Apple Root CA - G3 and independently queries Apple's App Store Server API for live subscription status.
3. **Layer 3 — Real-Time Revocation Webhooks**: App Store Server Notifications (refunds, revocations, expirations) immediately invalidate all active session tokens for that subscription.
4. **Layer 4 — Device-Bound Short Session Tokens**: Issued only after Layers 1–3 pass; capped at `≤ 1 hour` TTL and bound to both hardware key ID and subscription original transaction ID (max 3 devices/day per subscription).
5. **Layer 5 — Cost, Rate & Hard Token Gates**: Model parameters (`max_tokens`, effort) are server-pinned; a **95,000-token hard input gate** prevents runaway context billing; per-subscription daily/billing-cycle spend caps and a global daily USD kill-switch protect infrastructure costs.

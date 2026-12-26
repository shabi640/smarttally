# Smart Tally — Neo-Brutalist "Street · Closing Time" Design System (`ST`)

Smart Tally's v7 interface (`finance/V7/Design/`) brings a tactile **Neo-Brutalist thermal-receipt aesthetic** to daily finance: sharp ink borders, crisp pop shadows, tabular numerals, and a living Day/Night street metaphor.

---

## 1. Visual Philosophy

| Principle | Implementation |
|---|---|
| **Your spending is a street** | Every category is a storefront (`78pt` wide, `9pt` gap) that physically lights up when you log a receipt today. |
| **Day = Paper, Night = Street** | Daytime uses warm thermal receipt paper (`#EDEBE4`) with black ink outlines; at `22:00` Closing Time, the palette flips to midnight street ink (`#0C0C0E`) lit by acid-lime (`#D8FF2A`). |
| **Stamps & Daily Streaks** | Every receipt earns a stamp and every evening close earns a seal — building a calm, effortless logging habit. |
| **Budgeting is strictly optional** | "Power" (monthly budget) and shop limits appear only if you choose to set them; otherwise the Street stays focused purely on today's activity. |
| **Spine Navigation + Keeper Bar** | Replaces the conventional bottom tab bar with a `46pt` vertical channel spine on the right edge (`Street · Board · Ledger · Keeper`) and a persistent bottom Keeper bar (`58pt`) as the primary action. |

---

## 2. Core Color Tokens (`ST.Color`)

| Token | Night Street (Dark) | Paper Day (Light) | Role |
|---|---|---|---|
| `ST.Color.page` | `#0C0C0E` | `#EDEBE4` | Canvas ground |
| `ST.Color.panel` | `#151518` | `#FFFFFF` | Primary cards & shopfronts |
| `ST.Color.panel2` | `#1E1E22` | `#F1EFE8` | Secondary inset blocks |
| `ST.Color.ink` | `#F4F3EE` | `#0C0C0E` | Primary typography & borders |
| `ST.Color.ink2` | `#A9A8A1` | `#4F4E4A` | Secondary metadata |
| `ST.Color.ink3` | `#6A6A70` | `#8B8A85` | Tertiary hints & timestamps |
| `ST.Color.lime` | `#D8FF2A` | `#D8FF2A` | Signature acid-lime highlight & tally slash |
| `ST.Color.limeText` | `#D8FF2A` | `#6F8A00` | High-contrast accessible lime text |
| `ST.Color.orange` | `#FF6B1A` | `#FF6B1A` | Large outliers & budget warnings |
| `ST.Color.green` | `#3E8A00` | `#3E8A00` | Refunds & positive inflows |
| `ST.Color.popShadow` | `#D8FF2A` | `#0C0C0E` | `6pt × 6pt` hard Neo-Brutalist offset shadow |

---

## 3. Typography & Geometry (`ST.M`)

- **Display Headlines**: `Anton` (English) / `Noto Sans SC` Heavy (Chinese) — ultra-bold condensed editorial impact.
- **Receipts, Badges & Tabular Numerals**: `Space Mono` (Regular & Bold) — crisp thermal-printer alignment for every amount column.
- **Structural Metrics**:
  - Primary ink border: `3pt` (`ST.M.border`) / Hairline divider: `2pt` (`ST.M.thinBorder`)
  - Hard pop shadow offset: `6pt` (`ST.M.shadow`)
  - Chamfered button notch: `12pt` (`ST.M.cut`)
  - Minimum interactive hit target: `44pt × 44pt` (`ST.M.touchMin`)
  - Right channel spine width: `46pt` (`ST.M.spineWidth`)

---

## 4. Accessibility & Responsive Discipline

- **WCAG Contrast Enforcement**: Automated contrast tooling (`scripts/contrast/`) validates foreground/background contrast ratios (4.5:1 body redline) across light, dark, and CVD (color vision deficiency) simulations.
- **Dynamic Type & 320pt Support**: Semantic fonts, `@ScaledMetric` spacing, and dedicated narrow-screen folding rules (`STFold.swift`, `STNarrow.swift`) reflow rows cleanly without dropping data.
- **Reduce Motion**: All motion primitives respect `UIAccessibility.isReduceMotionEnabled` and use `.contentTransition(.numericText)` for live totals.

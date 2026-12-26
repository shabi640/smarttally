<div align="center">

<p>
  <a href="README.md">English</a> &nbsp;·&nbsp;
  <strong>简体中文</strong> &nbsp;·&nbsp;
  <a href="https://smarttally.bid/zh/">官网</a> &nbsp;·&nbsp;
  <a href="#1080p-宣传片与实机演示">观看 1080p 宣传片</a> &nbsp;·&nbsp;
  <a href="docs/ARCHITECTURE.md">系统架构</a> &nbsp;·&nbsp;
  <a href="docs/DESIGN-SYSTEM.md">设计系统</a> &nbsp;·&nbsp;
  <a href="SECURITY.md">安全与隐私</a> &nbsp;·&nbsp;
  <a href="LICENSE">协议 (MITNC-1.0)</a>
</p>

<a href="#1080p-宣传片与实机演示">
  <img src="docs/media/hero-zh.png" alt="Smart Tally — AI 驱动的极简记账流" width="100%" />
</a>

<br /><br />

<p>
  <img src="https://img.shields.io/badge/iOS-27.0%2B-0C0C0E?style=for-the-badge&logo=apple&logoColor=D8FF2A&labelColor=0C0C0E&color=D8FF2A" alt="iOS 27+" />
  <img src="https://img.shields.io/badge/SwiftUI_+_SwiftData-纯原生-0C0C0E?style=for-the-badge&logo=swift&logoColor=D8FF2A&labelColor=0C0C0E&color=1E1E22" alt="SwiftUI + SwiftData" />
  <img src="https://img.shields.io/badge/端云双脑_AI-Apple_智能_+_Claude-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=D8FF2A" alt="端云双脑 AI" />
  <img src="https://img.shields.io/badge/掌柜_Agent-40_项工具-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=1E1E22" alt="40 项工具" />
  <img src="https://img.shields.io/badge/安全转发-App_Attest_+_StoreKit_2-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=D8FF2A" alt="App Attest 转发" />
  <img src="https://img.shields.io/badge/自动化测试-4,250%2B-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=1E1E22" alt="4250+ 测试" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT_%2B_NO_CLAUDE_(MITNC--1.0)-0C0C0E?style=for-the-badge&labelColor=0C0C0E&color=FF6B1A" alt="MIT + NO CLAUDE License (MITNC-1.0)" /></a>
</p>

<h3>AI 驱动的极简记账流。</h3>

<p>
  说一句 <code>「咖啡 3.5」</code>、丢一张付款截图，或刷一下 Apple Pay。<br />
  AI 一拍填好小票——瞄一眼、点<strong>付款</strong>，街上咖啡馆瞬间亮灯，每晚 <strong>22:00</strong> 利落收摊。
</p>

</div>

---

## 1080p 宣传片与实机演示

https://github.com/user-attachments/assets/00e956f2-bdfe-4fbd-9d97-11eb7ce512b4

<div align="center">
  <p>
    <sub>
      <strong>官网高清直链播放（smarttally.bid）：</strong>
      &nbsp;<a href="https://smarttally.bid/assets/promo-zh.mp4">▶ 中文 1080p 宣传片</a>
      &nbsp;|&nbsp;
      <a href="https://smarttally.bid/assets/promo-en.mp4">▶ English 1080p Trailer</a>
    </sub>
  </p>
  <img src="docs/media/demo-keeper-zh.gif" alt="Smart Tally 掌柜 AI 实时演示" width="92%" />
</div>

---

## 极简 AI 记账流

| | 环节 | 体验设计 |
|---|---|---|
| **01** | **一拍直达的多入口捕获** | 底部掌柜条随时说话或打字，接入 **Siri 与快捷指令**（直接听懂「替小王垫付了 120」记成欠条），配合 **Apple Pay 钱包自动化**刷卡自动入账，或将付款截图交给 Vision OCR 瞬时识别。 |
| **02** | **端云双脑 AI「掌柜」** | 端侧直接运行 **Apple Intelligence (`FoundationModels`)**，按你的真实店铺约束秒级填单；开启**掌柜联网**后接入 **40 项工具的 Claude Agent**，自然语言查账、算趋势、记 AA 与批量修改。 |
| **03** | **先出草稿，一眼确认** | 每笔 AI 动作先呈现为聊天内可交互的**草稿确认卡**，轻点即刻写入 SwiftData；全部历史变更自动留痕，支持随时一键**撤销**。 |
| **04** | **活着的街区 & 22:00 收摊** | 每个消费分类都是街上的一家店，消费即亮灯。每晚 **22:00** 拉闸收摊，打印带当日线下路线图的热敏**日结单**，记一笔盖一章、每日留一封；月度电力与分店额度按需开启。 |
| **05** | **硬件签名的 5 层转发服务** | 配套自托管 TypeScript 转发服务（`relay/`），经 **Cloudflare Tunnel** 出站连接，结合 **Apple App Attest** 逐请求硬件芯片签名、**App Store Server API** 实时验订阅与退款 Webhook 秒级吊销。 |
| **06** | **本地优先 · 完整数据掌控** | 整本账本以 SwiftData（`street.store`）原生驻留于你的 iPhone，随时一键导出 **CSV 表格**、完整 **JSON 备份与恢复**，以及附小票原图的**报税鞋盒 PDF**。 |

---

## 白天纸白 ↔ 每晚 22:00 亮灯收摊

白天是清爽的热敏小票纸白（`#EDEBE4`）与 `3pt` 粗黑墨线；到了 **22:00**，整条街切入夜街黑底（`#0C0C0E`）与荧光黄（`#D8FF2A`），当场打印带锯齿撕裂边与当日消费路径的**日结单**，盖下今日「封」章。

<div align="center">
  <img src="docs/media/demo-day-night.gif" alt="白天纸白到每晚 22:00 夜街收摊动效演示" width="92%" />
</div>

---

## 原生适配 iPhone Duo 折叠屏

为 **iPhone Duo**、常规 iPhone 及 320pt 放大显示量身定制（`develop` · v1.1）。合上单手流畅记账；展开即为原生**左右双栏**——左侧掌柜 AI 常驻对话，右侧街区、告示、账本与日结单实时联动。

<div align="center">
  <img src="docs/media/demo-duo.gif" alt="Smart Tally iPhone Duo 折叠屏双栏演示" width="92%" />
</div>

---

## 全功能实拍巡礼

### 核心闭环：从一句话到每晚收摊

<div align="center">
  <img src="docs/media/gallery-core-zh.png" alt="Smart Tally 核心体验 5 屏实拍" width="100%" />
</div>

### 完整个人财务工具箱

- **独立多币种街区**：每种币种各有一条专属街区独立记数，同时提供折算为主币种的实时 `≈` 参考合计。
- **街尾「钱庄」**：一站打理固定/临时进账、**AA 分账与借还欠条**（无论自己付还是别人垫付）、待报销垫款与存钱**金库**。
- **税 / 保贴纸与鞋盒**：小票贴「税」自动归入**报税鞋盒**，按税年一键导出带照片的 PDF；贴「保」进**保修柜**，到期前自动提醒。
- **主屏 & 锁屏小组件**：实时展示街区与本月支出，支持锁屏隐私遮罩，并内置一键「收摊」交互钮。

<div align="center">
  <img src="docs/media/gallery-power-zh.png" alt="Smart Tally 进阶财务工具 5 屏实拍" width="100%" />
</div>

---

## 40 项工具的「掌柜」Agent

掌柜联网编排 **40 个强类型工具**（`finance/V7/Assistant/Resources/AssistantTools.json`），直接输出原生 SwiftUI 答案卡与可确认提案卡：

| 工具分组 | 数量 | 核心能力 |
|---|---:|---|
| **账本查数工具** | **16** | 首页总览、分币种净支出、单日状态、单张小票详情、多维搜索、店铺与限额、月度电力、钱庄欠条/金库、固定账单、报税鞋盒、保修柜、章封进度、汇率表、归店规则、变更历史、当前设置 |
| **交互式写账提案** | **14** | 起草新账/退款/进账/AA/欠条、改删单笔小票、批量改账、每日收摊、设定电力与分店限额、开店/改名/合店/关店、固定账单、结清欠条与报销、金库存取、独立保修件、归店规则、改设置、**一键撤销**、多选澄清卡 |
| **生成式卡片与导航** | **8** | 聊天内嵌小票行卡、多笔筛选答案卡、单日汇总卡、月结单卡、12 期趋势柱状卡、直达 **35 个 App 页面**、导出/备份弹层、内置帮助页 |
| **内置双语帮助 RAG** | **2** | 本地检索 App 规则文档（`help_search`）与按节读取（`help_get`） |

<details>
<summary><strong>展开查看全部 40 个工具清单</strong></summary>

- **查账（16）**：`get_overview`、`get_spending`、`get_day`、`get_receipt`、`find_receipts`、`get_shops`、`get_budget`、`get_bank`、`get_bills`、`get_tax_box`、`get_warranties`、`get_rewards`、`get_exchange_rate`、`get_rules`、`get_history`、`get_settings`
- **提案（14）**：`propose_receipt`、`propose_receipt_edit`、`propose_bulk_edit`、`propose_day_close`、`propose_budget`、`propose_shop`、`propose_bill`、`propose_iou`、`propose_vault`、`propose_warranty`、`propose_rule`、`propose_setting`、`propose_undo`、`ask_choice`
- **卡片与导航（8）**：`show_receipt`、`show_receipts`、`show_day`、`show_statement`、`show_trend`、`show_page`、`show_export`、`show_help`
- **帮助检索（2）**：`help_search`、`help_get`

</details>

---

## 系统架构与安全转发

<div align="center">
  <img src="docs/media/architecture-zh.png" alt="Smart Tally 系统架构蓝图" width="100%" />
</div>

延伸阅读：**[系统架构详解](docs/ARCHITECTURE.md)** · **[新粗野主义 `ST` 设计系统](docs/DESIGN-SYSTEM.md)** · **[转发服务部署手册](relay/README.zh-CN.md)**

---

## 工程规模与质量门禁

| 维度 | 指标 |
|---|---|
| **iOS 客户端规模** | 纯 Swift / SwiftUI / SwiftData —— `main`（1.0）**590+ Swift 源文件（17.4 万行）**，`develop`（1.1）**655 个 Swift 源文件（20.3 万行）** |
| **自动化测试** | **4,250+ 条单元测试**（覆盖 iOS 26 & 27 双运行时）+ **146+ 条 UI 与端到端冒烟测试**（含 iPhone Duo 与 320pt 放大显示） |
| **静态质量门禁** | `scripts/check-*.py` 共 **17 道自动化机检脚本**，覆盖多语译文、WCAG 对比度、App Intents 元数据、SwiftUI 类型深度、金额本地化与小组件隐私 |
| **转发服务（`relay/`）** | TypeScript + Vitest 完整测试套件，覆盖 App Attest 证书链、StoreKit 2 JWS、退款 Webhook 吊销与花费/Token 预算控制 |

---

## 快速开始

### 1. 构建 iOS 客户端
- **环境要求**：装有 **Xcode 27+** 与 **iOS 27.0 SDK** 的 Apple Silicon Mac。
- 用 Xcode 打开 `finance.xcodeproj` 选择 iOS 27 模拟器运行（`⌘R`），或使用命令行构建：

```bash
bash scripts/v7/build-check.sh
bash scripts/v7/build-check.sh widget
```

### 2. 部署掌柜转发服务（可选）

```bash
cd relay
cp .env.example .env && chmod 600 .env
# 配置 TUNNEL_TOKEN、ANTHROPIC_API_KEY、SESSION_SECRET 以及 App Attest / App Store Server API 凭据
docker compose up -d
```

本地运行单元测试：

```bash
cd relay && npm ci && npm test
```

---

## 仓库目录结构

```text
.
├── finance/                 # iOS 27 SwiftUI + SwiftData 主工程源码
│   ├── App/                 # 应用入口与生命周期
│   ├── Services/            # 端侧 Apple FoundationModels、Vision 截图识别与提取
│   ├── Resources/Fonts/     # 内置 Anton、Space Mono 与 Noto Sans SC 字体
│   └── V7/                  # v7「街区 · 收摊」全新架构
│       ├── Assistant/       # 40 工具掌柜 Agent、云端转发客户端与草稿确认卡
│       ├── Design/          # 新粗野主义 ST 设计 Token、组件与 Duo/320pt 适配层
│       ├── Domain/          # 13 个 SwiftData 模型与 20+ 纯 Swift 领域引擎
│       ├── Keeper/          # 端侧规则速答引擎与 22:00 收摊通知
│       ├── Screens/         # 街区、告示、账本、钱庄、报税鞋盒、小组件与 Duo 页面
│       └── Subscription/    # StoreKit 2 订阅状态机与付费墙
├── PayLogWidget/            # 主屏与锁屏 WidgetKit 小组件扩展
├── relay/                   # 5 层 App Attest + StoreKit 2 TypeScript 转发服务
├── financeTests/            # 4,250+ 单元测试与端侧 AI 评测套件
├── financeUITests/          # UI 端到端测试、AI 冒烟与 iPhone Duo 测试
├── scripts/                 # 构建脚本、对比度校验与 17 道静态质量门禁
└── docs/                    # 系统架构、设计规范与高清展示素材
```

---

## 分支说明

- **`main`** — v1.0 正式基线。
- **`develop`** — v1.1 候选版本：新增 **iPhone Duo 折叠双栏**、**320pt 放大显示专属版式**、**小票实拍与鞋盒 PDF 附图导出**、**掌柜联网截图兜底识别**、**Siri 垫钱自动记欠条**、**长按店招直达店页**、**22:00 通知一键收摊**及**应用内备份恢复**。

---

## 相关链接与协议

- **官网**：[smarttally.bid/zh/](https://smarttally.bid/zh/) · **隐私政策**：[smarttally.bid/privacy](https://smarttally.bid/privacy) · **附加条款**：[smarttally.bid/terms](https://smarttally.bid/terms) · **安全说明**：[SECURITY.md](SECURITY.md)
- **开源协议**：采用 **[MIT + NO CLAUDE License (`MITNC-1.0`)](LICENSE)**（`SPDX-License-Identifier: LicenseRef-MITNC-1.0`）。Copyright © 2026 **Mingzhou Li**。

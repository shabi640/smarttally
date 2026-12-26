//
//  RecognitionHardeningTests.swift
//  financeTests
//
//  2026-08-09 评测实验（13 条语料的基线 → 假设 → 单变量对照）批准落地的六项识别修复，
//  每一项的正反面在这里钉死：
//    · ° 形态上标便士直还原（Vision 把 `£50⁰⁰` 读成 `€50°0`）；
//    · 域名后缀在符号冲突时消歧币种（£ 被误读成 € 后铁证失效，AI 的 EUR 曾直接放行）；
//    · Subtotal 的诱饵身份按页面上下文判定（Amazon 购物车页 Subtotal 就是要记的数）；
//    · 紧跟 % 的数字不是钱（电池 100% 曾被编造成 PLN 100.00）；
//    · 整页拒绝闸门（控制中心覆盖层截图不该产出草稿）；
//    · 促销/融资行整行降权（页尾 £40 礼品卡广告曾压过真实 Subtotal）。
//  以及 2026-08-09 晚间三次真实复现批准的补充修复：
//    · H4b：全页 £ 被**统一**误读成 €（无符号冲突，TLD 消歧无从介入）时，
//      判定值不动（铁证哲学），但亮「域名 vs 符号」疑点 + 域名币种一键候选。
//    · H4c（H4b 的对称分支，今晚探针定案）：£ 的误读逐帧不稳定，存在
//      「连 € 都不是」的帧（丢成字母 E 等，符号集为空）——兜底币种与页面域名
//      矛盾时同样亮疑点 + 域名币种一键候选，判定值同样不动。
//
//  和 DraftAuditTests 一样：fixture 全是真实 OCR 文本（逐字复制），纯 Foundation、可离线跑。
//

import Testing
import Foundation
@testable import finance

// MARK: - 真实样本

private enum LabFixtures {

    /// 真实 Amazon.co.uk 购物车截图在本机的 OCR 输出（2026-08-09，逐字复制）。
    /// 三个坑齐活：£ 被误读成 €（小字号下字形混淆）、上标便士被读成 `°0`、
    /// 页尾促销（£40 礼品卡 / E10）与 28.9% APR 噪音。真值 GBP 50.00。
    static let amazonBasket = """
    Search Amazon.co.
    01:16
    Delivering to Edinburgh EH14 - Update location v
    Messages about items in your basket
    Subtotal €50°0
    • Your order qualifies for FREE Delivery in the
    UK. Delivery Details
    Select this option at checkout.
    Proceed to checkout (2 items)
    Vero Moda Women's Vmtanya Mr
    Piping Vi349 Noos Skinny Jeans,...
    €25°0
    Eligible for FREE Shipping
    In stock
    Save 5% on any 4
    qualifying items
    ー\t2\t+\tDelete\tSave for later
    Returns are easy
    30-day returns on millions of items
    Get a £40 Amazon Gift Card if approved, plus an
    extra E10 Amazon Gift Card once you activate The
    Amazon Barclaycard.
    Representative 28.9% APR variable. Credit broker: Amazon EU
    S.A.R.L. Lender: Barclays. T&Cs apply. Offer ends 16 Jul.
    amazon.co.uk
    """

    /// 同一版式的 7 月真机 OCR（上标便士读成整数形态 `£4228`，£ 认对了）。真值 GBP 42.28。
    static let julyAmazon = """
    = • amazon.co.uk\tSign in ›
    Delivering to Edinburgh EH14 - Update location v
    Subtotal £4228
    Proceed to checkout (2 items)
    Vero Moda Women's Vmtanya Mr
    £2114
    In stock
    """

    /// 今晚的三次真实复现（2026-08-09 模拟器）：同一购物车版式，但 Vision 把页面上
    /// **所有** £ 统一误读成 €——连页尾广告行也是——于是没有符号冲突，
    /// 「唯一符号=铁证」锁死 EUR，H4 的 TLD 消歧（只在冲突时触发）没机会介入。
    /// 「amazon.co.uk」出现两处（Safari 地址栏 + 页尾 logo），域名证据与唯一符号自相矛盾。
    /// 真值 GBP 50.00。
    static let amazonBasketAllEuro = """
    amazon.co.uk
    Delivering to Edinburgh EH14 - Update location v
    Messages about items in your basket
    Subtotal €50°0
    Proceed to checkout (2 items)
    Vero Moda Women's Vmtanya Mr
    €25°0
    In stock
    Get a €40 Amazon Gift Card if approved, plus an
    Representative 28.9% APR variable. T&Cs apply.
    amazon.co.uk
    """

    /// 今晚探针的第三种形态（2026-08-09）：£ 的误读逐帧不稳定，这一帧**连 € 都不是**——
    /// 符号被丢成字母 E（与页尾广告行「£10 丢符号成 E10」同源），符号集为空。
    /// `decideCurrency` 只能走分支③（AI/本币兜底）返回 EUR，H4b 的「唯一符号」前提
    /// 不成立、疑点不亮——用户面对 EUR 50.00 没有一键改 GBP 的候选。
    /// 「amazon.co.uk」照旧印了两处（地址栏 + 页尾 logo），域名证据与兜底猜测矛盾。
    /// 真值 GBP 50.00。
    static let amazonBasketNoSymbol = """
    amazon.co.uk
    Delivering to Edinburgh EH14 - Update location v
    Messages about items in your basket
    Subtotal E50.00
    Proceed to checkout (2 items)
    Vero Moda Women's Vmtanya Mr
    E25.00
    In stock
    amazon.co.uk
    """

    /// 真实污染样本：控制中心/快捷指令覆盖层截图，OCR 只读到 4 行系统 UI（逐字复制）。
    /// 基线管线曾从这里编造出 PLN 100.00（100 = 电池百分比）。正确行为：整页拒绝。
    static let ccOverlay = """
    +\tU
    Network Provider 4G\t100%
    智能识别记\tSave to
    账（图片）\tPhotos
    """

    /// 香港酒家（DraftAuditTests 同源）：「合共」是服务费前小计，铁律要求永远被压制。
    static let hongKong = """
    明星海鮮酒家（北角）\tTel: 2570 1234
    清蒸魚\t168.00
    白灼蝦\t88.00
    合共\t647.0
    服務費\t64.5
    總計\t711.5
    """

    /// 支付宝付款页（DraftAuditTests 同源）：负号金额 + 无币种符号。
    static let alipay = """
    支付宝
    付款成功
    -15.00
    商家 星巴克
    2026-07-19 08:31
    """
}

// MARK: - ° 形态上标便士

struct DegreeSuperscriptTests {

    @Test("本机 Amazon 购物车：€50°0 / €25°0 必须还原成 €50.00 / €25.00")
    func restoresDegreeForm() {
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        #expect(changed)
        #expect(text.contains("€50.00"))
        #expect(text.contains("€25.00"))
        #expect(DraftAudit.moneyMentions(in: text).contains { $0.value == 50.00 })
    }

    @Test("° 后两位是完整便士：€50°49 → €50.49")
    func degreeWithTwoPenceDigits() {
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices("price €50°49")
        #expect(changed)
        #expect(text.contains("€50.49"))
    }

    @Test("价格之外的 ° 一概不碰：温度、坐标、° 后三位")
    func degreeBoundariesAreLeftAlone() {
        // 220°C：° 前没有货币符号，不进匹配。
        let oven = DraftAudit.normalizeSuperscriptPrices("Oven at 220°C for 30 min")
        #expect(!oven.changed)
        #expect(oven.text.contains("220°C"))
        // €1°：° 后没有数字，无便士可分。
        let coord = DraftAudit.normalizeSuperscriptPrices("coord €1°")
        #expect(!coord.changed)
        // €50°000：° 后三位不是便士形态，不动。
        let three = DraftAudit.normalizeSuperscriptPrices("price €50°000")
        #expect(!three.changed)
        #expect(three.text.contains("€50°000"))
    }

    @Test("° 还原不受页面级信号约束，但也不能反过来解锁整数位还原")
    func degreeIgnoresPageSignalWithoutUnlockingIntegerRestore() {
        // ° 夹在符号和数字中间本身就是上标铁证，显式小数页上照样还原；
        // 但整数位还原仍被 £3.99 关着 —— £150 绝不能变成 £1.50。
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices(
            "Delivery £3.99\nSubtotal €50°0\nTOTAL £150")
        #expect(changed)
        #expect(text.contains("€50.00"))
        #expect(text.contains("£3.99"))
        #expect(text.contains("£150"))
        #expect(!text.contains("£1.50"))
    }
}

// MARK: - 域名后缀消歧币种

struct RegionTLDCurrencyTests {

    @Test("符号冲突时页面域名说了算：basket 的 € 误读 + amazon.co.uk → GBP")
    func tldResolvesSymbolConflict() {
        // £ 被误读成 € 后 currencyFromSymbols = [GBP, EUR]，铁证失效，
        // 原顺序会放行 AI 的 EUR（真机翻车）。页面自己印着 amazon.co.uk。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR", homeCurrency: "EUR")
        #expect(decided.code == "GBP")
        #expect(!decided.certain)   // 消歧不是铁证，仍要让用户看得见

        // 方向性对照：.de 页面上的 £/€ 冲突要修成 EUR，哪怕 AI 说 GBP。
        let de = DraftAudit.decideCurrency(ocrText: "shop.de\nTOTAL £40\nfee €10",
                                           aiCurrency: "GBP", homeCurrency: "EUR")
        #expect(de.code == "EUR")
    }

    @Test("没有冲突就不介入：分支①铁证和分支③兜底一个字不变")
    func tldDoesNotActWithoutAConflict() {
        // 分支①：唯一符号仍是铁证，TLD 不掺和。
        let single = DraftAudit.decideCurrency(ocrText: "Subtotal £42.28\n£21.14",
                                               aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(single.code == "GBP" && single.certain)
        // 分支②无域名证据：行为与从前一致（AI 的答案在线索里就用它）。
        let noTLD = DraftAudit.decideCurrency(ocrText: "TOTAL £40\nfee €10",
                                              aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(noTLD.code == "EUR")
        // ⚠️ 分支③（无符号线索）：域名**不许**升级成独立币种来源 ——
        // 域名说明网站的地区，不说明这一笔的币种，AI 的有效答案照旧放行。
        let bare = DraftAudit.decideCurrency(ocrText: "amazon.co.uk\nOrder total 12.99",
                                             aiCurrency: "USD", homeCurrency: "EUR")
        #expect(bare.code == "USD")
    }

    @Test("多个矛盾域名 = 证据自我抵消，回落到原有顺序")
    func contradictoryTLDsFallBack() {
        #expect(DraftAudit.regionalCurrencyHint(in: "amazon.co.uk\nshop.de") == nil)
        let decided = DraftAudit.decideCurrency(ocrText: "amazon.co.uk\nshop.de\n£40 €10",
                                                aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(decided.code == "EUR")   // 回落后 AI 在线索里 → 用 AI，与基线一致
        // 句号粘连的句首是大写，不会被当成域名（表刻意只匹配小写）。
        #expect(DraftAudit.regionalCurrencyHint(in: "many items.It looks") == nil)
    }
}

// MARK: - H4b/H4c：唯一符号或零符号 vs 页面域名矛盾

struct SoleSymbolTLDContradictionTests {

    /// 统一入口：真实调用姿势是「先 normalize、再 audit」，这里假定文本已 normalize。
    private func audited(_ ocrText: String,
                         currency: String = "EUR",
                         amount: Double = 50.00) -> DraftAudit {
        DraftAudit.audit(
            draft: TransactionDraft(amount: amount, currency: currency,
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: ocrText)
    }

    @Test("今晚复现：全页 £ 误读成 € — 判定仍 EUR（铁证不动），但疑点 + GBP 候选必须亮出来")
    func soleMisreadSymbolGetsFlaggedNotRewritten() {
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasketAllEuro)
        #expect(changed)
        #expect(DraftAudit.currencyFromSymbols(in: text) == ["EUR"])   // 前提：符号线索唯一

        // 判定值不变：唯一符号仍是铁证，H4b **不许**悄悄改写。
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(decided.code == "EUR")
        #expect(decided.certain)

        // 疑点：0.7、亮橙点，双语文案点名域名后缀和符号。
        let audit = audited(text)
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.7)
        #expect(audit.isFlagged(.currency))
        #expect(sus?.reasonZH.contains(".co.uk") == true)
        #expect(sus?.reasonZH.contains("€") == true)
        #expect(sus?.reasonEN.contains(".co.uk") == true)

        // 候选：GBP 紧随当前值（EUR）之后的第一候选位，证据「页面域名」。
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "EUR")
        #expect(cands.count >= 2)
        #expect(cands[1].value == "GBP")
        #expect(cands[1].evidenceZH == "页面域名")
        #expect(cands[1].evidenceEN == "site domain")
    }

    @Test("接通验证：`.list` 的出题逻辑真的会摆出「币种改为 GBP（页面域名）」")
    @MainActor
    func listFlowOffersTheDomainCurrency() {
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasketAllEuro)
        let draft = TransactionDraft(amount: 50.00, currency: "EUR",
                                     merchant: "Amazon", categoryName: "购物")
        let audit = DraftAudit.audit(draft: draft, ocrText: text)
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }
        let session = DraftEditStore.shared.session(token)!

        // fieldToOffer 三个门：isFlagged ✓、未 touched ✓、候选非空 ✓ → 这一轮就问币种。
        #expect(SmartLedgerImageIntent.fieldToOffer(session) == .currency)
        // 第一个非当前候选 = GBP（页面域名）→ 选项文案「币种改为 GBP（页面域名）」。
        let firstFix = audit.candidates(.currency).first { $0.value != draft.currency }
        #expect(firstFix?.value == "GBP")
        #expect(firstFix?.evidenceZH == "页面域名")
    }

    @Test("边界一：符号冲突场景（H4 已用 TLD 修正值）不追加疑点 —— 值已对，别烦用户")
    func h4ConflictPathStaysQuiet() {
        // amazonBasket：£/€ 并存（促销行 £40 读对了）→ H4 消歧已把值修成 GBP。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        #expect(DraftAudit.currencyFromSymbols(in: text).count > 1)   // 前提：真的是冲突路径
        let audit = audited(text, currency: "GBP")
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.evidenceZH == "页面域名" })
    }

    @Test("边界二：无 TLD → 不触发")
    func noTLDNoSuspicion() {
        let audit = audited("Subtotal €50.00\n€25.00")
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.evidenceZH == "页面域名" })
    }

    @Test("边界三：hint == 符号币种（.de 页 € 唯一）→ 不触发")
    func agreeingTLDNoSuspicion() {
        let audit = audited("shop.de\nTOTAL €9.99", amount: 9.99)
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.evidenceZH == "页面域名" })
    }

    @Test("边界四改判（H4c）：无符号 + 兜底与域名矛盾 → 值仍不改写，但疑点要亮")
    func noSymbolNowFlagsWithoutRewriting() {
        // H4c 落地前这里断言「不触发」——那正是今晚复现的空档：疑点不亮，
        // 用户面对兜底猜出来的币种没有一键改对的候选。改判后：
        // 值的纪律不变（域名仍不许升级成独立币种来源，AI 的有效答案照旧放行），
        // 但矛盾必须亮出来。
        let decided = DraftAudit.decideCurrency(ocrText: "amazon.co.uk\nOrder total 12.99",
                                                aiCurrency: "USD", homeCurrency: "EUR")
        #expect(decided.code == "USD")
        #expect(!decided.certain)

        let audit = audited("amazon.co.uk\nOrder total 12.99", currency: "USD", amount: 12.99)
        #expect(audit.suspicion(.currency)?.score == 0.7)
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "USD")
        #expect(cands.count >= 2 && cands[1].value == "GBP" && cands[1].evidenceZH == "页面域名")
    }

    // ── H4c：今晚探针定案的第三种形态（符号集为空）─────────────────────────

    @Test("H4c 正面：零符号 + amazon.co.uk 两处 + 兜底 EUR — 疑点 0.7 + GBP 一键候选")
    func bareFallbackContradictionGetsFlagged() {
        let text = LabFixtures.amazonBasketNoSymbol
        #expect(DraftAudit.currencyFromSymbols(in: text).isEmpty)   // 前提：符号集为空

        // 判定走分支③兜底：EUR 放行、非铁证。H4c **不许**悄悄改写这个值。
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR", homeCurrency: "EUR")
        #expect(decided.code == "EUR")
        #expect(!decided.certain)

        // 疑点：0.7、亮橙点，双语文案点名域名后缀和「符号没认出、币种是猜的」。
        let audit = audited(text)
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.7)
        #expect(audit.isFlagged(.currency))
        #expect(sus?.reasonZH.contains(".co.uk") == true)
        #expect(sus?.reasonZH.contains("GBP") == true)
        #expect(sus?.reasonEN.contains(".co.uk") == true)
        #expect(sus?.reasonEN.contains("GBP") == true)

        // 候选：GBP 紧随当前值（EUR）之后的第一候选位，证据「页面域名」——
        // `.list` 档剔掉当前值后它就是头号一键选项。
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "EUR")
        #expect(cands.count >= 2)
        #expect(cands[1].value == "GBP")
        #expect(cands[1].evidenceZH == "页面域名")
        #expect(cands[1].evidenceEN == "site domain")
    }

    @Test("H4c 负面一：hint == 兜底结果（英国用户 GBP 本币 + 无符号 UK 页）→ 绝不触发")
    func bareFallbackAgreeingHintStaysQuiet() {
        // 零噪音红线：域名和兜底说的是同一种币，没有矛盾可亮。
        let audit = audited(LabFixtures.amazonBasketNoSymbol, currency: "GBP")
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.evidenceZH == "页面域名" })
    }

    @Test("H4c 负面二：有唯一符号时走 H4b 分支 —— 不重复标，候选里 GBP 只出现一次")
    func soleSymbolStaysOnH4bBranch() {
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasketAllEuro)
        #expect(DraftAudit.currencyFromSymbols(in: text) == ["EUR"])   // 前提：H4b 的场景

        let audit = audited(text)
        // 恰好一条币种疑点，且是 H4b 的措辞（点名印着的符号），不是 H4c 的「没认出」。
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        #expect(currencySuspicions.first?.reasonZH.contains("印着的符号") == true)
        #expect(currencySuspicions.first?.reasonZH.contains("没认出") == false)
        // 候选不重复：GBP（页面域名）只有一条。
        let gbp = audit.candidates(.currency).filter { $0.value == "GBP" }
        #expect(gbp.count == 1)
        #expect(gbp.first?.evidenceZH == "页面域名")
    }

    @Test("边界五：多后缀矛盾（.co.uk + .de）→ 证据自我抵消，不触发")
    func contradictoryTLDsNoSuspicion() {
        let audit = audited("amazon.co.uk\nshop.de\nSubtotal €50.00")
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.evidenceZH == "页面域名" })
    }
}

// MARK: - Subtotal 的上下文身份

struct SubtotalContextTests {

    @Test("Amazon 版式（页面只有 Subtotal）：金额必须变对")
    func subtotalOnlyPageUpgrades() {
        // 7 月真机形态：上标还原后 Subtotal £42.28 是全页唯一的总额级标签。
        // 基线的 +3−3 抵消让它输给单件价的行位加分（heuristic 曾取 21.14）。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.julyAmazon)
        let subtotal = DraftAudit.moneyMentions(in: text).first { $0.value == 42.28 }
        #expect(subtotal?.isTotalish == true)
        #expect(subtotal?.isDecoy == false)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 42.28)

        // 本机 ° 形态 + 促销噪音的整合面：°还原 + Subtotal 升级 + 促销降权 + APR 拒绝
        // 四件事协作之后，启发式在这个版式上第一次拿到正确答案 50.00。
        let (basket, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        #expect(DraftAudit.heuristicDraft(ocrText: basket, fallbackCurrency: "EUR").amount == 50.00)
    }

    @Test("页面上有真正的 TOTAL 时，Subtotal 仍是诱饵")
    func subtotalStaysSuppressedNextToATotal() {
        let receipt = """
        COFFEE HOUSE
        Latte\t4.50
        Muffin\t3.00
        Subtotal\t7.50
        VAT\t1.50
        TOTAL\t9.00
        """
        let mentions = DraftAudit.moneyMentions(in: receipt)
        #expect(mentions.first { $0.value == 7.50 }?.isDecoy == true)
        #expect(DraftAudit.heuristicDraft(ocrText: receipt).amount == 9.00)
    }

    @Test("铁律：中文「合共」永远不升级 —— 它是香港翻车样本的解药")
    func hegongNeverUpgrades() {
        // 「合共」在香港单据上是服务费前小计（OPTIMIZATION.md §0.1）。
        // 即使整页没有别的总额标签，也绝不能把它升级成总额级。
        let hegongOnly = "茶餐廳\n奶茶\t20.0\n合共\t647.0\n服務費\t64.5"
        #expect(DraftAudit.moneyMentions(in: hegongOnly).first { $0.value == 647.0 }?.isDecoy == true)
        // 完整香港样本回归：總計 711.5 照旧胜出。
        #expect(DraftAudit.heuristicDraft(ocrText: LabFixtures.hongKong).amount == 711.5)
    }

    @Test("保守面：NET TOTAL 不在升级家族里")
    func netTotalIsNotUpgraded() {
        let mentions = DraftAudit.moneyMentions(in: "Net total\t50.00\nItem\t25.00")
        #expect(mentions.first { $0.value == 50.00 }?.isDecoy == true)
    }
}

// MARK: - 百分比拒绝

struct PercentRejectionTests {

    @Test("紧跟 % 的数字是比例不是钱：APR、电池、促销折扣")
    func percentagesAreNotMoney() {
        #expect(DraftAudit.moneyMentions(in: "Representative 28.9% APR variable.").isEmpty)
        #expect(DraftAudit.moneyMentions(in: "Network Provider 4G\t100%")
                    .filter { $0.value == 100 }.isEmpty)
        #expect(DraftAudit.moneyMentions(in: "Save 5% on any 4").isEmpty)
        // 全角百分号（中文系统状态栏）同样要挡。
        #expect(DraftAudit.moneyMentions(in: "電量 100％").isEmpty)
    }

    @Test("不带 % 的正常金额一根汗毛都不能少")
    func plainAmountsAreUntouched() {
        #expect(DraftAudit.moneyMentions(in: "TOTAL\t42.28").map(\.value) == [42.28])
    }
}

// MARK: - 整页拒绝闸门

struct NonPaymentGateTests {

    @Test("控制中心覆盖层截图必须被拒 —— 不再编造 PLN 100.00")
    func ccOverlayIsRejected() {
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: LabFixtures.ccOverlay) != nil)
        // 不依赖 "NETWORK PROVIDER" 字样：真实运营商名 + 蜂窝制式 + 电池百分比同样拒。
        #expect(DraftAudit.nonPaymentCaptureReason(
                    ocrText: "Vodafone 4G\t100%\nSave to Photos") != nil)
    }

    @Test("带状态栏的真付款页一张都不许误拒")
    func realPaymentPagesPassTheGate() {
        // 微信付款页：有 ¥ 符号和小数金额。
        #expect(DraftAudit.nonPaymentCaptureReason(
                    ocrText: "中国移动 5G\t87%\n微信支付\n¥38.00\n星巴克") == nil)
        // 无符号中文小票：有带小数的金额。
        #expect(DraftAudit.nonPaymentCaptureReason(
                    ocrText: "中国移动 5G\t87%\n明星海鮮酒家\n清蒸魚\t168.00\n總計\t711.5") == nil)
        // 保守面：整数 totalish（無小数）也放行 —— 宁可漏拒不可误拒。
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: "中国移动 5G\t87%\n總計\t711") == nil)
    }

    @Test("店名里的 4G 子串不触发状态栏判定（词边界）")
    func merchantNamesWith4GDoNotTrigger() {
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: "4Gadgets Store\nTOTAL\t99") == nil)
    }

    @Test("全部真实语料 fixture 都不受闸门影响")
    func allRealFixturesPass() {
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: LabFixtures.hongKong) == nil)
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: LabFixtures.alipay) == nil)
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: LabFixtures.amazonBasket) == nil)
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: LabFixtures.julyAmazon) == nil)
    }
}

// MARK: - 促销行降权

struct PromoLineTests {

    @Test("礼品卡广告行的 £40 按诱饵降权，且不进用户候选")
    func giftCardLineIsDemoted() {
        let promo = DraftAudit.moneyMentions(in: "Get a £40 Amazon Gift Card if approved, plus an")
        #expect(promo.first { $0.value == 40 }?.isDecoy == true)

        // 整页视角：40.00 不许出现在给用户的金额胶囊里。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        let mentions = DraftAudit.moneyMentions(in: text)
        let candidates = DraftAudit.amountCandidates(mentions: mentions, current: 50.00)
        #expect(!candidates.contains { $0.value == "40.00" })
    }

    @Test("误伤面一：APRIL 不能被 APR 三字母子串误中（词边界）")
    func aprilIsNotAPR() {
        let mentions = DraftAudit.moneyMentions(in: "Paid 16 April\t£3.99")
        #expect(mentions.first { $0.value == 3.99 }?.isDecoy == false)
    }

    @Test("误伤面二：Save for later 不是促销词（SAVE 刻意不进表）")
    func saveForLaterIsNotPromo() {
        let mentions = DraftAudit.moneyMentions(in: "Delete\tSave for later\t£9.99")
        #expect(mentions.first { $0.value == 9.99 }?.isDecoy == false)
    }

    @Test("误伤面三：促销标志不参与噪音闸门放行 —— E10 的裸 10 照旧被丢弃")
    func promoDoesNotOpenTheNoiseGate() {
        // 「£10 丢符号成 E10」的行：促销词命中整行，但降权≠放行 ——
        // 否则 labelDecoy 放行裸数字（cc-overlay 翻车的帮凶）会再添一个同伙。
        #expect(DraftAudit.moneyMentions(
                    in: "extra E10 Amazon Gift Card once you activate The").isEmpty)
    }

    @Test("喂给 AI 的 anyOf 约束集不受降权影响 —— 诱饵刻意留在集合里")
    func anyOfChoicesKeepDecoys() {
        // amountChoices 的约定：约束集镜像原文、诱饵不剔除（模型需要看到全部真实出现过的数）。
        // 促销降权只作用于启发式排序和用户候选，绝不能顺手改了这份集合。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasket)
        let choices = TransactionAIAnalyzer.amountChoices(in: text)
        #expect(choices == ["50.00", "25.00", "40.00"])
    }
}

// MARK: - §0.10 一期：DataDetector 第二证据通道
//
// Apple 票（`DataDetector.moneyAmount` 的币种集合）在 intent/PhotoBackfill 的 async
// 上下文里采集、以参数注入 —— 这里注入的票全部来自 2026-08-09 的 Mac 探针实测
// （scratchpad ddtest：假名 ¥→JPY、中文 ¥→CNY、HK$→HKD 单票、NT$/A$/Kč 零匹配、
// 真·无符号小票零匹配、"Subtotal E50.00" 零匹配）。

struct AppleCurrencyVoteTests {

    /// 真实形态的日文账单行（Mac 实测这段文本 Apple 票 = [JPY]）。
    private static let kanaReceipt = "コーヒー\t¥500\nお会計"

    @Test("¥ 假名态：Apple 票明确 JPY → 默认翻成日元，certain=false + 疑点 + CNY 一键候选")
    func yenKanaContextAdjudicatesToJPY() {
        // 类内裁决：¥ 唯一 + Apple 只说 JPY → 用页面语言当默认，但不是铁证。
        let decided = DraftAudit.decideCurrency(ocrText: Self.kanaReceipt,
                                                aiCurrency: "CNY", homeCurrency: "GBP",
                                                appleVotes: ["JPY"])
        #expect(decided.code == "JPY")
        #expect(!decided.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 500, currency: "JPY",
                                    merchant: "コーヒー", categoryName: "餐饮"),
            ocrText: Self.kanaReceipt,
            appleCurrencyVotes: ["JPY"])
        // 疑点 0.6（与上标还原同级：是推断、请扫一眼），不是「原文里印的是 CNY」那条 1.0 误鸣。
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.6)
        #expect(audit.isFlagged(.currency))
        #expect(sus?.reasonZH.contains("日元") == true)
        #expect(sus?.reasonZH.contains("原文里印的是") == false)
        // 候选：当前值 JPY（按页面语言）第一，CNY（原文符号）紧随其后做一键回改。
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "JPY")
        #expect(cands.first?.evidenceZH == "按页面语言")
        #expect(cands.count >= 2 && cands[1].value == "CNY" && cands[1].evidenceZH == "原文符号")
    }

    @Test("¥ 中文态：Apple 票 CNY 与手工默认一致 → 铁证照旧、零疑点零多余候选")
    func yenChineseContextStaysIronAndQuiet() {
        let wechat = "微信支付\n¥38.00\n星巴克"
        let decided = DraftAudit.decideCurrency(ocrText: wechat,
                                                aiCurrency: "CNY", homeCurrency: "GBP",
                                                appleVotes: ["CNY"])
        #expect(decided.code == "CNY")
        #expect(decided.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 38.00, currency: "CNY",
                                    merchant: "星巴克", categoryName: "餐饮"),
            ocrText: wechat,
            appleCurrencyVotes: ["CNY"])
        #expect(audit.suspicion(.currency) == nil)
        // 语言已把歧义定死，JPY 不再出场 —— 每天的微信支付页不许多一粒噪音。
        #expect(!audit.candidates(.currency).contains { $0.value == "JPY" })
    }

    @Test("¥ 裸态：无 Apple 票维持现状 —— CNY 铁证默认、Tier 0，但 JPY 常备一键候选")
    func yenBareKeepsStatusQuoWithSiblingCandidate() {
        let bare = "合计 ¥100"
        // 不传票（老调用点姿势）：行为与从前逐字节一致。
        let decided = DraftAudit.decideCurrency(ocrText: bare,
                                                aiCurrency: "CNY", homeCurrency: "GBP")
        #expect(decided.code == "CNY")
        #expect(decided.certain)
        // Apple 两票自相矛盾（JPY+CNY）同样维持现状 —— 类内票绝不制造假冲突挤进分支②。
        let conflicted = DraftAudit.decideCurrency(ocrText: bare,
                                                   aiCurrency: "CNY", homeCurrency: "GBP",
                                                   appleVotes: ["JPY", "CNY"])
        #expect(conflicted.code == "CNY")
        #expect(conflicted.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 100, currency: "CNY",
                                    merchant: "星巴克", categoryName: "餐饮"),
            ocrText: bare)
        #expect(audit.suspicion(.currency) == nil)
        #expect(audit.tier == .zero)   // 无票不加噪：最常见的中文付款页一步没多
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "CNY" && cands.first?.evidenceZH == "原文符号")
        #expect(cands.contains { $0.value == "JPY" && $0.evidenceZH == "¥ 符号歧义" })
    }

    @Test("HK$ 单票红线：手工 HKD 票 + Apple HKD 票并集后仍是唯一铁证，绝不冒出 USD")
    func hkdNeverSplitsIntoTwoVotes() {
        let hk = "總計\tHK$711.50"
        #expect(DraftAudit.currencyFromSymbols(in: hk) == ["HKD"])   // 手工层单票（既有红线）
        // Mac 实测 Apple 对 HK$711.50 给的就是单票 HKD。
        let decided = DraftAudit.decideCurrency(ocrText: hk,
                                                aiCurrency: "EUR", homeCurrency: "GBP",
                                                appleVotes: ["HKD"])
        #expect(decided.code == "HKD")
        #expect(decided.certain)
        // 防御面：哪怕将来 Apple 把 HK$ 拆出 USD 副票，结论也必须还是 HKD。
        let defensive = DraftAudit.decideCurrency(ocrText: hk,
                                                  aiCurrency: "EUR", homeCurrency: "GBP",
                                                  appleVotes: ["HKD", "USD"])
        #expect(defensive.code == "HKD")
    }

    @Test("手工表兜底红线：NT$ / A$ / Kč 是 Apple 盲区（实测零匹配），零票不许削弱铁证")
    func manualTableBlindSpotsKeepTheirIron() {
        // appleVotes = []（检测跑了、零匹配）必须与不传票同样得到手工铁证。
        let ntd = DraftAudit.decideCurrency(ocrText: "Total NT$100",
                                            aiCurrency: "EUR", homeCurrency: "GBP",
                                            appleVotes: [])
        #expect(ntd.code == "TWD" && ntd.certain)
        let aud = DraftAudit.decideCurrency(ocrText: "Total A$20",
                                            aiCurrency: "EUR", homeCurrency: "GBP",
                                            appleVotes: [])
        #expect(aud.code == "AUD" && aud.certain)
        let czk = DraftAudit.decideCurrency(ocrText: "Celkem\t250 Kč",
                                            aiCurrency: "EUR", homeCurrency: "GBP",
                                            appleVotes: [])
        #expect(czk.code == "CZK" && czk.certain)
        // 有符号票时零 Apple 票也不许触发「读成字母」疑点。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 100, currency: "TWD",
                                    merchant: "全聯", categoryName: "日用"),
            ocrText: "Total NT$100",
            appleCurrencyVotes: [])
        #expect(audit.suspicion(.currency) == nil)
    }

    @Test("Apple 独票只当默认、不升铁证：全角 ￥（手工盲区）与 ISO 码 GBP")
    func appleOnlyVoteIsDefaultNotIron() {
        // 全角 ￥ 手工表看不见（U+FFE5 ≠ U+00A5），从前滑进分支③吃 AI 的猜测；
        // Apple 认得（实测 CNY 88.5）→ 现在默认 CNY，但票溯源不到字形，恒非铁证。
        let fullwidth = "合计 ￥88.50"
        #expect(DraftAudit.currencyFromSymbols(in: fullwidth).isEmpty)
        let cny = DraftAudit.decideCurrency(ocrText: fullwidth,
                                            aiCurrency: "GBP", homeCurrency: "GBP",
                                            appleVotes: ["CNY"])
        #expect(cny.code == "CNY")
        #expect(!cny.certain)
        // "50.00 GBP"（ISO 码印在页上）：Apple 认、手工不认 → 默认 GBP、同样非铁证。
        let gbp = DraftAudit.decideCurrency(ocrText: "Total 50.00 GBP",
                                            aiCurrency: "USD", homeCurrency: "EUR",
                                            appleVotes: ["GBP"])
        #expect(gbp.code == "GBP")
        #expect(!gbp.certain)
    }
}

// MARK: - §0.10 一期：「有金额无币种」疑点触发器

struct SymbolLostTriggerTests {

    /// E 形态但**无域名证据**的构造样本（同 LabFixtures.amazonBasketNoSymbol 的
    /// `Subtotal E50.00` 签名，去掉 amazon.co.uk 两行 —— 这正是 H4c 够不到的空档）。
    private static let noSymbolNoTLD = """
    COFFEE HOUSE
    Subtotal E50.00
    E25.00
    In stock
    """

    @Test("E50.00 签名 + 零票 + 零符号 → 0.7 疑点「没认出货币符号，可能被读成了字母」")
    func letterGluedAmountWithZeroVotesFires() {
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "EUR",
                                    merchant: "Coffee House", categoryName: "餐饮"),
            ocrText: Self.noSymbolNoTLD,
            appleCurrencyVotes: [])   // 实测：DataDetector 对 "Subtotal E50.00" 零匹配
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.7)
        #expect(audit.isFlagged(.currency))
        #expect(sus?.reasonZH.contains("没认出货币符号") == true)
        #expect(sus?.reasonZH.contains("字母") == true)
    }

    @Test("触发器的前提是检测真的跑过：老调用点（不传票）一个字都不变")
    func triggerRequiresTheDetectorToHaveRun() {
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "EUR",
                                    merchant: "Coffee House", categoryName: "餐饮"),
            ocrText: Self.noSymbolNoTLD)
        #expect(audit.suspicion(.currency) == nil)
    }

    @Test("零噪音红线：真·无符号小票（香港/支付宝）零票也绝不触发 —— 没有符号被吃的痕迹")
    func genuineBareReceiptsStayQuiet() {
        // Mac 实测：这两段文本 DataDetector 同样零匹配 —— 「零票」不等于「符号被误读」，
        // 少了字母紧贴金额这一条，整个中文小票场景每单都会被骚扰。
        let hk = DraftAudit.audit(
            draft: TransactionDraft(amount: 711.5, currency: "HKD",
                                    merchant: "明星海鮮酒家", categoryName: "餐饮"),
            ocrText: LabFixtures.hongKong,
            appleCurrencyVotes: [])
        #expect(hk.suspicion(.currency) == nil)
        let alipay = DraftAudit.audit(
            draft: TransactionDraft(amount: 15.00, currency: "CNY",
                                    merchant: "星巴克", categoryName: "餐饮"),
            ocrText: LabFixtures.alipay,
            appleCurrencyVotes: [])
        #expect(alipay.suspicion(.currency) == nil)
    }

    @Test("与 H4c 互斥：有域名矛盾时 H4c 先接住（文案带 TLD），绝不双重亮点")
    func triggerYieldsToH4c() {
        // amazonBasketNoSymbol 同时满足两者的前件（E50.00 签名 + .co.uk 两处 + 兜底 EUR）。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "EUR",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: LabFixtures.amazonBasketNoSymbol,
            appleCurrencyVotes: [])
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        #expect(currencySuspicions.first?.reasonZH.contains(".co.uk") == true)
        #expect(currencySuspicions.first?.reasonZH.contains("字母") == false)
    }

    @Test("签名判定本身：孤立字母紧贴两位小数才算，型号/单词结尾/负号/裸数字都不算")
    func letterGluedSignatureBoundaries() {
        #expect(DraftAudit.hasLetterGluedAmount(in: "Subtotal E50.00"))
        #expect(DraftAudit.hasLetterGluedAmount(in: "E25,00"))          // 欧式小数同型
        #expect(!DraftAudit.hasLetterGluedAmount(in: "ITEM12.50"))      // 单词结尾不是被吃的符号
        #expect(!DraftAudit.hasLetterGluedAmount(in: "清蒸魚\t168.00"))  // 裸金额
        #expect(!DraftAudit.hasLetterGluedAmount(in: "-15.00"))         // 负号支出
        #expect(!DraftAudit.hasLetterGluedAmount(in: "EH14 4AS"))       // 邮编无小数
        #expect(!DraftAudit.hasLetterGluedAmount(in: "extra E10 Gift Card"))  // E10 无小数：促销行既有闸门管
    }
}

// MARK: - §0.10 一期：regionTLDCurrency 扩表

struct RegionTLDExpansionTests {

    @Test("新后缀逐一命中，.co.jp/.com.hk/.com.cn 靠第二个点自然命中")
    func newSuffixesResolve() {
        #expect(DraftAudit.regionalCurrencyHint(in: "amazon.co.jp\nお会計 5000") == "JPY")
        #expect(DraftAudit.regionalCurrencyHint(in: "hktvmall.com.hk checkout") == "HKD")
        #expect(DraftAudit.regionalCurrencyHint(in: "tmall.com.cn 订单") == "CNY")
        #expect(DraftAudit.regionalCurrencyHint(in: "allegro.pl koszyk") == "PLN")
        #expect(DraftAudit.regionalCurrencyHint(in: "alza.cz kosik") == "CZK")
        #expect(DraftAudit.regionalCurrencyHint(in: "digitec.ch warenkorb") == "CHF")
        #expect(DraftAudit.regionalCurrencyHint(in: "elgiganten.se kassa") == "SEK")
        #expect(DraftAudit.regionalCurrencyHint(in: "bilka.dk kurv") == "DKK")
        #expect(DraftAudit.regionalCurrencyHint(in: "komplett.no handlekurv") == "NOK")
        // H4b 文案要引用原文后缀：hits 里留的是 `jp` 这一段。
        #expect(DraftAudit.regionalTLDHits(in: "amazon.co.jp").first?.suffix == "jp")
    }

    @Test("既有约定不破：只匹配小写；老 co.uk 表项照旧")
    func conventionsSurviveTheExpansion() {
        #expect(DraftAudit.regionalCurrencyHint(in: "AMAZON.CO.JP") == nil)   // 大写不是域名
        #expect(DraftAudit.regionalCurrencyHint(in: "many items.It looks") == nil)
        #expect(DraftAudit.regionalCurrencyHint(in: "amazon.co.uk") == "GBP")
        // 多后缀矛盾照旧自我抵消。
        #expect(DraftAudit.regionalCurrencyHint(in: "amazon.co.jp\nallegro.pl") == nil)
    }

    @Test("扩表接进 H4 消歧：.pl 页面上 zł/€ 冲突要修成 PLN")
    func newTLDResolvesSymbolConflict() {
        let decided = DraftAudit.decideCurrency(ocrText: "allegro.pl\nSUMA\t45,50 zł\nfee\t€10",
                                                aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(decided.code == "PLN")
        #expect(!decided.certain)
    }
}

// MARK: - §0.10 二期：币种证据议会（弹劾 / 类内裁决 / 零符号升级）
//
// 决策树骨架不动，分支上加议会层。信号家族：TLD(1.0)/script(1.0)/decimal(0.5)
// 全 on-image + history(1.0, off-image, 账本实时派生)。三道弹劾硬门槛、A4 反事实、
// decimal 越权红线、零噪音红线在这里逐一钉死。script 家族的语言判定全部经
// 2026-08-09 Mac 探针实测（scratchpad scriptprobe，约束集 [zh-Hans,zh-Hant,ja,en]）。

struct CurrencyCouncilImpeachmentTests {

    @Test("弹劾成立正面：全页 £→€ 统一误读 + GBP 商户历史 → 默认翻成 GBP + 0.8 疑点 + € 币种一键可回")
    func impeachmentFlipsUniformMisreadWithHistory() {
        // 一期 H4b 只能「值不动 + 疑点」；二期议会：TLD(.co.uk→GBP 1.0) + history(GBP 1.0)
        // [+ decimal 点小数 0.5] ≥ 2.0，含 on-image 票，€ 铁证零支持 → 三道门全过。
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasketAllEuro)
        #expect(DraftAudit.currencyFromSymbols(in: text) == ["EUR"])   // 前提：唯一符号铁证

        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR",
                                                homeCurrency: "EUR", historyCurrency: "GBP")
        #expect(decided.code == "GBP")
        #expect(!decided.certain)   // 弹劾翻的是默认值，绝不是新铁证

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "GBP",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: text,
            historyCurrency: "GBP")
        // 疑点 0.8：文案列出依据（域名+账本）和被弹劾的原符号。恰好一条，不与 H4b 双亮。
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        let sus = currencySuspicions.first
        #expect(sus?.score == 0.8)
        #expect(sus?.reasonZH.contains("€") == true)
        #expect(sus?.reasonZH.contains("GBP") == true)
        #expect(sus?.reasonZH.contains("页面域名") == true)
        #expect(sus?.reasonZH.contains("你的账本") == true)
        #expect(sus?.reasonEN.contains("GBP") == true)
        // 候选：当前值 GBP 占第一位，原符号币种 EUR 紧随其后一键可回。
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "GBP")
        #expect(cands.count >= 2 && cands[1].value == "EUR")
        #expect(cands[1].evidenceZH == "原文符号")
    }

    @Test("门槛一负面：无历史时票力只有 1.5（TLD+decimal）< 2.0 → 维持铁证（一期 H4b 姿势原样）")
    func gateOneTallyBelowThresholdKeepsIron() {
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(LabFixtures.amazonBasketAllEuro)
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR",
                                                homeCurrency: "GBP", historyCurrency: nil)
        #expect(decided.code == "EUR")
        #expect(decided.certain)   // 铁证纹丝不动，H4b 疑点+候选由既有测试钉着
    }

    @Test("门槛二负面：纯 off-image 合议（哪怕票力够 2.0）永不翻案 —— A4 的结构保证")
    func gateTwoRequiresAnOnImageBacker() {
        // 今天 history 是唯一 off-image 家族、单票 1.0 过不了门槛一，这道门看似多余 ——
        // 它防的是未来：任何新 off-image 家族加进来，纯账本合议仍然翻不了铁证。
        let pureOffImage = [
            DraftAudit.CurrencyCouncilVote(family: .history, code: "GBP",
                                           weight: DraftAudit.councilStrongVote, onImage: false),
            DraftAudit.CurrencyCouncilVote(family: .script, code: "GBP",
                                           weight: DraftAudit.councilStrongVote, onImage: false),
        ]
        #expect(DraftAudit.councilImpeachment(iron: "EUR", votes: pureOffImage) == nil)
        // 对照：同票力、其中一张换成 on-image → 弹劾成立。
        let withOnImage = [
            DraftAudit.CurrencyCouncilVote(family: .history, code: "GBP",
                                           weight: DraftAudit.councilStrongVote, onImage: false),
            DraftAudit.CurrencyCouncilVote(family: .tld, code: "GBP",
                                           weight: DraftAudit.councilStrongVote, onImage: true),
        ]
        #expect(DraftAudit.councilImpeachment(iron: "EUR", votes: withOnImage)?.code == "GBP")
    }

    @Test("门槛三负面：铁证有任何一票支持（真 € 页的逗号小数护城河）→ 弹劾不成立")
    func gateThreeIronSupportBlocksImpeachment() {
        // 构造：.co.uk 域名 + GBP 历史都反对，但页面金额是欧陆逗号小数 —— 一张真的
        // 欧元账单（在英国网站上买欧元计价的东西）就长这样。decimal 给 EUR 上 0.5
        // 护城河，弹劾必须刹车。
        let trueEuroOnUKDomain = """
        amazon.co.uk
        Gift wrap\t€2,50
        TOTAAL\t€14,21
        amazon.co.uk
        """
        let decided = DraftAudit.decideCurrency(ocrText: trueEuroOnUKDomain, aiCurrency: "EUR",
                                                homeCurrency: "EUR", historyCurrency: "GBP")
        #expect(decided.code == "EUR")
        #expect(decided.certain)
        // helper 级同款：tally(GBP)=2.0 达标、有 on-image，但 tally(EUR)=0.5 ≠ 0 → nil。
        let votes = DraftAudit.currencyCouncilVotes(ocrText: trueEuroOnUKDomain,
                                                    historyCurrency: "GBP")
        #expect(DraftAudit.councilImpeachment(iron: "EUR", votes: votes) == nil)

        // H4b 推广后不双亮：TLD 和账本同时反对时，恰好一条疑点（H4b 的域名文案先接住），
        // GBP 候选也只出现一次。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 14.21, currency: "EUR",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: trueEuroOnUKDomain,
            historyCurrency: "GBP")
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        #expect(currencySuspicions.first?.reasonZH.contains("印着的符号") == true)
        let gbp = audit.candidates(.currency).filter { $0.value == "GBP" }
        #expect(gbp.count == 1)
        #expect(gbp.first?.evidenceZH == "页面域名")
    }

    @Test("⚠️ A4 永久反事实：真 EUR 小票（€ + 欧陆语境）配 GBP 商户历史 —— 绝不许翻")
    func a4GenuineEuroReceiptWithGBPHistoryNeverFlips() {
        // 这是「铁证哲学没被稀释」的证明，二期的锚：history 单票 1.0 < 2.0（门槛一）、
        // off-image（门槛二）、逗号小数还给 EUR 上了护城河（门槛三）——三道门每一道
        // 都独立地拦住它。旅行场景（同名商户跨国消费）就靠这条兜底：
        // 你在英国常买的店，人在欧陆的真 € 小票永远不会被账本习惯改写。
        let genuineEuroReceipt = """
        SAHAN SUPERMARKT
        BROOD\t€2,19
        KAAS\t€5,80
        TOTAAL\t€14,21
        """
        let decided = DraftAudit.decideCurrency(ocrText: genuineEuroReceipt, aiCurrency: "EUR",
                                                homeCurrency: "GBP", historyCurrency: "GBP")
        #expect(decided.code == "EUR")
        #expect(decided.certain)   // 铁证地位不因账本反对而降格

        // 值不许动，但矛盾要摆出来（H4b 推广到账本单票）：0.7 疑点 + GBP 一键候选。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 14.21, currency: "EUR",
                                    merchant: "SAHAN", categoryName: "餐饮"),
            ocrText: genuineEuroReceipt,
            historyCurrency: "GBP")
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.7)
        #expect(sus?.reasonZH.contains("账本") == true)
        #expect(sus?.reasonZH.contains("GBP") == true)
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "EUR")   // 当前值（铁证）永远第一
        #expect(cands.count >= 2 && cands[1].value == "GBP")
        #expect(cands[1].evidenceZH == "你的账本")
    }
}

struct CurrencyCouncilIntraClassTests {

    @Test("¥ 类内赢历史：日本 FamilyMart（¥+假名）配 CNY 历史 → 假名 on-image 票胜出，JPY")
    func kanaBeatsCNYHistoryInsideYenClass() {
        // 旅行场景反事实：常在中国消费（历史 CNY）的人在日本便利店截图 ——
        // 图上的假名 > 账本习惯。Apple 票缺席（老调用点/检测没跑）议会也能裁。
        let jp = "ファミリーマート\n合計 ¥1,200\nクレジットカード"
        let decided = DraftAudit.decideCurrency(ocrText: jp, aiCurrency: "CNY",
                                                homeCurrency: "GBP", historyCurrency: "CNY")
        #expect(decided.code == "JPY")
        #expect(!decided.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 1200, currency: "JPY",
                                    merchant: "FamilyMart", categoryName: "日用"),
            ocrText: jp,
            historyCurrency: "CNY")
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.6)
        #expect(sus?.reasonZH.contains("页面语言") == true)   // script 票与 Apple 票同款措辞
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "JPY")
        #expect(cands.first?.evidenceZH == "按页面语言")
        #expect(cands.count >= 2 && cands[1].value == "CNY" && cands[1].evidenceZH == "原文符号")
    }

    @Test("¥ 真空补位：裸 ¥ 无任何 on-image 语境 + JPY 历史 → 历史定类内默认（仍亮疑点+CNY 候选）")
    func historyFillsTheYenVacuum() {
        // ¥ 的字形本来就分不出成员，类内默认 CNY 只是硬规定不是证据 ——
        // 真空里账本习惯是最好的先验。这不是「历史翻铁证」：红线针对的是
        // £/€ 那种字形可辨的真铁证（A4 钉死），不是家族类内的席位选择。
        let bare = "Receipt\n¥1,200"
        let decided = DraftAudit.decideCurrency(ocrText: bare, aiCurrency: "CNY",
                                                homeCurrency: "GBP", historyCurrency: "JPY")
        #expect(decided.code == "JPY")
        #expect(!decided.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 1200, currency: "JPY",
                                    merchant: "Tokyo Store", categoryName: "日用"),
            ocrText: bare,
            historyCurrency: "JPY")
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.6)
        #expect(sus?.reasonZH.contains("账本") == true)
        #expect(audit.candidates(.currency).contains { $0.value == "CNY" && $0.evidenceZH == "原文符号" })

        // 历史 CNY（与硬默认一致）→ 铁证照旧，且歧义已由习惯解掉：JPY 陪跑候选不再摆。
        let agreeing = DraftAudit.decideCurrency(ocrText: bare, aiCurrency: "CNY",
                                                 homeCurrency: "GBP", historyCurrency: "CNY")
        #expect(agreeing.code == "CNY")
        #expect(agreeing.certain)
        let quietAudit = DraftAudit.audit(
            draft: TransactionDraft(amount: 1200, currency: "CNY",
                                    merchant: "全家", categoryName: "日用"),
            ocrText: bare,
            historyCurrency: "CNY")
        #expect(quietAudit.suspicion(.currency) == nil)
        #expect(!quietAudit.candidates(.currency).contains { $0.value == "JPY" })
    }

    @Test("$ 类内裁决：.hk 域名或 HKD 账本把裸 $ 判到港币，USD 一键可回；无信号维持 USD")
    func dollarClassAdjudicationByDomainOrLedger() {
        // on-image（TLD .hk）：script 对 $ 类刻意弃权（zh-Hant 是 HKD/TWD/CNY 三分），
        // Apple 恒判 USD（一期实测无信息量）—— 域名和账本是唯二的类内票。
        let hkSite = "parknshop.com.hk\n總計\t$45.60"
        let byDomain = DraftAudit.decideCurrency(ocrText: hkSite, aiCurrency: "USD",
                                                 homeCurrency: "GBP")
        #expect(byDomain.code == "HKD")
        #expect(!byDomain.certain)
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 45.60, currency: "HKD",
                                    merchant: "百佳", categoryName: "日用"),
            ocrText: hkSite)
        let sus = audit.suspicion(.currency)
        #expect(sus?.score == 0.6)
        #expect(sus?.reasonZH.contains("页面域名") == true)
        #expect(sus?.reasonZH.contains("美元") == true)
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "HKD" && cands.first?.evidenceZH == "页面域名")
        #expect(cands.contains { $0.value == "USD" && $0.evidenceZH == "原文符号" })

        // off-image（账本）真空补位：繁体页 script 弃权（Mac 实测 zh-Hant=0.74）。
        let hkReceipt = "百佳超級市場 $45.60 八達通"
        let byLedger = DraftAudit.decideCurrency(ocrText: hkReceipt, aiCurrency: "USD",
                                                 homeCurrency: "GBP", historyCurrency: "HKD")
        #expect(byLedger.code == "HKD")
        #expect(!byLedger.certain)

        // 无信号 → USD 硬默认纹丝不动（美国用户一个字没变）。
        let bare = DraftAudit.decideCurrency(ocrText: "TOTAL\t$45.60", aiCurrency: "EUR",
                                             homeCurrency: "GBP")
        #expect(bare.code == "USD")
        #expect(bare.certain)
    }
}

struct CurrencyCouncilScriptSignalTests {

    @Test("script 字符级判据：假名≥2 → JPY；简体过线 → CNY；繁体弃权；汉字<4 不投")
    func characterRulesComeFirst() {
        // 假名铁判（Mac 实测：受约束 recognizer 对这段混排文本给 en=1.00 的荒唐答案，
        // 字符级判据才靠得住 —— 这就是「字符级优先」的原因）。
        #expect(DraftAudit.scriptCurrencyVote(in: "FamilyMart 渋谷店\nレシート\n¥1,200 現金") == "JPY")
        // 简体（Mac 实测 zh-Hans=0.95 / 0.85，远超 0.6 线）。
        #expect(DraftAudit.scriptCurrencyVote(in: "全家便利店\n合计 ¥12.00\n微信支付\n2026年8月9日") == "CNY")
        #expect(DraftAudit.scriptCurrencyVote(in: "支付宝\n付款成功\n-15.00\n商家 星巴克\n2026-07-19 08:31") == "CNY")
        // 繁体弃权：HKD/TWD/CNY 三分天下，不硬猜（Mac 实测 zh-Hant=0.91）。
        #expect(DraftAudit.scriptCurrencyVote(in: LabFixtures.hongKong) == nil)
        // 汉字 <4：证据太薄，不投。
        #expect(DraftAudit.scriptCurrencyVote(in: "合计 ¥100") == nil)
    }

    @Test("script 噪声防线：波兰小票冒汉字（历史教训）与纯英文页永不投票")
    func ocrNoiseAndEnglishNeverVote() {
        // 汉字 ≥4 的门槛就是防 OCR 噪声：波兰小票凭空冒出一两个汉字的历史教训。
        #expect(DraftAudit.scriptCurrencyVote(in: "SKLEP ABC\nSPRZEDAZ 8,27\nSUMA 8,27 zł\n木李") == nil)
        // 冒到 5 个也不许投：约束集里的 en 是垃圾桶 —— 拉丁为主的页面落到 en 头上
        // （Mac 实测 en=1.00），而 en 永不投票（爱尔兰英文 € 页同理受保护）。
        #expect(DraftAudit.scriptCurrencyVote(in: "SKLEP ABC\nSPRZEDAZ 8,27\nSUMA 8,27 zł\n木李田口水") == nil)
        // 纯英文购物车（爱尔兰 €）：连 recognizer 都不必请（han=0）。
        #expect(DraftAudit.scriptCurrencyVote(in: "Order summary\nSubtotal €50.00\nTotal €54.99") == nil)
    }
}

struct CurrencyCouncilDecimalRedLineTests {

    @Test("decimal 越权红线：只在 £↔€ 之争计票 —— 分支③与其它争议永远 0")
    func decimalOnlyCountsInPoundEuroDisputes() {
        // 原型的历史污点：它曾给香港小票（点小数）投过 GBP。计票口径钉死：
        // disputePair == {GBP, EUR} 才计，分支③（disputePair=nil）永不计。
        let decimalGBP = DraftAudit.CurrencyCouncilVote(
            family: .decimal, code: "GBP",
            weight: DraftAudit.councilWeakVote, onImage: true)
        #expect(DraftAudit.councilTally("GBP", votes: [decimalGBP], disputePair: nil) == 0)
        #expect(DraftAudit.councilTally("GBP", votes: [decimalGBP], disputePair: ["GBP", "EUR"]) == 0.5)
        #expect(DraftAudit.councilTally("GBP", votes: [decimalGBP], disputePair: ["USD", "HKD"]) == 0)
    }

    @Test("香港小票端到端：点小数绝不给 GBP 半点戏份 —— 零疑点零 GBP 候选")
    func hongKongReceiptGetsNoSterlingNoise() {
        // 168.00 / 711.5 全是点小数，decimal 家族会产出 GBP 票 —— 但它进不了任何裁决：
        // 零符号分支不计它，繁体 script 弃权，无 TLD、无历史 → 议会全程沉默。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 711.5, currency: "HKD",
                                    merchant: "明星海鮮酒家", categoryName: "餐饮"),
            ocrText: LabFixtures.hongKong,
            appleCurrencyVotes: [],
            aiCurrency: "HKD")
        #expect(audit.suspicion(.currency) == nil)
        #expect(!audit.candidates(.currency).contains { $0.value == "GBP" })
    }
}

struct CurrencyCouncilZeroSymbolTests {

    @Test("全 E 有历史升级：零符号 + 域名与账本同指 GBP → 兜底 EUR 让位 + 0.7 疑点 + AI 原值可回")
    func allEFrameUpgradesWithTwoFamilies() {
        // H4c 的空档在二期补上：一期只能「EUR + 疑点 + GBP 候选」（多一次点击），
        // 现在 ≥2 强家族一致时默认直接对。仍非铁证，依据说给用户听。
        let text = LabFixtures.amazonBasketNoSymbol
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR",
                                                homeCurrency: "EUR", appleVotes: [],
                                                historyCurrency: "GBP")
        #expect(decided.code == "GBP")
        #expect(!decided.certain)

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "GBP",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: text,
            homeCurrency: "EUR",
            appleCurrencyVotes: [],
            aiCurrency: "EUR",
            historyCurrency: "GBP")
        // 恰好一条疑点：升级文案（带依据），不是「读成字母」也不是 H4c 的「币种是猜的」。
        let currencySuspicions = audit.suspicions.filter { $0.field == .currency }
        #expect(currencySuspicions.count == 1)
        let sus = currencySuspicions.first
        #expect(sus?.score == 0.7)
        #expect(sus?.reasonZH.contains("你的账本") == true)
        #expect(sus?.reasonZH.contains("GBP") == true)
        #expect(sus?.reasonZH.contains("字母") == false)
        // 候选：当前值 GBP 第一（证据=依据清单），AI 的 EUR 一键可回。
        let cands = audit.candidates(.currency)
        #expect(cands.first?.value == "GBP")
        #expect(cands.contains { $0.value == "EUR" && $0.evidenceZH == "AI" })
    }

    @Test("单家族维持现状：只有域名指向 GBP → 兜底不动，H4c 疑点姿势一字不变")
    func singleFamilyKeepsTheFallback() {
        let text = LabFixtures.amazonBasketNoSymbol
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "EUR",
                                                homeCurrency: "EUR", appleVotes: [])
        #expect(decided.code == "EUR")
        #expect(!decided.certain)
        // H4c 文案（「币种是猜的」）由既有测试钉着；这里只确认议会没越权。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 50.00, currency: "EUR",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: text,
            homeCurrency: "EUR",
            appleCurrencyVotes: [],
            aiCurrency: "EUR")
        #expect(audit.suspicion(.currency)?.reasonZH.contains("币种是猜的") == true)
    }

    @Test("零噪音红线：议会结论 == 既有兜底值 → 不亮任何新疑点")
    func councilAgreementWithFallbackStaysSilent() {
        // 英国用户（AI 也说 GBP）+ 无符号 UK 页 + GBP 账本：议会结论与兜底一致，
        // 值没变，一个新疑点都不许亮 —— 每天最常见的场景一粒噪音都不能加。
        let text = "amazon.co.uk\nOrder total 12.99\namazon.co.uk"
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "GBP",
                                                homeCurrency: "GBP", appleVotes: [],
                                                historyCurrency: "GBP")
        #expect(decided.code == "GBP")

        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 12.99, currency: "GBP",
                                    merchant: "Amazon", categoryName: "购物"),
            ocrText: text,
            homeCurrency: "GBP",
            appleCurrencyVotes: [],
            aiCurrency: "GBP",
            historyCurrency: "GBP")
        #expect(audit.suspicion(.currency) == nil)
        #expect(audit.tier == .zero)
    }
}

// MARK: - 实拍纸质小票的金额陷阱（2026-08-10，Zenodo PT 190 张实拍评测台）
//
// 这一组全部来自**真实手持实拍小票**上真正抓错过的样本（OPTIMIZATION.md §0.12）。
// 与前面几组不同，它们不是屏幕截图 —— 纸质小票票尾的 IVA/MwSt 汇总块是截图链路
// 从来没有过的版面，也是把 Top-1 从 65.3% 拖住的头号原因。
//
// 三条防线各钉一组：
//   ① decoyPhrases 硬否决（`Total de Imposto` 这类 decoyKeywords 抓不到的）
//   ② 现金交付/找零（`Total entregue` 是付出去的整钞，不是消费额）
//   ③ 税率汇总表格行降级（`Total ⇥ 18.46 ⇥ 4.25`，两列之和才是总额）

@Suite("实拍小票：税额/件数/现金交付不能当总额")
struct PaperReceiptAmountDecoyTests {

    /// 真实样本 20210213_140607：`Total de Imposto 0,94` 曾被记成 0.94，真值 6.14。
    /// `IMPOSTO` 不含 `IVA` / `TAX` 任何一个子串，旧的 decoyKeywords 完全抓不到，
    /// 于是它是纯 +3 分、又印在票尾拿行位分，稳赢真正的 TOTAL 行。
    @Test("葡语税额合计 Total de Imposto 不是总额")
    func portugueseTaxTotalIsNotTheAmount() {
        let text = """
        CAFE CENTRAL
        Total de Imposto\t0,94
        Recebido EUROS:\t6,14
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        let tax = mentions.first { $0.value == 0.94 }
        #expect(tax?.isTotalish == false, "税额合计绝不能算总额级")
        #expect(tax?.isDecoy == true)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 6.14)
    }

    /// 真实样本 20210215_163914：`( N. TOTAL DE ARTIGOS: 8 )` 里的**商品件数 8**
    /// 曾被记成 8.00 元，真值 20.31。裸整数本来会被噪音闸门挡掉，
    /// 是 `isTotalish` 给它开的门 —— 所以这条同时钉住闸门不被绕过。
    @Test("商品件数 TOTAL DE ARTIGOS 不是金额")
    func itemCountIsNotMoney() {
        let text = """
        PINGO DOCE
        TOTAL\t20,31
        ( N. TOTAL DE ARTIGOS:\t8 )
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 8 }?.isTotalish != true)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 20.31)
    }

    /// 真实样本三连 20210215_165136 / _165921 / _165944：
    /// `Total entregue` 是**交给收银员的整钞**（10,00 / 20,00 / 40,00），
    /// 真值分别是 9.90 / 12.42 / 38.04 —— 错得非常有规律，全是「付整钞找零」。
    /// ⚠️ 同一组里 `Numerário`（现金）刻意**不**压制：实测它几乎总是等于总额。
    @Test("Total entregue 是交付现金，不是消费额", arguments: [
        ("9,90", "10,00", 9.90), ("12,42", "20,00", 12.42), ("38,04", "40,00", 38.04),
    ])
    func cashTenderedIsNotTheAmount(total: String, tendered: String, expected: Double) {
        let text = """
        RESTAURANTE
        Total a pagar:\t\(total)
        Total entregue:\t\(tendered)
        """
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == expected)
    }

    /// 真实样本 20210215_160646 / 20210213_135750：欧陆小票票尾的税率汇总块
    /// 表尾行同样以 `Total` 开头，但它是**多列**的（不含税基数 + 税额），
    /// 两列之和才是要记的钱：18.46 + 4.25 = 22.71、8.11 + 1.87 = 9.98。
    @Test("税率汇总块的多列 Total 行不算总额级", arguments: [
        ("22,71", "18.46", "4.25", 22.71), ("9,98", "8.11", "1.87", 9.98),
    ])
    func taxBreakdownRowIsDemoted(total: String, base: String, vat: String, expected: Double) {
        let text = """
        SUPERMERCADO
        TOTAL\t\(total)
        Base\tTaxa\tValor IVA
        Total\t\(base)\t\(vat)
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == Double(base) }?.isTotalish != true)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == expected)
    }

    /// 反向红线：单列的总额行**绝不能**被表格行规则误伤。
    /// `TOTAL 3 ITEMS 42.28` 里的裸 3 不带小数，不算一列。
    @Test("单列总额行不受表格降级影响")
    func singleColumnTotalSurvives() {
        let text = "TESCO\nTOTAL 3 ITEMS\t42.28"
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 42.28 }?.isTotalish == true)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 42.28)
    }

    /// 反向红线：`Total (com IVA)` 既含 TOTAL 又含 IVA，
    /// 不豁免就会被单词级诱饵抵消成 0 分，反而输给杂讯。真值是含税那个。
    @Test("含税总额 com IVA 豁免 IVA 诱饵")
    func taxInclusiveTotalIsNotDemoted() {
        let text = """
        LOJA
        Total (sem IVA) : 69,76 EUR
        Total (com IVA) : 85,80 EUR
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 85.80 }?.isTotalish == true)
        #expect(mentions.first { $0.value == 69.76 }?.isTotalish == false, "不含税小计不是总额")
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 85.80)
    }

    /// 红线：`minimumTextHeightFraction` 必须显式设置。
    /// Vision 的 Swift 新 API 默认 1/32，会在实拍照片上大规模丢行
    /// （实测 Recall 95.3% → 98.4%）。这条防的是有人「优化」时把它删掉。
    @Test("OCR 文字高度下限保持显式设置")
    func minimumTextHeightFractionIsPinned() {
        #expect(ReceiptOCR.defaultMinTextHeightFraction == 0.01)
    }
}

// MARK: - 英国票 + 付款完成页的金额陷阱（2026-08-10 第二轮，§0.12）
//
// 来源两处，都是真实截图/照片上抓错过的：
//   · WildReceipt £ 子集 71 张真实英国实拍（BALANCE DUE / £ 粘连 / 件数）
//   · 模拟器 Safari 真实截图的付款完成页 28 张（分期 / 汇率换算 / SUMME）
// 后者填的是 PROJECT.md §7『候选质量的真实语料覆盖仍不全』里挂了很久的
// 「单列付款完成页零真实样本」那半条。
// ⚠️ 按**标题**引用、不写编号：§7 每轮都会因为条目增删而重编号，
//    写死「§7-1」几个月后就指到别的条目上去了（这行原本就是这么漂的）。

@Suite("英国票与付款页：余额/粘连/分期/换算/欧陆总额词")
struct UKAndPaymentPageAmountTests {

    /// 真实样本（WildReceipt £ 子集）：`BALANCE DUE £5.55` 输给了同页的
    /// `adult hot meal (over £4.50)` —— 单词 `BALANCE` 在 decoyKeywords 里
    /// （它挡的是礼品卡余额），把真总额 −3 抵消掉了。
    @Test("BALANCE DUE 是总额，不能被 BALANCE 诱饵压掉")
    func balanceDueIsTotal() {
        let text = """
        THE CAFE
        adult hot meal (over £4.50) in the cafe
        BALANCE DUE\t£5.55
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 5.55 }?.isTotalish == true)
        #expect(mentions.first { $0.value == 5.55 }?.isDecoy == false)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 5.55)
    }

    /// 真实样本：Vision 把小字号 `£` 直接读成一个**数字**粘进金额 ——
    /// 同一张票上 `Total: 817.99` + `Cash: 617.99`，真值 £17.99。
    /// 字形分类器救不了（字符已经是数字，不在触发面上）。
    /// 后缀共识**只加候选、不改原值**：17.99 必须出现在 mentions 里（进 anyOf 约束
    /// 和确认卡片），而 817.99 / 617.99 **必须原样保留**（万一真是两笔钱）。
    @Test("£ 被读成数字粘连：共享后缀补成候选，原值不动")
    func poundSpliceAddsSuffixCandidate() {
        let text = """
        SHOP
        Subtotal:\t216.35
        Total:\t817.99
        Cash:\t617.99
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.contains { abs($0.value - 17.99) < 0.005 }, "共享后缀 17.99 要补进候选")
        #expect(mentions.contains { abs($0.value - 817.99) < 0.005 }, "原值不许被改写")
        #expect(mentions.contains { abs($0.value - 617.99) < 0.005 }, "原值不许被改写")
    }

    /// 红线：两笔**恰好只差首位**的真实金额不能被误合。
    /// 后缀共识要求后缀整数部分 ≥2 位；`£7.99` 与 `£8.99` 这种不触发。
    @Test("只差首位但后缀太短的两笔真金额不触发合并")
    func shortSuffixDoesNotTriggerSplice() {
        let text = "SHOP\nItem A\t7.99\nItem B\t8.99"
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(!mentions.contains { abs($0.value - 0.99) < 0.005 })
    }

    /// 真实截图（付款完成页）：`or 3 interest-free payments of £14.99`
    /// 印在大金额下面，两者都没有总额标签时它靠行位分直接赢 —— 真值 44.97。
    @Test("分期付款行不是要记的金额")
    func instalmentLineIsNotTheAmount() {
        let text = """
        Order confirmed
        £44.97
        ASOS
        or 3 interest-free payments of £14.99
        """
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 44.97)
    }

    /// 真实截图：`approx €50.10 · rate 1.1597` 是同一笔钱的换算，不是另一笔钱。
    /// 记账只记原币，换算归 App 自己（「不合并币种」哲学）。
    @Test("汇率换算行不是要记的金额")
    func currencyConversionLineIsNotTheAmount() {
        let text = """
        Payment sent
        £43.20
        approx €50.10 · rate 1.1597
        Booking.com
        """
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 43.20)
    }

    /// `SUMME` 是德语小票**最常见**的总额词，之前表里只有 `GESAMT` ——
    /// 真实翻车：`SUMME EUR 18,74` 拿不到 +3，输给 MwSt 汇总块里的 `15,75`。
    @Test("德语 SUMME 是总额级")
    func germanSummeIsTotal() {
        let text = """
        REWE MARKT
        Milch 1L\t1,19
        SUMME EUR\t18,74
        Geg. BAR\t20,00
        Rückgeld\t1,26
        A 19%\t15,75 2,99 18,74
        """
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 18.74 }?.isTotalish == true)
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 18.74)
    }

    /// 反向红线：件数标签**只压制裸整数**。同一批语料里
    /// `Total No. Items: 24 ⇥ Total Amount ⇥ £99.33` 的件数标签和真总额共享
    /// 同一个 leftLabel —— 整行否决会把 99.33 一起杀掉（实测就这么翻过车）。
    @Test("件数标签压不到同标签下的真金额")
    func itemCountPhraseOnlyBlocksBareIntegers() {
        let text = "SHOP\nTotal No. Items: 24\tTotal Amount\t£99.33"
        let mentions = DraftAudit.moneyMentions(in: text)
        #expect(mentions.first { $0.value == 99.33 }?.isDecoy == false, "真总额不能被件数标签杀掉")
        #expect(mentions.first { $0.value == 24 }?.isTotalish != true, "件数不能算总额")
        #expect(DraftAudit.heuristicDraft(ocrText: text).amount == 99.33)
    }
}

// MARK: - 补读通道（§0.13：两级制金额池）
//
// Vision 会把数字本身读错（£17.99→817.99、22,40→22,20）—— 这类错对记账 App 是
// **静默错账**，audit 的文本层规则救不了。解药是「多样化重读」：1.25× 上采样重跑
// RecognizeTextRequest + RecognizeDocumentsRequest 第二读（8 张硬核失败实测救回 5 张，
// 两通道对数字的错误互不相关）。本组测试钉住纯逻辑半场：合并、去重、两级排序。
// Vision 半场无法单测（要真图），由评测台盖（OPTIMIZATION.md §0.13）。

@Suite("补读通道：两级制金额池")
struct AuxiliaryMentionTests {

    /// 补读只补「主读没有的值」，且必须带 isAuxiliary 标记。
    /// 场景是热敏单字混淆：主读把 22,40 读成 22,20，补读读对了。
    /// （⚠️ 不要用 817.99/617.99 当测试输入 —— 那会触发 £ 粘连后缀共识，
    /// 17.99 在主读池里就已经有了，补读去重后为空，2026-08-10 就这么踩过。）
    @Test("补读值去重合并并打标")
    func auxMentionsAreDedupedAndFlagged() {
        let primary = DraftAudit.moneyMentions(in: "TOTAL\t22,20\nIVA\t1,50")
        let aux = DraftAudit.auxiliaryMentions(
            primary: primary,
            auxTexts: ["TOTAL 22,40\nIVA 1,50", "TOTAL 22,40"])   // 1,50 主读已有；22,40 只进一次
        #expect(aux.count == 1, "22,40 只进一次，1,50 不重复进")
        #expect(aux.first?.isAuxiliary == true)
        #expect(abs((aux.first?.value ?? 0) - 22.40) < 0.005)
    }

    /// **两级制红线**：补读候选永不把主读候选挤出前排。
    /// 评测实证（§0.13）：同权竞排时 PT Top-3 从 92.1% 掉到 90.0%。
    @Test("补读候选排在全部主读候选之后")
    func auxCandidatesRankAfterAllPrimary() {
        let primary = DraftAudit.moneyMentions(in: "TOTAL\t43.20\nSub\t38.40\nItem\t16.00")
        var aux = DraftAudit.moneyMentions(in: "TOTAL\t99.99").map { m -> DraftAudit.MoneyMention in
            var f = m; f.isAuxiliary = true; return f
        }
        aux = aux.filter { $0.value == 99.99 }
        let cands = DraftAudit.amountCandidates(mentions: primary + aux, current: 0)
        // 第 1 位是「当前值」占位；补读的 99.99 虽然带 TOTAL 标签（+3 分），
        // 也必须排在主读三个值之后（此处恰好被 4 席上限挤掉）。
        let values = cands.dropFirst().map(\.value)
        #expect(!values.prefix(2).contains("99.99"), "补读不许挤进主读前排")
    }

    /// anyOf 池不分级：补读值必须能进（模型选得到，天花板才真的抬了）。
    @Test("amountChoices 追加补读值且不超 20 上限")
    func amountChoicesIncludeAuxiliary() {
        let choices = TransactionAIAnalyzer.amountChoices(
            in: "TOTAL\t817.99\nCash\t617.99", auxiliaryAmounts: [17.99])
        #expect(choices.contains("17.99"))
        #expect(choices.count <= 20)
        // 主读的两个值都还在（补读只增不删）
        #expect(choices.contains("817.99") && choices.contains("617.99"))
    }

    /// 默认参数红线：不传补读 = 行为与引入前逐字节一致（截图主链路零影响）。
    @Test("不传补读时行为不变")
    func noAuxIsNoOp() {
        let text = "TOTAL\t42.28\nSub\t40.00"
        let a = DraftAudit.audit(
            draft: TransactionDraft(amount: 42.28, currency: "GBP",
                                    merchant: "Tesco", categoryName: "Food"),
            ocrText: text)
        let b = DraftAudit.audit(
            draft: TransactionDraft(amount: 42.28, currency: "GBP",
                                    merchant: "Tesco", categoryName: "Food"),
            ocrText: text, auxiliaryMentions: [])
        #expect(a.candidates(.amount).map(\.value) == b.candidates(.amount).map(\.value))
    }
}

/// 财政 QR 解析（§0.13）：纯字符串半场。
/// 葡萄牙 2022 起法定强制每张认证小票印 QR，`O:` 字段 = 含税总额，
/// 恒为点号小数（机器值，与票面印刷的逗号小数无关）。
/// 190 张实拍语料实测：解出 16 张、16/16 与 GT 字节级一致、零错配。
@Suite("财政 QR 总额解析")
struct FiscalQRTests {

    @Test("标准葡萄牙载荷")
    func portuguesePayload() {
        let payload = "A:509445535*B:999999990*C:PT*D:FS*E:N*F:20210215*G:FS 1234/56789*H:0*I1:PT*I7:12.20*I8:2.81*N:2.81*O:15.01*Q:abcd*R:9999"
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: "\(payload)") == 15.01)
    }

    @Test("没有 O 字段 / 非财政 QR 返回 nil", arguments: [
        "https://example.com/receipt/123",        // 普通网址 QR
        "A:509445535*B:999999990*N:2.81",         // 缺 O
        "OTHER:15.01",                             // O 打头但不是 O: 字段
    ])
    func nonFiscalPayloads(payload: String) {
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: payload) == nil)
    }

    /// 机器值刻意**不走** parseMoney：财政格式恒为点号小数，
    /// `O:1.234` 是 1.234 欧（异常值），不是 1234 —— 千分位启发式是为 OCR 文本设的。
    @Test("零值与负值拒绝")
    func zeroRejected() {
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: "A:1*O:0*B:2") == nil)
        #expect(ReceiptOCR.fiscalQRGrossTotal(payload: "A:1*O:-5.00*B:2") == nil)
    }

    // MARK: 铁证（isIronclad）—— 排序、合并、措辞

    /// 葡萄牙小票的真实形状：`TOTAL` 印在**底部**，而 OCR 把它读错了（15.01 → 75.01）。
    ///
    /// ⚠️ 老 fixture 把 `TOTAL` 放在第 0 行，行位分正好是 0 —— QR（3.00）和
    /// 读错的 TOTAL（3.00）打平，`prefix(2).contains` 这种断言就永远绿。
    /// 把 TOTAL 挪到第 9 行，读错的值立刻以 3.09 : 3.00 反超，这条测试才真的钉得住。
    private static let misreadTotal = """
    PADARIA CENTRAL
    RUA DO OURO
    LISBOA
    FATURA SIMPLIFICADA
    PAO DE DEUS\t1.20
    CAFE\t0.80
    SUMOL\t1.50
    AGUA\t0.60
    PASTEL DE NATA\t1.10
    TOTAL\t75.01
    IVA INCLUIDO\t2.81
    """

    /// 同一张票，OCR 这次读对了 —— 铁证和主读是同一个数。
    private static let correctTotal = """
    PADARIA CENTRAL
    RUA DO OURO
    LISBOA
    FATURA SIMPLIFICADA
    PAO DE DEUS\t1.20
    CAFE\t0.80
    SUMOL\t1.50
    AGUA\t0.60
    PASTEL DE NATA\t1.10
    TOTAL\t15.01
    IVA INCLUIDO\t2.81
    """

    private func draft(_ amount: Double) -> TransactionDraft {
        TransactionDraft(amount: amount, currency: "EUR",
                         merchant: "Padaria Central", categoryName: "餐饮")
    }

    /// 铁证必须排**第一**，不是「进前二就行」：QR 解出来的是字节级正确的答案，
    /// 而它要赢的对手恰恰是「带 TOTAL 标签但被 OCR 读错」的那一行。
    @Test("铁证压过任何带 TOTAL 标签的 OCR 行")
    func ironcladOutranksMisreadTotal() {
        let mentions = DraftAudit.merging(
            ironcladTotal: 15.01, into: DraftAudit.moneyMentions(in: Self.misreadTotal))
        let values = DraftAudit.amountCandidates(mentions: mentions, current: 0)
            .dropFirst().map(\.value)
        #expect(values.first == "15.01", "铁证要排第一，读错的 75.01 不许反超")
        #expect(values.contains("75.01"), "读错的总额仍留在候选里（用户有权改回去）")
    }

    /// OCR 读对时，铁证和主读**本来就是同一条**。拆成两条会让同一个金额占两格候选，
    /// 还会让 `betterLabelledTotal` 挑中那条没打铁证标记的。
    @Test("铁证与主读同值时就地合并，不多出一条")
    func ironcladMergesIntoPrimary() {
        let primary = DraftAudit.moneyMentions(in: Self.correctTotal)
        let merged = DraftAudit.merging(ironcladTotal: 15.01, into: primary)
        #expect(merged.count == primary.count, "读对时不该凭空多出一条 mention")
        #expect(merged.contains { abs($0.value - 15.01) < 0.005 && $0.isIronclad && $0.isTotalish })
        let values = DraftAudit.amountCandidates(mentions: merged, current: 0)
            .dropFirst().map(\.value)
        #expect(values.filter { $0 == "15.01" }.count == 1, "同一个金额不许占两格")
        #expect(values.first == "15.01")
    }

    /// 主读没读出总额、补读把它捞回来、QR 又确认了它 —— 这是最需要铁证排第一的一张票。
    /// 两级制会把补读值压到主读之后，`amountCandidates` 只留 4 格，实测**正确答案直接掉出候选**
    /// （不摘 isAuxiliary 时候选是 ["75.01", "1.10", "0.60"]，15.01 一个位置都没有）。
    @Test("补读级的铁证要被提出两级制，不许掉出候选")
    func ironcladOnAuxiliaryTierIsPromoted() {
        let primary = DraftAudit.moneyMentions(in: Self.misreadTotal)
        let aux = DraftAudit.auxiliaryMentions(primary: primary, auxTexts: ["TOTAL\t15.01"])
        #expect(aux.first?.isAuxiliary == true, "前提：这条值只在补读通道里")
        let merged = DraftAudit.merging(ironcladTotal: 15.01, into: primary + aux)
        #expect(merged.contains { abs($0.value - 15.01) < 0.005 && $0.isIronclad && !$0.isAuxiliary })
        let values = DraftAudit.amountCandidates(mentions: merged, current: 0)
            .dropFirst().map(\.value)
        #expect(values.first == "15.01")
    }

    /// 疑点文案：铁证不是纸上的某一行，别请用户去票面上找一行叫「QR」的。
    /// 反面同时钉住老 bug —— 不给铁证时，audit 拿着**读错的** 75.01 去劝用户改。
    @Test("疑点文案走财政 QR 专用措辞，且报的是铁证的值")
    func ironcladSuspicionWording() {
        let withQR = DraftAudit.audit(draft: draft(1.20), ocrText: Self.misreadTotal,
                                      ironcladTotal: 15.01)
        #expect(withQR.suspicion(.amount)?.reasonZH == "小票上的财政 QR 码里是 15.01")
        #expect(withQR.suspicion(.amount)?.reasonEN
                == "The receipt’s fiscal QR code says 15.01")

        let withoutQR = DraftAudit.audit(draft: draft(1.20), ocrText: Self.misreadTotal)
        #expect(withoutQR.suspicion(.amount)?.reasonZH == "小票上「TOTAL」那行是 75.01")
    }

    /// 候选上的证据词同理：裸 "QR" 会在卡片上渲染成「QR 15.01」。
    @Test("候选证据词是「财政 QR」而不是裸标签")
    func ironcladCandidateEvidence() {
        let mentions = DraftAudit.merging(
            ironcladTotal: 15.01, into: DraftAudit.moneyMentions(in: Self.misreadTotal))
        let top = DraftAudit.amountCandidates(mentions: mentions, current: 0).dropFirst().first
        #expect(top?.value == "15.01")
        #expect(top?.evidenceZH == "财政 QR")
        #expect(top?.evidenceEN == "fiscal QR")
    }

    /// ⚠️ 这一档**本来就是对的**，改动别弄坏：AI 恰好选中铁证值时全场安静 ——
    /// 既不该报「这个金额在原文里找不到」（OCR 确实没读出来，但铁证给它接了地），
    /// 也不该拿读错的 75.01 去劝用户改。
    @Test("AI 选中铁证值时一条疑点都不报")
    func ironcladChosenStaysQuiet() {
        let audit = DraftAudit.audit(draft: draft(15.01), ocrText: Self.misreadTotal,
                                     ironcladTotal: 15.01)
        #expect(audit.suspicion(.amount) == nil)
    }

    /// 没有铁证的老调用点必须逐字节不变（`isIronclad` 默认 false、`ironcladTotal` 默认 nil）。
    @Test("不传铁证时候选与老行为一致")
    func withoutIroncladNothingChanges() {
        let mentions = DraftAudit.moneyMentions(in: Self.misreadTotal)
        let values = DraftAudit.amountCandidates(mentions: mentions, current: 0)
            .dropFirst().map(\.value)
        #expect(values.first == "75.01", "没有铁证时，带 TOTAL 标签的那行照旧排第一")
    }
}

// MARK: - 诊断面包屑的作用域静音（2026-08-11）
//
// 相册补账（`PhotoBackfillPipeline`）内部会调到 `ReceiptOCR`，而它会写 ②a/①b 几条 step。
// `LedgerDiagnostics.step` 只看「有没有最近一次记录」、**不看它收没收场** —— 于是补账的
// 日志被追加进快捷指令上一条已经收场的记录里：实测跑一次快捷指令（6 步、收场「已保存」）
// 之后连做 3 次补账，steps 变 15 条、outcome 还写着「已保存」、startedAt 一秒没动。
// 那块面板是真机上唯一的取证手段，它说谎的代价是下一次线上问题查不动。
//
// 修法是**作用域静音**，不是「已收场就不再追加」的全局护栏 —— 后者会踩雷：
// `DraftEditIntents` 的 ④a/④e 两条**刻意**排在 finish 之后，是「快捷指令宿主到底有没有
// 调 perform」唯一的取证手段（PROJECT.md §0 那整段卡片调查靠的就是它们）。两面各钉一条。

@Suite("诊断面包屑：作用域静音", .serialized)
struct LedgerDiagnosticsMutingTests {

    /// ⚠️ 面包屑真的写 UserDefaults。这几条测试跑完把它恢复原状，别污染同一台模拟器上
    /// 别的运行。key 名照抄 `LedgerDiagnostics`（那边是 private）—— 它本来就是跨文件契约，
    /// `TransactionListView` 那边是 `@AppStorage("ledgerFlowEverRan")`，一字不差。
    private static let recordKey = "lastLedgerRun"
    private static let everRanKey = "ledgerFlowEverRan"

    private func onCleanSlate(_ body: () -> Void) {
        let savedRecord = UserDefaults.standard.data(forKey: Self.recordKey)
        let savedEverRan = UserDefaults.standard.object(forKey: Self.everRanKey)
        defer {
            if let savedRecord { UserDefaults.standard.set(savedRecord, forKey: Self.recordKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.recordKey) }
            if let savedEverRan { UserDefaults.standard.set(savedEverRan, forKey: Self.everRanKey) }
            else { UserDefaults.standard.removeObject(forKey: Self.everRanKey) }
        }
        LedgerDiagnostics.clear()
        UserDefaults.standard.removeObject(forKey: Self.everRanKey)
        body()
    }

    @Test("静音作用域里 step / finish 一个字都不写")
    func mutedScopeWritesNothing() {
        onCleanSlate {
            LedgerDiagnostics.begin()
            LedgerDiagnostics.step("③ AI 提取成功")
            LedgerDiagnostics.finish("已保存")
            let before = LedgerDiagnostics.last!

            // 相册补账走的就是这个作用域（`PhotoBackfillPipeline.run` 把整条管线包进去）。
            LedgerDiagnostics.$isMuted.withValue(true) {
                LedgerDiagnostics.step("②a 字形改写 ×3")
                LedgerDiagnostics.step("①b 财政 QR 命中（金额铁证）")
                LedgerDiagnostics.finish("相册补账不该写这一条")
            }

            let after = LedgerDiagnostics.last!
            #expect(after.steps == before.steps, "已经收场的那条记录不许再长出新步骤")
            #expect(after.outcome == before.outcome)
            #expect(after.startedAt == before.startedAt)
        }
    }

    /// ⚠️ 反面：`finish` **之后**的取证 step 必须照旧落地，加护栏的诱惑到此为止。
    @Test("finish 之后的取证 step 照旧落地")
    func stepsAfterFinishStillLand() {
        onCleanSlate {
            LedgerDiagnostics.begin()
            LedgerDiagnostics.finish("已保存")
            LedgerDiagnostics.step("④a 卡片 perform 被调用了")
            LedgerDiagnostics.step("④e 卡片重画成「已保存」")
            let steps = LedgerDiagnostics.last?.steps ?? []
            #expect(steps.contains("④a 卡片 perform 被调用了"))
            #expect(steps.contains("④e 卡片重画成「已保存」"))
        }
    }

    /// 「这台设备跑过一次记账链路」只由 `begin` 点亮 —— 而相册补账全程静音、不调 begin。
    /// 它要是被补账点亮，首屏那块「去把快捷指令配好」的指路牌就永久消失了。
    @Test("只有 begin 点亮「跑过一次」")
    func onlyBeginMarksEverRan() {
        onCleanSlate {
            #expect(UserDefaults.standard.bool(forKey: Self.everRanKey) == false)
            LedgerDiagnostics.$isMuted.withValue(true) {
                LedgerDiagnostics.step("②a 字形改写 ×3")
            }
            #expect(UserDefaults.standard.bool(forKey: Self.everRanKey) == false,
                    "相册补账不该把首屏指路牌永久关掉")
            LedgerDiagnostics.begin()
            #expect(UserDefaults.standard.bool(forKey: Self.everRanKey))
        }
    }
}

// MARK: - 上标还原档的确认框形态（2026-08-11）
//
// 触发前提很窄但完全可达：**上标便士被还原** + 整页只有一个金额 mention。
// 此时 `DraftAudit` 会给金额挂一条 0.6 的疑点（还原方向猜反就是 100 倍错，必须让人扫一眼），
// 而 `amountCandidates` 又无条件把当前值排在第 1 位 —— 于是金额那格「有疑点、有候选、
// 权重还是全场最高（1.00）」，可它一个**能点**的候选都没有。
//
// 两个后果各钉一条：
//   ① 出题闸门比空不比值 → 金额永远赢走出题权，别的格子（分类）一键修正被饿死；
//   ② 保存按钮不分来源，对着一个**页面上真的印着**的金额说「未在页面上找到这个数」，
//      还涂红 —— 同一屏上两句话互相矛盾。

@Suite("上标还原档：出题闸门与保存按钮")
@MainActor
struct RestoredAmountConfirmShapeTests {

    /// 单金额付款完成页 + 上标便士：Vision 把 `£42²⁸` 读成 `£4228`，还原成 42.28。
    /// （真实 Amazon 购物车有两个金额，正好躲开这个形态 —— 所以它一直没被发现。）
    private static let singleAmountSuperscript = """
    Tesco
    Order Total\t£4228
    """

    private func superscriptAudit(rule: String, ai: String) -> (TransactionDraft, DraftAudit) {
        let (text, restored) = DraftAudit.normalizeSuperscriptPrices(Self.singleAmountSuperscript)
        #expect(restored, "前提：这一页必须真的触发上标还原")
        // 规则优先（§0.8 ⑤）：草稿分类已被换成规则值，AI 的原值降级为候选。
        let draft = TransactionDraft(amount: 42.28, currency: "GBP",
                                     merchant: "Tesco", categoryName: rule)
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: [rule, ai],
                                     ruleSuggestion: rule, aiCategory: ai,
                                     aiDateRaw: "none", superscriptRestored: restored,
                                     homeCurrency: "GBP")
        return (draft, audit)
    }

    @Test("金额没有可点候选时不许霸占出题权 —— 否则分类的一键修正被饿死")
    func fieldWithNoActionableCandidateDoesNotStarveTheOthers() {
        let (draft, audit) = superscriptAudit(rule: "交通", ai: "日用")
        // 会话最多留 3 份，用完必须关 —— 漏关会把别的测试的会话挤掉。
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }
        let session = DraftEditStore.shared.session(token)!

        // 前提复现：金额亮点、候选表非空、但里面只有「当前」那一条。
        #expect(session.audit.isFlagged(.amount))
        #expect(session.audit.candidates(.amount).map(\.value) == ["42.28"])
        #expect(session.audit.isFlagged(.category))

        // 出题权必须落到真有候选可点的分类上（旧闸门比空不比值，落在金额上、
        // 于是第一轮一个可点的修正项都没有，循环当场停住）。
        #expect(SmartLedgerImageIntent.fieldToOffer(session) == .category)
        let firstFix = session.audit.candidates(.category).first { $0.value != "交通" }
        #expect(firstFix?.value == "日用")
        #expect(firstFix?.evidenceZH == "AI 建议")
    }

    @Test("还原出来的金额：警告说的是「还原」不是「找不到」，且不涂红")
    func restoredAmountSaysWhatItIsAndStaysDefault() {
        // 分类无分歧 → 全场只剩金额这一条疑点，正是「这一屏只有这一句警告」的形态。
        let (_, audit) = superscriptAudit(rule: "交通", ai: "交通")
        let stuck = audit.suspicion(.amount)
        #expect(stuck?.kind == .amountRestored)

        // ⭐ 2026-08-17：括号从句已从按钮搬进对话正文（实测一行只放得下 ≈347pt，
        //   而带括号的那两句在六种语言里是 344.9–685.3pt）。按钮只剩「仍然保存 …」，
        //   措辞的正确性改由**疑点本身**承担 —— 它才是被印出来的那句话。
        let zh = SmartLedgerImageIntent.saveAppearance(
            amountText: "GBP 42.28", stuck: stuck, hasOffer: false, lang: "zh-Hans")
        #expect(zh.title == "仍然保存 GBP 42.28")
        // 涂红只留给「真的找不到」那一档：这笔账随时能在 App 里改或删，不是破坏性操作。
        #expect(zh.destructive == false)

        // 警告一个字都不许丢：这个数**就印在页面上**（接地校验过了），
        // 所以说的必须是「还原」，⛔ 不许是「未在页面上找到这个数」。
        #expect(stuck?.reason("zh-Hans").contains("还原出来的") == true)
        #expect(stuck?.reason("zh-Hans").contains("找不到") == false)
        #expect(stuck?.reason("en").contains("reconstructed") == true)

        let en = SmartLedgerImageIntent.saveAppearance(
            amountText: "GBP 42.28", stuck: stuck, hasOffer: false, lang: "en")
        #expect(en.title == "Save GBP 42.28 anyway")
    }

    @Test("原文里真的找不到的金额：措辞与红色一个都不能少")
    func ungroundedAmountKeepsTheWarningAndTheRedButton() {
        // 全诱饵页：AI 报的 77.02 在原文里根本不存在，其余 mention 全是找零/现金。
        let text = """
        SUPERFOOD PLAZA
        Change\t2.98
        Cash\t10.00
        """
        let draft = TransactionDraft(amount: 77.02, currency: "EUR",
                                     merchant: "PLAZA", categoryName: "餐饮")
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: ["餐饮"], ruleSuggestion: "餐饮",
                                     aiDateRaw: "none", homeCurrency: "GBP")
        let stuck = audit.suspicion(.amount)
        #expect(stuck?.kind == .amountNotGrounded)
        #expect(audit.candidates(.amount).map(\.value) == ["77.02"])   // 诱饵不进候选 → 真的 stuck

        let zh = SmartLedgerImageIntent.saveAppearance(
            amountText: "EUR 77.02", stuck: stuck, hasOffer: false, lang: "zh-Hans")
        #expect(zh.title == "仍然保存 EUR 77.02")
        #expect(zh.destructive, "这一档才是默认动作可能真的错的那一档")

        let en = SmartLedgerImageIntent.saveAppearance(
            amountText: "EUR 77.02", stuck: stuck, hasOffer: false, lang: "en")
        #expect(en.title == "Save EUR 77.02 anyway")
        #expect(en.destructive)

        // 措辞（搬进对话正文之后）：这一档说的必须是「原文里找不到」。
        #expect(stuck?.reason("zh-Hans").contains("在原文里找不到") == true)
        #expect(stuck?.reason("en").contains("doesn't appear") == true)   // L() 英文直引号
    }

    /// ⭐ 搬家之后的**接线验证**：那句警告真的会出现在对话正文里，而且**只出现一次**。
    ///
    /// 两个方向都要钉 —— 少一句 = 用户看不到警告；多一句 = 同一屏上说两遍。
    @Test("金额警告搬进对话正文：首行说别的格子时补一行，首行本来就在说金额时不重复")
    @MainActor
    func amountWarningLandsInTheDialogExactlyOnce() {
        // ① 首行说的就是金额（全场只有这一条疑点）→ 不补。
        let (draft, audit) = superscriptAudit(rule: "交通", ai: "交通")
        let solo = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(solo) }
        let s1 = DraftEditStore.shared.session(solo)!
        let m1 = ConfirmChoiceMenu.build(s1, round: 1, maxRounds: 4, lang: "zh-Hans")
        #expect(m1.amountNote == nil)
        let d1 = SmartLedgerImageIntent.dialogPrefix(s1, roundsExhausted: false,
                                                     amountNote: m1.amountNote, lang: "zh-Hans")
        #expect(d1?.components(separatedBy: "还原出来的").count == 2, "说且只说一遍：\(d1 ?? "nil")")

        // ② AI 整条失败 → 首行整个被那句失败原因占掉，金额那句必须自己补一行。
        let failed = DraftEditStore.shared.open(draft: draft, audit: audit,
                                                aiFailure: .modelNotReady)
        defer { DraftEditStore.shared.close(failed) }
        let s2 = DraftEditStore.shared.session(failed)!
        let m2 = ConfirmChoiceMenu.build(s2, round: 1, maxRounds: 4, lang: "zh-Hans")
        #expect(m2.amountNote?.kind == .amountRestored)
        let d2 = SmartLedgerImageIntent.dialogPrefix(s2, roundsExhausted: false,
                                                     amountNote: m2.amountNote, lang: "zh-Hans")
        #expect(d2?.contains("还原出来的") == true, "警告不许消失：\(d2 ?? "nil")")
        #expect(d2?.components(separatedBy: "还原出来的").count == 2, "仍然只说一遍：\(d2 ?? "nil")")
    }

    @Test("没有金额疑点时逐字不变：Tier 0 仍是「保存 …」，有别的疑点才「仍然保存 …」")
    func noAmountSuspicionKeepsTheOldWording() {
        let tier0 = SmartLedgerImageIntent.saveAppearance(
            amountText: "GBP 4.50", stuck: nil, hasOffer: false, lang: "zh-Hans")
        #expect(tier0.title == "保存 GBP 4.50")
        #expect(tier0.destructive == false)

        let withOffer = SmartLedgerImageIntent.saveAppearance(
            amountText: "GBP 4.50", stuck: nil, hasOffer: true, lang: "zh-Hans")
        #expect(withOffer.title == "仍然保存 GBP 4.50")
        #expect(withOffer.destructive == false)
    }
}

// MARK: - R-AI 批二：币种判据的边界与大小写（2026-08-24）
//
// 四条独立的账，共同点是「判据认得的形态 ≠ 小票上真的印出来的形态」：
//   · `CHF` 是两张符号表里唯一的全 ASCII 字母记号，`contains` 无边界 → 德语商品行假阳；
//   · `decimalStyleVote` 的右界只拒数字 → 点号日期/百分比替 dot 投票 → 护城河塌；
//   · `ambiguousFallbacks` 只登记小写 `zł`/`Kč` → 全大写的波兰/捷克小票零铁证；
//   · `isKnownCurrencyCode` 直问 `isISOCurrency` → ISO 保留段（XXX/XAU/XDR…）被当真币。
// 每条都配**方向相反**的一对读者：修好的那半 + 绝不许被顺手改坏的那半。

@Suite("币种记号的词边界：CHF 只在独立出现时算证据")
struct CurrencyMarkWordBoundaryTests {

    @Test("德语商品行里的大写子串 CHF 不再是瑞郎铁证")
    func germanUppercaseWordsNoLongerVoteSwissFranc() {
        // 全是德语日常词，OCR 出来就是全大写；从前每一个都判出 CHF 且 certain = true。
        for word in ["NACHFÜLLPACK", "FISCHFILET", "DURCHFAHRT", "BEACHFRONT",
                     "BUCHFÜHRUNG", "HOCHFREQUENZ", "NACHFOLGER", "KIRSCHFEST"] {
            #expect(DraftAudit.currencyFromSymbols(in: word).isEmpty, "\(word) 不该投出币种票")
        }
    }

    @Test("⚠️ 反向读者：CHF 的真形态一个都不许掉")
    func genuineSwissFrancFormsStillCount() {
        // 三字母码几乎总带分隔符（空格/制表符/数字/括号），词边界对它们全部放行。
        for text in ["TOTAL CHF 24.50", "24.50 CHF", "CHF24.50", "CHF 1'234.50",
                     "45.00 CHF", "TOTAL\tCHF 24.50", "Total: CHF12.50", "(CHF)"] {
            #expect(DraftAudit.currencyFromSymbols(in: text) == ["CHF"], "\(text) 必须仍是瑞郎")
        }
        let decided = DraftAudit.decideCurrency(ocrText: "MIGROS\nTOTAL\tCHF 24.50",
                                                aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(decided.code == "CHF")
        #expect(decided.certain)
    }

    @Test("⛔ 边界只加在字母端：$ / £ 的丢空格形态一寸不动")
    func nonLetterMarksKeepPlainContains() {
        // PROJECT.md 里还挂着「`$` 改成边界感知会伤 `TOTAL$50.00`」那条未裁定的账 ——
        // 这条测试就是那条账的护栏：本次改动**没有**碰它。
        #expect(DraftAudit.currencyFromSymbols(in: "TOTAL$50.00") == ["USD"])
        #expect(DraftAudit.currencyFromSymbols(in: "VAT£2.50") == ["GBP"])
        #expect(DraftAudit.currencyFromSymbols(in: "HK$711.50") == ["HKD"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total A$20") == ["AUD"])
    }

    @Test("端到端：德语小票不再把页上印着的 EUR 改写成 CHF")
    func germanReceiptKeepsItsEuro() {
        let de = "EDEKA MARKT\nNACHFÜLLPACK SPÜLI\t2,49\nBROT\t1,99\nSUMME EUR\t4,48\nDatum 30.03.2019"
        #expect(DraftAudit.currencyFromSymbols(in: de).isEmpty)
        let decided = DraftAudit.decideCurrency(ocrText: de, aiCurrency: "EUR", homeCurrency: "GBP")
        #expect(decided.code == "EUR")     // 模型答对了，后处理不再把它压掉
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 4.48, currency: "EUR",
                                    merchant: "EDEKA MARKT", categoryName: "餐饮"),
            ocrText: de, homeCurrency: "GBP", recentCurrencies: ["GBP"], aiCurrency: "EUR")
        #expect(audit.candidates(.currency).contains { $0.value == "EUR" })
        #expect(!audit.candidates(.currency).contains { $0.value == "CHF" })
    }
}

@Suite("decimal 家族：点号日期与百分比不许替 dot 投票")
struct DecimalStyleVotePollutionTests {

    @Test("欧陆点号日期/百分比不再毒死逗号小数的 EUR 票")
    func continentalDatesAndPercentsNoLongerAbstain() {
        // 这四种形态从前各自贡献一张 dot 票，与真金额的 comma 票撞成「混用」→ nil。
        #expect(DraftAudit.decimalStyleVote(in: "Datum 30.03.2019\nSUMME\t18,74") == "EUR")
        #expect(DraftAudit.decimalStyleVote(in: "Datum 30.03.19\nSUMME\t18,74") == "EUR")
        #expect(DraftAudit.decimalStyleVote(in: "Battery 100.00%\nTOTAL\t22,71") == "EUR")
        #expect(DraftAudit.decimalStyleVote(in: "IVA 19.00 %\nTOTAL\t22,71") == "EUR")
        // 符号紧邻那一支同样收紧了右界。
        #expect(DraftAudit.decimalStyleVote(in: "Datum 30.03.2019\nTOTAAL €14,21") == "EUR")
    }

    @Test("门槛三孪生：污染过的真 € 页仍然刹得住弹劾")
    func gateThreeSurvivesAPrintedDate() {
        // 与 `gateThreeIronSupportBlocksImpeachment` 同一份 fixture，只**多印一行**
        // 欧陆点号日期 —— 修之前这一行就足以把 EUR 的 0.5 护城河抽掉，
        // 判定从 (EUR, certain:true) 塌成 (GBP, certain:false)。
        let pollutedEuroOnUKDomain = """
        amazon.co.uk
        Besteldatum 30.03.2019
        Gift wrap\t€2,50
        TOTAAL\t€14,21
        amazon.co.uk
        """
        #expect(DraftAudit.decimalStyleVote(in: pollutedEuroOnUKDomain) == "EUR")
        let votes = DraftAudit.currencyCouncilVotes(ocrText: pollutedEuroOnUKDomain,
                                                    historyCurrency: "GBP")
        #expect(votes.contains { $0.family == .decimal && $0.code == "EUR" })
        #expect(DraftAudit.councilImpeachment(iron: "EUR", votes: votes) == nil)
        let decided = DraftAudit.decideCurrency(ocrText: pollutedEuroOnUKDomain, aiCurrency: "EUR",
                                                homeCurrency: "EUR", historyCurrency: "GBP")
        #expect(decided.code == "EUR")
        #expect(decided.certain)
    }

    @Test("⚠️ 方向相反的读者：英伦页的逗号日期同样不许抽掉 GBP 的票")
    func britishPageWithCommaDateStillVotesSterling() {
        // 对称面：`30,03,2019` 从前替 comma 投票，把英镑页的 dot 票撞没。
        #expect(DraftAudit.decimalStyleVote(in: "TESCO\nDate 30,03,2019\nTOTAL\t£50.00") == "GBP")
        // 基线一个都不许动。
        #expect(DraftAudit.decimalStyleVote(in: "SUMME\t18,74") == "EUR")
        #expect(DraftAudit.decimalStyleVote(in: "TOTAL 50.00") == "GBP")
        #expect(DraftAudit.decimalStyleVote(in: "TOTAAL\t€14,21") == "EUR")
        #expect(DraftAudit.decimalStyleVote(in: "TOTAL\t£50.00") == "GBP")
    }

    @Test("如实记账：形状与金额同构的点号 token 仍会致弃权（失败方向是弃权，不是投错）")
    func amountShapedDotTokensStillAbstain() {
        // 点号时间 / 收银台号在正则层面与真金额完全同构，修不掉 —— 注释里写了这一条，
        // 这里把它钉住，免得下一轮有人以为已经修好而放松右界。
        #expect(DraftAudit.decimalStyleVote(in: "Ora 14.35\nTOTALE\t61,00") == nil)
        #expect(DraftAudit.decimalStyleVote(in: "Kasse 03.02\nSUMME\t18,74") == nil)
    }
}

@Suite("波兰/捷克小票：记号的大小写形必须成对")
struct CurrencyMarkCaseFormTests {

    @Test("zł / Zł / ZŁ / Kč / KČ 五形给出同一个 (code, certain)")
    func caseVariantsAgreeOnTheirIron() {
        for text in ["RAZEM 45,00 zł", "RAZEM 45,00 Zł", "RAZEM 45,00 ZŁ"] {
            #expect(DraftAudit.currencyFromSymbols(in: text) == ["PLN"], "\(text)")
            let d = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "GBP", homeCurrency: "GBP")
            #expect(d.code == "PLN" && d.certain, "\(text) → \(d)")
        }
        for text in ["CELKEM 250,00 Kč", "CELKEM 250,00 KČ"] {
            #expect(DraftAudit.currencyFromSymbols(in: text) == ["CZK"], "\(text)")
            let d = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "GBP", homeCurrency: "GBP")
            #expect(d.code == "CZK" && d.certain, "\(text) → \(d)")
        }
    }

    @Test("整页波兰财政小票（全大写版式）拿回币种铁证")
    func polishFiscalReceiptRegainsItsIron() {
        // 纸质小票没有域名 ⇒ H4b/H4c 都不成立，从前这一页是「静默记成本币、零疑点、
        // 候选池里连 PLN 都没有」。
        let pl = "PARAGON FISKALNY\nSKLEP ABC\nCHLEB\t3,50\nSUMA PLN\t45,00 ZŁ"
        let decided = DraftAudit.decideCurrency(ocrText: pl, aiCurrency: "GBP", homeCurrency: "GBP")
        #expect(decided.code == "PLN")
        #expect(decided.certain)
    }

    @Test("捷克整数付款页：正确总额必须进得了金额池")
    func czechIntegerPaymentPageKeepsItsTotal() {
        // `Částka` 不在 totalKeywords、金额又是整数（废除哈莱士后的常态）——
        // `Kč` 不在噪音闸门名单时，`moneyMentions` 是**空的**：anyOf 约束静默关掉、
        // 确认卡一个可点候选都没有。这条是 `lineLooksMonetary` 补表的真正判据。
        #expect(DraftAudit.moneyMentions(in: "Platba dokončena\nČástka\t250 Kč")
                    .contains { $0.value == 250 })
        #expect(DraftAudit.moneyMentions(in: "Platba dokončena\nČÁSTKA\t250 KČ")
                    .contains { $0.value == 250 })
    }

    @Test("⛔ 撞形护栏：捷克/波兰的普通词不许把噪音闸门顶开")
    func diacriticMarksDoNotCollideWithOrdinaryWords() {
        // 这条同时钉住「⛔ 不许把无变音符形 ZL / KC 加进表」：加了的话
        // KOZLOVICE / MUZLA 会被判成 PLN 且 certain = true。
        for line in ["Děkujeme za nákup", "Účtenka 12", "PŮJČKA 30", "Kozlovice 12",
                     "KOZLOVICE 3", "MUZLA 5", "BOTTLE 4", "CADBURY 2"] {
            #expect(!DraftAudit.lineLooksMonetary(line), "\(line) 不该被当成货币行")
            #expect(DraftAudit.currencyFromSymbols(in: line).isEmpty, "\(line) 不该投出币种票")
        }
    }
}

@Suite("币种有效性闸门：ISO 里有 ≠ 能给一笔账计价")
struct NonTransactableCurrencyCodeTests {

    @Test("ISO 保留段（无货币/测试/贵金属/记账单位）判为无效，并退回本币")
    func reservedISOSegmentsAreRejected() {
        // 模型的「我不知道」正好长成 XXX，而 currency 那一格没有 anyOf 约束。
        // ⚠️ XAD（阿拉伯记账第纳尔）：ICU 78（iOS 26.5 / 27.0 runtime）起被认作 ISO，
        //    这条在 27.0 上是它的读者（ICU 76 的 26.1 上 Foundation 本来就挡它，那里恒绿）。
        for code in ["XXX", "XTS", "XAU", "XAG", "XPT", "XPD",
                     "XDR", "XBA", "XBB", "XBC", "XBD", "XUA", "XSU", "XAD"] {
            #expect(!DraftAudit.isKnownCurrencyCode(code), "\(code) 不该被当成可计价币种")
            let decided = DraftAudit.decideCurrency(ocrText: "TOTAL 12.00",
                                                    aiCurrency: code, homeCurrency: "GBP")
            #expect(decided.code == "GBP", "\(code) 应退回本币，实得 \(decided.code)")
        }
        // 落到 draft 上时那条 1.0 疑点也要亮起来（从前连橙点都没有）。
        let audit = DraftAudit.audit(
            draft: TransactionDraft(amount: 12.00, currency: "XXX",
                                    merchant: "Shop", categoryName: "其他"),
            ocrText: "TOTAL 12.00", homeCurrency: "GBP", aiCurrency: "XXX")
        #expect(audit.suspicion(.currency)?.reasonZH.contains("不是有效的币种代码") == true)
    }

    @Test("⛔ 反向护栏：X 开头的真流通货币一个都不许被误伤")
    func realXPrefixedCurrenciesSurvive() {
        // 这条测试的存在就是为了让「顺手简化成 X 前缀规则」当场变红：
        // XCD 东加勒比元 / XOF 西非 CFA / XAF 中非 CFA / XPF CFP 法郎。
        for code in ["XCD", "XOF", "XAF", "XPF"] {
            #expect(DraftAudit.isKnownCurrencyCode(code), "\(code) 是真在流通的法定货币")
        }
        // ⚠️ XCG（加勒比盾，2025 年新启用）**不进上面那个无条件循环**：它认不认跟系统 ICU 走 ——
        //    ICU 76（iOS 26.1 / 26.2 runtime）没收它，`Locale.Currency("XCG").isISOCurrency == false`，
        //    被挡在 Foundation 那层、退回本币；ICU 78（iOS 26.5 / 27.0 runtime、macOS 27 宿主）收了，放行。
        //    单测门在 26.1 与 27.0 两种 runtime 上各跑一遍，所以只能按 runtime 分开钉：
        //    ① 相等式：**我们的否定表永远不挡它** —— 挡不挡只许是 Foundation 那一层的事（两种 runtime 都成立）；
        //    ② 收录了的系统上它必须真的放行（`#available` 那一支只在 26.5 起的 runtime 上执行）。
        //    ⛔ 别为它在否定表旁边开白名单：在没收录它的系统上 MoneyRounding / 折算链都不认它。
        #expect(DraftAudit.isKnownCurrencyCode("XCG") == Locale.Currency("XCG").isISOCurrency,
                "XCG 只许被 Foundation 那一层挡，否定表永远不挡")
        if #available(iOS 26.5, *) {
            #expect(DraftAudit.isKnownCurrencyCode("XCG"), "ICU 78 收录了 XCG，这里必须放行")
        }
        // 常规币种与本地缩写归一（AFL→AWG）照旧。
        for code in ["CHF", "GBP", "EUR", "PLN", "CZK", "JPY", "KWD"] {
            #expect(DraftAudit.isKnownCurrencyCode(code))
        }
        #expect(DraftAudit.isKnownCurrencyCode(DraftAudit.canonicalCurrency("AFL")))
        // 真脏码的兜底一寸不动。
        for code in ["ABC", "N/A", "NUL", "UNK", "", "ZZZ"] {
            #expect(!DraftAudit.isKnownCurrencyCode(code))
        }
    }
}

@Suite("AI 哨兵解码：merchant 的 \"none\" 折成空串")
struct AIMerchantSentinelTests {

    @Test("三个哨兵三个解码器：merchant 不再裸传字面串")
    func merchantSentinelFoldsToEmptyString() {
        for raw in ["none", "None", "NONE", "  none  ", "\tnone\n"] {
            #expect(TransactionDraft.parseAIMerchant(raw).isEmpty, "<\(raw)> 应折成空串")
        }
        // 真商户名只 trim，不改一个字。
        #expect(TransactionDraft.parseAIMerchant("EDEKA MARKT") == "EDEKA MARKT")
        #expect(TransactionDraft.parseAIMerchant(" Tesco ") == "Tesco")
        // 「none」是哨兵，「Nonesuch Cafe」是商户 —— 只吃整串相等的那一档。
        #expect(TransactionDraft.parseAIMerchant("Nonesuch Cafe") == "Nonesuch Cafe")
        #expect(TransactionDraft.parseAIMerchant("None the Wiser") == "None the Wiser")
    }

    @Test("折成空串之后，下游那两道既有的闸才接得住")
    func emptyMerchantIsTheShapeDownstreamAlreadyHandles() {
        // `isUnusableMerchant` 对空串照旧亮疑点（进而 blocksRuleLearning）——
        // 折成空串不会让「没认出商户」这件事变得静默。
        #expect(DraftAudit.isUnusableMerchant(TransactionDraft.parseAIMerchant("none")))
        #expect(!DraftAudit.isUnusableMerchant(TransactionDraft.parseAIMerchant("EDEKA MARKT")))
        // ⚠️ 字面串 "none" 恰恰过得了 `isUnusableMerchant`？不 —— 它也被判为不可用。
        // 当年它有 4 个字符、过得了 `TransactionManager.merchantCurrencyHistory` 那道**只挡空串**的闸，
        // 于是所有无商户名的小票共用一个币种历史桶；那道闸现在也是 `isUnusableMerchant`
        //（读者在 `MerchantCurrencyHistoryTests`），空串仍是全链路接得最稳的形态。
        #expect(DraftAudit.isUnusableMerchant("none"))
    }
}

// MARK: - prompt 代表词 ↔ 启发式总额表：两张刻意不同步的表之间的第一道闸门
//
// ⭐ **为什么这一节今天才出现**（2026-08-24，§7-82 的可修半边）：
//    `TransactionAIAnalyzer.totalLabelHints`（调优版 amount 描述里那句 `Prefer a line labelled:`
//    列的 **9 个**代表词）和 `DraftAudit.totalKeywords`（启发式一侧的全量表 **46 条**，
//    本机探针实测计数）是**刻意不同步**的两张表 —— prompt 里塞 46 个词会稀释注意力。
//    但两张表之间从前**零机检闸门**：`scripts/` 下的 `check-*.py` 没有一个提到这两张表里的
//    任何一张（2026-08-24 全量 grep 实测，零命中），本节落地之前 `totalKeywords` 在
//    `financeTests/` 里只在一句注释里出现过。于是「刻意不同步」这条不变量的唯一载体是
//    两侧的注释 —— 而注释会漂。这一节就是那道缺口上的第一块砖。
//
// ⛔ **本节不动 prompt 一个字**：prompt 输入形态的改动必须过全量评测台 ——
//    `TransactionAIAnalyzer.analyze` 里那段实测碑记着「只改 prompt 措辞 → 完全无效」，
//    §7-2 那批措辞变体同样是被评测否决的先例。
//    这里钉的只是**可机检的那半边**：
//      ① 单向子集 —— prompt 敢让模型去找的词，启发式一侧必须认得（**反向不要求**）；
//      ② 反向哨兵 —— 那 9 个词被增删改一个字，本节立刻变红。
//
// ⚠️ **归一化口径是读两侧实现定的，不是猜的**：启发式那一侧只做 `.uppercased()`
//    （`DraftAudit.moneyMentions` 里的 `upperLabel`），再拿 `totalKeywords` 做**子串包含** ——
//    所以大小写怎么印都认（下面按「原样 / 全小写 / 全大写」三形各跑一遍），
//    而**全角拉丁认不出**：`.uppercased()` 只把全角小写变成全角大写，
//    与表里的 ASCII 词永远不相等（本机探针实测：把这 9 个词逐个做半→全角变换后再喂进
//    `moneyMentions`，6 个拉丁代表词全部落空；3 个 CJK 代表词那次变换是恒等、判定不变）。
//    ⇒ 全角那一档**刻意不在断言里**：它是今天的边界，不是任何一条产品裁定。
//      真要收就给 `upperLabel` 加宽度折叠、届时再补断言，
//      ⛔ 别为了让它变绿往 `totalKeywords` 里塞全角词。

@Suite("prompt 的代表词必须落在启发式总额表的认识范围内")
struct PromptTotalLabelParityTests {

    /// prompt 那 9 个代表词的**逐字**副本 —— 这就是反向哨兵本体。
    /// ⛔ 它变红时先想清楚是哪一侧动了：改 prompt 要过全量评测台（§7-2 的四个变体是先例），
    ///    ⛔ 别顺手把这份副本改绿了事。
    private static let frozenHints = [
        "TOTAL", "TOTALE COMPLESSIVO", "SUMA PLN", "TOTAAL",
        "總計", "合计", "合計", "Amount Due", "Importo pagato",
    ]

    @Test("反向哨兵：prompt 的代表词表被增删改一个字，这里就红")
    func promptHintListIsFrozen() {
        let words = TransactionAIAnalyzer.totalLabelHints.components(separatedBy: " / ")
        #expect(words.count == 9)
        #expect(words == Self.frozenHints)
        // 常量必须真的还是 prompt 里那一串：分隔符是 ` / `，拼回去要逐字复原。
        #expect(Self.frozenHints.joined(separator: " / ") == TransactionAIAnalyzer.totalLabelHints)
    }

    @Test("单向子集：prompt 敢让模型去找的每个词，启发式一侧都必须认得")
    func everyPromptHintIsRecognisedByTheHeuristicTable() {
        // ⚠️ 这条护的是**静默失配**：prompt 让模型去找 `Importo pagato`，模型照做了，
        //    而启发式一侧要是不认这个标签，`totalLikelihood` 就少 +3 分 ——
        //    真总额掉出 `amountChoices` 的 20 条上限，anyOf 里连正确答案都没有。
        for word in TransactionAIAnalyzer.totalLabelHints.components(separatedBy: " / ") {
            // ① 表级：逐字照抄 `moneyMentions` 里那句判据（`upperLabel.contains(表项)`）。
            #expect(DraftAudit.totalKeywords.contains { word.uppercased().contains($0) },
                    "prompt 代表词 <\(word)> 不在 totalKeywords 的认识范围内")
            // ② 链路级：真跑一遍 `moneyMentions`，口径由实现自己说了算（别在测试里重造）。
            //    真实小票印的是 `Total` 不是 prompt 里的全大写形，所以三种大小写都要过。
            for form in [word, word.lowercased(), word.uppercased()] {
                let mentions = DraftAudit.moneyMentions(in: "\(form)\t12.34")
                let m = mentions.first { $0.value == 12.34 }
                #expect(m?.isTotalish == true, "<\(form)⇥12.34> 应被判成总额行")
                #expect(m?.isDecoy == false, "<\(form)⇥12.34> 不该被判成诱饵")
            }
        }
    }

    @Test("⛔ 反向不成立：46 : 9 的差额是刻意的，不是一张待同步的清单")
    func theHeuristicTableIsDeliberatelyWiderThanThePrompt() {
        // ⚠️ 这条变红**不一定是 bug** —— 往 `totalKeywords` 加词是允许的、也是历轮一直在做的事。
        //    改下面这个数字之前顺手做两件事：
        //      ① 核一眼 `TransactionAIAnalyzer.totalLabelHints` 的注释里那个「46 条」还对不对
        //         （那句注释是这两张表之间仅有的另一个不变量载体）；
        //      ② 新词只进启发式，⛔ 别顺手也塞进 prompt —— prompt 要挂评测台。
        #expect(DraftAudit.totalKeywords.count == 46, "启发式总额表条数变了，读一眼上面那段注释")
        // 欧陆补表与中文补词**一个都没进 prompt**，而且要继续不进去（挂评测台，§7-2 的先例）。
        for absent in ["SUMME", "YHTEENSÄ", "CELKEM", "RAZEM", "ÖSSZESEN", "實付"] {
            #expect(DraftAudit.totalKeywords.contains(absent), "<\(absent)> 应在启发式表里")
            #expect(!TransactionAIAnalyzer.totalLabelHints.contains(absent),
                    "<\(absent)> 进了 prompt —— 改 prompt 必须挂全量评测台一起量")
        }
    }
}

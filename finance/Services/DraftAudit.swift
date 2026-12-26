//
//  DraftAudit.swift
//  finance
//
//  确认前的「疑点审计 + 候选采集」。
//
//  为什么需要它：确认框以前只能「是 / 否」。AI 认错时用户只有两条路 ——
//  取消重来（这一笔白截），或者存下去再进 App 改（而错的分类规则那时已经学走了）。
//
//  但快捷指令的卡片里**不能打字**：全 SDK 只有 Button(intent:) / Toggle(isOn:intent:) /
//  accessibilityAction(intent:) 三个能回传的控件，不存在 TextField(_:intent:)。
//  （已对 iPhoneOS26.5.sdk 的 _AppIntents_SwiftUI.swiftinterface 穷举核实。）
//
//  所以这里把「编辑」转化成「挑选」：正确答案几乎总是已经印在那张截图上 ——
//  OPTIMIZATION.md §0.1~0.2 记录的三个真实翻车样本都是这样：
//    · 香港酒家：AI 抓了一道菜的 168.00，正确答案 711.5 就在同一张图的「總計」行；
//    · 荷兰 SAHAN：AI 把相邻两行的 14,21 / 14,21 粘成 142.21，14.21 在原文里；
//    · 阿鲁巴：AI 抓 OCR 坏值 77.02，正确的 7.02 在原文里出现了好几次。
//  把这些候选捞出来摆在错的那一格下面，用户点一下就对了。
//
//  ⚠️ 本文件刻意只依赖 Foundation + NaturalLanguage：不 import SwiftData / AppIntents /
//  FoundationModels。它是整条 AI 链路里**唯一能在 Mac 上离线全量单测**的一环
//  （见 financeTests/DraftAuditTests）。NaturalLanguage 是纯端侧、同步、无网络的系统框架，
//  Mac 上同样可用（§0.10 二期 script 信号家族用它做简繁裁决，2026-08-09 Mac 实测过），
//  不破坏这个承诺；真正被挡在门外的是那三个拖入设备/模型依赖的框架。
//

import Foundation
import NaturalLanguage

// MARK: - 字段

/// 草稿里可以被用户就地改的字段。rawValue 会作为 AppIntent 的 String 参数在卡片和 intent 之间传递。
enum DraftField: String, Codable, CaseIterable, Sendable {
    case amount, currency, merchant, category, date

    var systemImage: String {
        switch self {
        case .amount:   return "creditcard"
        case .currency: return "coloncurrencysign.circle"
        case .merchant: return "storefront"
        case .category: return "tag"
        case .date:     return "calendar"
        }
    }

    var labelZH: String {
        switch self {
        case .amount: return "金额"; case .currency: return "币种"; case .merchant: return "商户"
        case .category: return "店"; case .date: return "日期"
        }
    }

    var labelEN: String {
        switch self {
        case .amount: return "Amount"; case .currency: return "Currency"; case .merchant: return "Merchant"
        case .category: return "Shop"; case .date: return "Date"
        }
    }

    /// 当前语言下的字段名。**凡是要把字段名拼进一句话的地方都走这个**，
    /// 别再分别取 `labelZH` / `labelEN` —— `L()` 渲染 fr/de/es/pt 时，
    /// 模板里的 `%@` 是用**中文侧**的实参回填的，中文侧塞 `labelZH` 进去，
    /// 法国用户在快捷指令的确认对话框里读到的就是 `Changer 金额 en 12,34 €`。
    ///
    /// 五条标签（金额/币种/商户/分类/日期）在译文表里都是现成的
    /// （fr Montant/Devise/Commerçant/Catégorie/Date），走 `L(zh:en:)` 立刻六语言可用。
    func label(_ lang: String = AppLanguage.current) -> String {
        L(zh: labelZH, en: labelEN, lang)
    }
}

// MARK: - 还没定语言的文案

/// 疑点文案 / 候选证据的载体：把**模板**和**实参**分开留住，成句推迟到消费点。
///
/// 为什么不能像从前那样在构造点就拼成 `String`：`DraftAudit.audit()` 是纯静态分析，
/// 跑的时候**还不知道界面语言**（同一份 audit 会被中文表单和法文快捷指令先后读到）。
/// 而一旦拼成 String，`L()` 收到的就是「原文里印的是 CNY」这种成品串，
/// 而译文表里的 key 是**模板**「原文里印的是 %@」—— 查表永远落空，
/// fr/de/es/pt 一律回退英文。那 15 条带插值的疑点/证据曾因此在
/// `scripts/check-translations.py` 的 `DYNAMIC_PARKED` 里躺了一整轮。
///
/// 换成本类型之后**构造点一个字都不用改**：它是 `ExpressibleByStringInterpolation`，
/// `reasonZH: "原文里印的是 \(iso)"` 自动拆成 pattern（"原文里印的是 %@"）+ args。
///
/// 与 `LStr` 的区别只有一处，但那一处正是这次改动的要害：`LStr` 的实参是**已经
/// String 化**的（`args: [String]`），而这里的实参分两种，必须分开留 ——
///   · `.data`：与语言无关的值（币种代码、符号、金额、小票上印着的标签、分类名）。
///     原样填进任何语言的句子；**绝不拿它去查译文表** —— 那等于去翻译用户小票上印的字
///     （`DraftAudit` 里躺着 26 个 OCR 匹配词表：總計 / 小計 / 找零 / 現金 / 服務費…）。
///   · `.councilBasis`：议会依据（「页面域名和你的账本」）。它本身就是文案，
///     在构造点冻成中文的话，模板一进译文表就会被原样回填进法语句子里
///     （「Le symbole est €, mais 页面域名和你的账本 pointent vers GBP」）——
///     那正是本仓刚修过的那个 P0（译文模板 + 中文实参）的形状。所以只留住家族列表，
///     拼句子推迟到 `filled(_:)`，家族名和连接词各自现走一次 `L()`。
struct AuditText: Hashable, Sendable, ExpressibleByStringInterpolation {

    /// 插值位在模板里的写法 —— 与 `LStr` / 译文表 / 两个脚本同一个口径。
    static let placeholder = "%@"

    /// 句子里的一个插值位。
    enum Arg: Hashable, Sendable {
        /// 与语言无关，原样填。
        case data(String)
        /// 议会依据：`[tld, history]` 这样的家族列表，渲染时逐个 `L()` 再按语言连接。
        case councilBasis([DraftAudit.CurrencyCouncilVote.Family])

        /// 这个插值位在 `lang` 下的样子。
        func rendered(_ lang: String) -> String {
            switch self {
            case .data(let value):
                return value
            case .councilBasis(let families):
                return DraftAudit.councilBasisText(families, lang)
            }
        }
    }

    /// 插值位写成 `%@` 的模板。**中文侧的 pattern 就是译文表的 key。**
    let pattern: String
    /// 按出现顺序的插值位。
    let args: [Arg]

    init(stringLiteral value: String) {
        pattern = value
        args = []
    }

    init(stringInterpolation s: StringInterpolation) {
        pattern = s.pattern
        args = s.args
    }

    init(pattern: String, args: [Arg] = []) {
        self.pattern = pattern
        self.args = args
    }

    /// 一段**纯数据**（小票上印的标签之类）当成一整句证据用。
    ///
    /// 刻意做成「`%@` + 一个 .data」而不是「pattern = 那段数据」：后者会拿用户小票上
    /// 印的字去查译文表（票面写着「总计」时就真的会被翻译掉）。
    static func data(_ value: String) -> AuditText {
        AuditText(pattern: placeholder, args: [.data(value)])
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var pattern = ""
        var args: [Arg] = []

        init(literalCapacity: Int, interpolationCount: Int) {
            pattern.reserveCapacity(literalCapacity + interpolationCount * 2)
            args.reserveCapacity(interpolationCount)
        }

        mutating func appendLiteral(_ literal: String) { pattern += literal }

        /// 泛型一网打尽：Int / Double / String / 任何 CustomStringConvertible。
        /// 结果与从前那句普通字符串插值逐字一致（都是 `"\(value)"`）。
        mutating func appendInterpolation<T>(_ value: T) {
            pattern += AuditText.placeholder
            args.append(.data("\(value)"))
        }

        /// 议会依据走这一支（重载比泛型更特化，编译器优先选它）——
        /// 它是唯一**不能**在构造点 String 化的插值位。
        mutating func appendInterpolation(_ basis: DraftAudit.CouncilBasis) {
            pattern += AuditText.placeholder
            args.append(.councilBasis(basis.families))
        }
    }

    /// 把实参按 `lang` 渲染好，塞回**这一侧**的模板。
    /// 中文侧的 `filled("zh-Hans")` 就是从前那个 `reasonZH` 成品串，逐字节相同。
    func filled(_ lang: String) -> String {
        guard !args.isEmpty else { return pattern }
        return LStr(pattern: pattern, args: args.map { $0.rendered(lang) }).rendered(pattern)
    }

    /// 中/英一对模板 → 目标语言的成品句子。
    ///
    /// 分派本身完全交给 `L()`（zh → 中文模板、en → 英文成品、其余查表、
    /// **查不到一律回退英文**）—— 那条口径全仓只有一处实现，这里不复制一份。
    static func localized(zh: AuditText, en: AuditText, _ lang: String) -> String {
        // 整句话只有一个插值位、一个字面量都没有（议会依据独自成句：候选胶囊后面
        // 那半句「页面域名和你的账本」；小票标签同形）——「%@」不是译文表里的 key，
        // 查表必然落空、白白回退英文。这种形态下那个片段自己就是成品句子。
        if zh.pattern == placeholder, zh.args.count == 1 { return zh.args[0].rendered(lang) }
        return L(LStr(pattern: zh.pattern, args: zh.args.map { $0.rendered(lang) }),
                 en.filled("en"), lang)
    }
}

// MARK: - 候选 / 疑点

/// 一个可以一键选中的候选值。
struct DraftCandidate: Hashable, Sendable, Identifiable {
    /// 写回草稿用的原始值（金额是 "711.5"，日期是 "yyyy-MM-dd"，其余是字面量）。
    let value: String
    /// 胶囊上显示的文字。
    let display: String
    /// 为什么它是个候选：小票上它左边的标签（「總計」）、或者来源（「AI」「规则」「常用」）。
    /// 存的是**还没定语言的模板**（见 `AuditText`）—— 显示请走 `evidence(_:)`。
    let evidenceTextZH: AuditText?
    let evidenceTextEN: AuditText?

    /// 中文成品串（与从前那个存储属性逐字节相同）。测试与诊断读它。
    var evidenceZH: String? { evidenceTextZH?.filled("zh-Hans") }
    /// 英文成品串（同上）。
    var evidenceEN: String? { evidenceTextEN?.filled("en") }

    /// 当前语言下的证据。**要显示给用户的地方都走它**，别自己拿 `evidenceZH` 去
    /// `L(zh:en:)` —— 那样带插值的证据（「原文是 £42，没有便士」）永远查不到表。
    /// 中文侧缺席时直接给英文侧，与从前那两处消费点逐字同义。
    func evidence(_ lang: String = AppLanguage.current) -> String? {
        guard let zh = evidenceTextZH else { return evidenceEN }
        return AuditText.localized(zh: zh, en: evidenceTextEN ?? zh, lang)
    }

    var id: String { value + "|" + display }

    init(value: String, display: String,
         evidenceZH: AuditText? = nil, evidenceEN: AuditText? = nil) {
        self.value = value
        self.display = display
        self.evidenceTextZH = evidenceZH
        self.evidenceTextEN = evidenceEN
    }
}

/// 一格的可疑度。`score >= DraftAudit.flagThreshold` 才会在卡片上亮橙点。
struct FieldSuspicion: Sendable {
    /// 疑点的**稳定身份**：UI 层要按「为什么可疑」出不同的文案 / 样式时认它。
    ///
    /// ⚠️ 别拿 `score` 当那个判据。分数是这个文件内部的刻度（随语料评测调），
    /// 一旦别的文件写下 `score >= 1.0` 就等于把它变成跨文件契约 ——
    /// 以后调一次分，快捷指令里那颗保存按钮会静默地不再涂红，而且没有任何编译错误。
    /// 加新疑点时按来源新增一个 case，别复用近似的。
    enum Kind: String, Sendable {
        /// 没有特殊来源：调用方只按 reasonZH/reasonEN 显示即可。
        case generic
        /// 新的一句话记账分类只有模型建议，没有原话分类或商户规则依据。
        case noEvidence
        /// A1：AI 报的金额在 OCR 原文里**根本找不到**，多半是拼出来的。
        case amountNotGrounded
        /// 上标便士还原档：这个数**就印在页面上**，只是便士是我们从 `£4228` 还原的。
        case amountRestored
        /// A2：页面上存在一个「标签更像总额、而且更大」的数，AI 没选它。
        case amountBetterTotal
        /// §7-31：币种是 3 位小数族（BHD/KWD/OMR/…），票面那一串还有一个差 1000 倍的读法。
        case amountMinorUnits
    }

    let field: DraftField
    let score: Double
    /// 中/英两侧的**模板**（见 `AuditText`）。显示请走 `reason(_:)`。
    let reasonTextZH: AuditText
    let reasonTextEN: AuditText
    /// 默认 `.generic`（构造点的默认参数在下面那个 init 上）。
    let kind: Kind

    /// 中文成品句（与从前那个存储属性逐字节相同）。测试与诊断读它。
    var reasonZH: String { reasonTextZH.filled("zh-Hans") }
    /// 英文成品句（同上）。
    var reasonEN: String { reasonTextEN.filled("en") }

    /// 当前语言下的这句话。**凡是要显示给用户的地方都走它** —— 姿势与
    /// `DraftField.label(_:)` 一致；别自己拿 `reasonZH` 去 `L(zh:en:)`，
    /// 那样带插值的那 14 条永远查不到译文表（构造点已经把插值冻死了）。
    func reason(_ lang: String = AppLanguage.current) -> String {
        AuditText.localized(zh: reasonTextZH, en: reasonTextEN, lang)
    }

    /// 形参名保持 `reasonZH:` / `reasonEN:` —— 十几个构造点一个字都不用改，
    /// 变的只是类型（`String` → `AuditText`，字符串字面量自动转）。
    init(field: DraftField, score: Double,
         reasonZH: AuditText, reasonEN: AuditText, kind: Kind = .generic) {
        self.field = field
        self.score = score
        self.reasonTextZH = reasonZH
        self.reasonTextEN = reasonEN
        self.kind = kind
    }
}

// MARK: - 审计结果

struct DraftAudit: Sendable {

    /// 卡片形态。
    /// - zero：AI 全绿 —— 卡片和今天那张 dialog 一样朴素，2 次点击存完。
    /// - one：恰好一格可疑 —— 那一格的候选条**默认展开**，3 次点击存完。
    /// - two：商户是乱码 / 金额没有可用候选 / ≥3 格可疑 / AI 直接失败 —— 主推「在 App 里改」。
    enum Tier: Int, Sendable, Comparable {
        case zero = 0, one, two
        static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
    }

    /// 亮橙点的门槛。刻意偏敏感：误报的代价只是多展开一条候选条（不阻塞、不改值、
    /// 不增加 Tier 0 的点击数），漏报的代价是一笔错账。这个不对称是故意的。
    static let flagThreshold: Double = 0.5

    let suspicions: [FieldSuspicion]
    let candidates: [DraftField: [DraftCandidate]]
    let tier: Tier
    /// 默认展开哪一格（最多一格）。Tier 0 / Tier 2 下为 nil。
    let focus: DraftField?
    /// 商户名本身就不可信时禁止学规则 —— 拿乱码当规则 key 会永久污染规则表。
    let blocksRuleLearning: Bool

    /// 同样可疑时先修哪一格。见 `audit` 里 focus 的注释。
    static func fieldWeight(_ field: DraftField) -> Double {
        switch field {
        case .amount:   return 1.00
        case .currency: return 0.95
        case .merchant: return 0.90
        case .date:     return 0.85
        case .category: return 0.80
        }
    }

    func suspicion(_ field: DraftField) -> FieldSuspicion? {
        suspicions.first { $0.field == field }
    }

    func isFlagged(_ field: DraftField) -> Bool {
        (suspicion(field)?.score ?? 0) >= Self.flagThreshold
    }

    func candidates(_ field: DraftField) -> [DraftCandidate] {
        candidates[field] ?? []
    }

    // MARK: 入口

    /// - Parameters:
    ///   - draft: AI 产出的草稿（金额已是 Double、日期已 parse 过）。
    ///   - ocrText: `ReceiptOCR` 的版面重建文本。候选全部从这里捞 —— **不重新问 AI**。
    ///   - knownCategories: 数据库里已有的分类名（`TransactionManager.getAllCategoryNames()`）。
    ///   - ruleSuggestion: 规则表对这个商户的建议分类；没命中传 nil。
    ///   - aiCategory: AI **原本**给的分类。§0.8 ⑤ 规则优先对调之后，`draft.categoryName`
    ///     可能已被调用方换成了规则值 —— 这里带上 AI 的原值，让它以「AI 建议」的身份
    ///     降级进候选（用户点它 = 说规则错了 = upsert 覆盖，这是错规则唯一的自愈入口）。
    ///   - aiDateRaw: AI 原始的 date 字段（"yyyy-MM-dd" 或 "none"）。用来区分
    ///     「小票上没日期」和「日期没解析出来但原文里明明有」。
    ///   - aiFailed: AI 整个失败了（模型没就绪 / 护栏 / 超长）。此时草稿是空的，直接 Tier 2。
    ///   - superscriptRestored: 文本里的上标便士被 `normalizeSuperscriptPrices` 还原过。
    ///     还原是**推断**，所以必须让用户看一眼 —— 猜反了就是 100 倍的错。
    ///   - appleCurrencyVotes: Apple `DataDetector` 对同一段文本判出的币种票（§0.10 一期，
    ///     检测在调用方的 async 上下文里跑，见 `appleCurrencyVotes(in:)`）。
    ///     **`nil` ≠ `[]`**：`nil` = 没跑检测（老调用点，行为一字不变）；
    ///     `[]` = 跑了、全文零 money 匹配 —— 这是「符号被读成字母」触发器的必要条件。
    ///   - aiCurrency: AI **原本**给的币种（`decideCurrency` 改写默认值之前的原值，
    ///     §0.10 二期）。零符号升级的「零噪音红线」靠它：只有知道兜底本来会是什么，
    ///     才能判断议会到底改没改值 —— 结论 == 兜底时绝不亮新疑点。`nil` = 老调用点。
    ///   - historyCurrency: 商户币种记忆（多数决结果，§0.10 二期）。audit 用它重建
    ///     与 `decideCurrency` 完全相同的议会票箱来识别弹劾/类内裁决/升级的签名 ——
    ///     两边必须喂同一个值。
    ///   - glyphVote: 字形分类器候选档的票（§0.10 三期，`ReceiptOCR.Result.glyphVote`）。
    ///     与 historyCurrency 同款纪律：两边必须喂同一个值，`nil` = 没跑/弃权/老调用点。
    ///   - ironcladTotal: 不经过 OCR 的金额铁证（财政 QR，§0.13；只有照片入口有）。
    ///     交给 audit 而不是由调用方自己 append 一条 mention —— 合并语义见
    ///     `merging(ironcladTotal:into:)`。`nil` = 没有铁证/老调用点。
    static func audit(draft: TransactionDraft,
                      ocrText: String,
                      knownCategories: [String] = [],
                      ruleSuggestion: String? = nil,
                      aiCategory: String? = nil,
                      aiDateRaw: String? = nil,
                      aiFailed: Bool = false,
                      superscriptRestored: Bool = false,
                      homeCurrency: String? = nil,
                      recentCurrencies: [String] = [],
                      appleCurrencyVotes: [String]? = nil,
                      aiCurrency: String? = nil,
                      historyCurrency: String? = nil,
                      glyphVote: String? = nil,
                      auxiliaryMentions: [MoneyMention] = [],
                      ironcladTotal: Double? = nil) -> DraftAudit {

        // 补读 mention（§0.13，isAuxiliary 已标记）拼在主读之后：进接地校验和候选池，
        // 候选排序的两级制由 amountCandidates 保证。默认空数组 = 行为与引入前逐字节一致。
        var mentions = moneyMentions(in: ocrText) + auxiliaryMentions
        // 铁证（财政 QR）在这里并进来而不是由调用方追加：主读读对了就给那一条打标，
        // 读错了才多出一条 —— 理由见 `merging(ironcladTotal:into:)`。nil = 老行为不变。
        if let ironcladTotal {
            mentions = merging(ironcladTotal: ironcladTotal, into: mentions)
        }
        var suspicions: [FieldSuspicion] = []
        var candidates: [DraftField: [DraftCandidate]] = [:]

        // ── 金额 ────────────────────────────────────────────────────────────
        candidates[.amount] = amountCandidates(mentions: mentions, current: draft.amount)

        // §7-31 事后重解释：3 位小数币种上「12.500」的另一种读法（÷1000）。
        //
        // ⚠️ 插在**排序池之外**（`amountCandidates` 已经排完、截完），姿势与
        // `SmartLedgerImageIntent.unrestoredPenceCandidates` 那条反向候选同款 ——
        // 排序池是 §0.12 金额评测台四套语料量出来的，不许被这条动到。
        // 它落在第 2 位（当前值恒在第 1 位）：这一档里它几乎必然是正确答案。
        // ⚠️ **只在 2 位小数能精确表达时才摆胶囊**：候选的 `value` 走 `formatAmount`
        // （全 App 唯一的候选身份格式，`DraftEditStore.apply` 也按它回写），
        // 而 `12.345` 会被它压成 `12.35` —— 那是**静默错数**，比不给候选糟得多。
        // 摆不出来时疑点照亮：金额那格候选只剩 1 条 → `amountStuck` → Tier 2
        //（主推「在 App 里改」），这正是这一档该有的去处。
        let minorUnitAlt = minorUnitAlternative(mentions: mentions,
                                                amount: draft.amount,
                                                currency: draft.currency)
        var minorUnitAltText: String?
        if let alt = minorUnitAlt {
            let key = formatAmount(alt.value)
            let exactAtTwoDecimals = Double(key) == alt.value
            minorUnitAltText = exactAtTwoDecimals
                ? key
                : String(format: "%.\(MinorUnitReading.threeDecimalUnits)f", alt.value)
            var list = candidates[.amount] ?? []
            if exactAtTwoDecimals, !list.contains(where: { $0.value == key }) {
                list.insert(DraftCandidate(value: key, display: key,
                                           evidenceZH: "3 位小数币种",
                                           evidenceEN: "3-decimal currency"),
                            at: min(1, list.count))
                candidates[.amount] = list
            }
        }

        // A1 接地校验：AI 报的金额在原文里到底有没有出现过。
        // 这一条直接抓住荷兰小票那种「把 14,21 和 14,21 粘成 142.21」——
        // 凭空造出来的数字在 OCR 文本里是找不到的。
        let grounded = mentions.contains { abs($0.value - draft.amount) < 0.005 }
        if draft.amount == 0 {
            // A0 **存不下去的草稿必须自己说出来**（2026-08-15）。
            // `TransactionManager.save` 的 `guard amount != 0` 会当场抛红条，
            // 而这一档从前是**零疑点** —— 卡片按钮印着「保存 GBP 0.00」，点下去必失败，
            // 屏幕上没有任何一句话说明为什么。真实触发面：AI 失败 + 页面上唯一的金额
            // 带着诱饵标签（`Barclays / Available balance ⇥ £1,234.56`，BALANCE 在
            // decoyKeywords）→ `heuristicDraft` 的 `?? 0` 兜底交出 0。
            // 分数取 1.0：它不是「可能错」，是**一定存不了**。
            suspicions.append(FieldSuspicion(
                field: .amount, score: 1.0,
                reasonZH: "没读出金额，挑一个或者在 App 里填",
                reasonEN: "No amount was read — pick one, or fill it in the app",
                kind: .amountNotGrounded))
        } else if !aiFailed && !grounded && !mentions.isEmpty {
            suspicions.append(FieldSuspicion(
                field: .amount, score: 1.0,
                reasonZH: "这个金额在原文里找不到，可能是拼出来的",
                reasonEN: "This amount doesn’t appear in the scanned text",
                kind: .amountNotGrounded))
        } else if superscriptRestored {
            // 页面把便士印成上标（`£42²⁸`），OCR 读成 `£4228`，这里的 42.28 是**还原**出来的。
            // 还原的方向要是猜反了就是 100 倍的错，所以一定要用户扫一眼确认。
            suspicions.append(FieldSuspicion(
                field: .amount, score: 0.6,
                reasonZH: "网页把便士印成了上标，金额是还原出来的，确认一下",
                reasonEN: "Pence were shown as superscript — this amount was reconstructed",
                kind: .amountRestored))
        } else if let alt = minorUnitAlt, let altText = minorUnitAltText {
            // §7-31：3 位小数币种上，票面那一串的另一种读法差着 **1000 倍**。
            //
            // ⚠️ 刻意排在 A2（`betterLabelledTotal`）**之前**：一格只显示一条疑点
            //（`DraftAudit.suspicion(_:)` 取 `.first`），而「量级错了 1000 倍」比
            // 「可能挑错了行」重一个数量级 —— 而且这一档的补救胶囊就在旁边。
            // 0.9 分：在 3 位小数币种上，`X.YYY` 这个形态几乎必然是「整数 + 菲尔」
            //（真要写一万二千五，那些区域印的是 `12,500.000`），所以它比
            // A2（0.8）更确定，但仍低于「一定存不下去 / 一定是拼出来的」那一档（1.0）。
            suspicions.append(FieldSuspicion(
                field: .amount, score: 0.9,
                reasonZH: "\(draft.currency) 用 3 位小数，「\(alt.raw)」可能是 \(altText)",
                reasonEN: "\(draft.currency) uses 3 decimals — “\(alt.raw)” may be \(altText)",
                kind: .amountMinorUnits))
        } else if !aiFailed, let better = betterLabelledTotal(mentions: mentions, current: draft.amount) {
            // A2：存在一个「标签更像总额、而且更大」的数字，AI 却没选它。
            // 香港酒家 168.00（一道菜）vs 總計 711.5 就是这一条。
            // ⚠️ 铁证要走**专用措辞**：它不是纸上的某一行，是 QR 码里的机器值。
            // 复用「…那行是…」等于请用户去票面上找一行根本不存在的「QR」。
            // ⚠️ `label` 在非铁证这一支上**必然非 nil**：`isTotalish` 的唯一来源是
            // 「标签里命中了总额关键词」（见 moneyMentions），label == nil 时那些
            // `upperLabel.contains(…)` 一条都不会中。这里从前写的是
            // `better.label ?? "总计"` / `?? "total"` —— 那个中文兜底是**实参**不是模板，
            // 模板进译文表之后它会被原样拼进法语句子（「La ligne « 总计 » …」）。
            let betterLabel = better.label ?? ""
            suspicions.append(FieldSuspicion(
                field: .amount, score: 0.8,
                reasonZH: better.isIronclad
                    ? "小票上的财政 QR 码里是 \(formatAmount(better.value))"
                    : "小票上「\(betterLabel)」那行是 \(formatAmount(better.value))",
                reasonEN: better.isIronclad
                    ? "The receipt’s fiscal QR code says \(formatAmount(better.value))"
                    : "The line labelled “\(betterLabel)” says \(formatAmount(better.value))",
                kind: .amountBetterTotal))
        }

        // ── 商户 ────────────────────────────────────────────────────────────
        candidates[.merchant] = merchantCandidates(ocrText: ocrText, current: draft.merchant)
        let merchantBad = isUnusableMerchant(draft.merchant)
        if merchantBad {
            suspicions.append(FieldSuspicion(
                field: .merchant, score: 1.0,
                reasonZH: "没认出商户名",
                reasonEN: "Couldn’t read the merchant name"))
        }

        // ── 分类 ────────────────────────────────────────────────────────────
        candidates[.category] = categoryCandidates(current: draft.categoryName,
                                                   ruleSuggestion: ruleSuggestion,
                                                   aiSuggestion: aiCategory,
                                                   known: knownCategories)
        if draft.categoryName.isEmpty || draft.categoryName == "Uncategorized" {
            suspicions.append(FieldSuspicion(
                field: .category, score: 0.9,
                reasonZH: "AI 没能归类",
                reasonEN: "AI couldn’t categorise this"))
        } else if let rule = ruleSuggestion, rule != draft.categoryName {
            // 安全网：§0.8 ⑤ 对调之后调用方会先把草稿分类换成规则值（对调后 rule 必然
            // == categoryName），走到这里说明有路径漏了对调 —— 至少像从前一样把不一致标出来。
            suspicions.append(FieldSuspicion(
                field: .category, score: 0.7,
                reasonZH: "你以前把这家记成「\(rule)」",
                reasonEN: "You previously filed this merchant under “\(rule)”"))
        } else if let rule = ruleSuggestion, let ai = aiCategory,
                  ai != rule, !ai.isEmpty, ai != "Uncategorized" {
            // §0.8 ⑤ 对调之后：默认值已经是你的规则，AI 的不同意见降级为候选。
            // 仍然要标（0.7，与对调前同分，分层数学不变）—— `fieldToOffer` 只把亮点的
            // 格子的候选摆进「可选列表」，不标的话「AI 建议」根本没有出场机会；
            // 而点它正是错规则唯一的自愈入口（touched → ruleIntent = .upsert 覆盖）。
            suspicions.append(FieldSuspicion(
                field: .category, score: 0.7,
                reasonZH: "已按你的规则归为「\(rule)」，AI 建议的是「\(ai)」",
                reasonEN: "Filed as “\(rule)” per your rule — AI suggested “\(ai)”"))
        } else if draft.categoryEvidence == .noEvidence, ruleSuggestion == nil {
            suspicions.append(FieldSuspicion(
                field: .category, score: 0.3,
                reasonZH: "店是 AI 建议的，请确认。",
                reasonEN: "This shop is an AI suggestion. Please confirm.",
                kind: .noEvidence))
        } else if ruleSuggestion == nil && !merchantBad {
            // 没有规则 = 这家店是第一次见 = 这一笔会成为规则表的新条目。
            // 分数刻意低于门槛（不亮橙点），但不为 0：规则污染的唯一入口就在这里。
            suspicions.append(FieldSuspicion(
                field: .category, score: 0.3,
                reasonZH: "第一次记这家店",
                reasonEN: "First time logging this merchant"))
        }

        // ── 币种 ────────────────────────────────────────────────────────────
        let symbolISO = currencyFromSymbols(in: ocrText)
        let appleVotes = normalizedAppleVotes(appleCurrencyVotes)
        let appleYen = appleVotes.filter { yenFamily.contains($0) }
        // §0.10 二期：用与 decideCurrency **同一个函数、同一份输入**重建议会票箱。
        // audit 从不盲信调用方 —— 每个议会产物都要「签名 + draft 值」双重认定，
        // 调用方没走 decideCurrency 时这里一个新分支都不会亮。
        let council = currencyCouncilVotes(ocrText: ocrText, historyCurrency: historyCurrency,
                                           glyphVote: glyphVote)

        // ¥ 类内裁决（§0.10）：`decideCurrency` 在「符号 ¥ 唯一 + Apple 票明确只说 JPY」
        // 时已把默认翻成 JPY（certain=false）；二期起 Apple 缺席时议会（script/TLD >
        // history）也可能做出同一裁决。这里认出同一签名，把「为什么是日元」
        // 说给用户听 + 把 CNY 做回一键候选 —— 语言裁决是推断，绝不静默。
        // draft.currency == "JPY" 是安全带：调用方没走 decideCurrency（或忽略了它）时
        // 不冒认，退回下面「原文里印的是 CNY」的原有强告警。
        let yenCouncilRuling = (symbolISO == ["CNY"] && appleYen.isEmpty)
            ? councilYenRuling(votes: council) : nil
        let yenAdjudicated = symbolISO == ["CNY"]
            && draft.currency == "JPY"
            && (appleYen == ["JPY"] || yenCouncilRuling?.code == "JPY")

        // ¥ 的另一半（§0.10）：**没有**任何裁决时维持现状（CNY 铁证默认、不亮疑点），
        // 但把 JPY 摆进候选 —— ¥ 在字形上就分不出 CNY/JPY，用户在日本截的账单
        // 至少要有一键改对的路。Apple 票明确说 CNY（语言已定）或议会确认 CNY
        // （简体文字 / .cn 域名 / 账本习惯）时不摆 —— 歧义已解，避免噪音。
        let yenSibling: String? = (symbolISO == ["CNY"]
            && draft.currency == "CNY"
            && appleYen != ["CNY"]
            && yenCouncilRuling?.code != "CNY") ? "JPY" : nil

        // $ 类内裁决（§0.10 二期）：裸 $ 唯一 + 议会（TLD .hk / 账本）把默认切到
        // 家族内的另一个成员。同 ¥ 的姿势：0.6 疑点 + USD 一键候选。
        let dollarRuling = symbolISO == ["USD"] ? councilDollarRuling(votes: council) : nil
        let dollarAdjudicated = symbolISO == ["USD"]
            && draft.currency != "USD"
            && dollarRuling?.code == draft.currency

        // 弹劾（§0.10 二期）：唯一符号铁证属 £↔€ 混淆类、三道硬门槛全过、且 draft 值
        // 确实等于弹劾结论（安全带）。亮 0.8 疑点列明依据 + 原符号币种做候选第一位。
        let impeachment = symbolISO.count == 1
            ? councilImpeachment(iron: symbolISO[0], votes: council) : nil
        let impeached = impeachment.map { draft.currency == $0.code && draft.currency != symbolISO[0] } ?? false

        // 账本单票反对（§0.10 二期，H4b 从「TLD 专属」推广为「任意单强信号」）：
        // 弹劾没过门槛、铁证维持原判时，账本的反对票也要摆到用户眼前 ——
        // 与 H4b 完全同款：值不动，疑点 + 一键候选。script 从不投 GBP/EUR，
        // 所以推广后的新增来源实际只有 history；TLD 反对走既有 H4b 分支
        // （else-if 链保证二者互斥，绝不双亮）。
        let ledgerDissent: String? = {
            guard !impeached, symbolISO.count == 1,
                  let alt = glyphConfusionAlternate[symbolISO[0]],
                  draft.currency == symbolISO[0],
                  council.contains(where: { $0.family == .history && $0.code == alt })
            else { return nil }
            return alt
        }()

        // 字形单票反对（§0.10 三期，「账本反对」同款姿势推广到 glyph 家族）：
        // 候选档分类（0.70~0.95，如 E→£ 的 0.785 实测样本）与唯一符号铁证唱反调、
        // 又不够弹劾票力（单家族 1.0 < 2.0）时 —— 值不动，疑点 + 一键候选。
        // 像素级证据比账本习惯直接，排在 ledgerDissent 前面接住；
        // else-if 链保证与 H4b / 账本反对绝不双亮。
        let glyphDissent: String? = {
            guard !impeached, symbolISO.count == 1,
                  let alt = glyphConfusionAlternate[symbolISO[0]],
                  draft.currency == symbolISO[0],
                  council.contains(where: { $0.family == .glyph && $0.code == alt })
            else { return nil }
            return alt
        }()

        // H4b：符号线索唯一、但页面域名指向另一种币种。
        // 真实复现（2026-08-09 模拟器 ×3）：Amazon.co.uk 购物车页的 £ 被 Vision **整页统一**
        // 误读成 €——没有符号冲突，「唯一符号=铁证」锁死 EUR，H4 的 TLD 消歧
        // （`decideCurrency` 分支②，只在冲突时触发）没有机会介入。而页面上
        // `amazon.co.uk` 印了两处，域名证据与唯一符号自相矛盾——这本身就是
        // OCR 误读的强信号。裁定：**判定值不动**（铁证哲学不改写），
        // 但把矛盾亮给用户：追加 0.7 疑点 + 把域名币种放进候选第一位
        // （`.list` 档由此长出「币种改为 GBP（页面域名）」的一键选项）。
        // 符号冲突场景（H4 已用 TLD 修正值）不进这里：count > 1 在条件里就被排除，
        // 值已修对，别再烦用户。
        let regionalHint = regionalCurrencyHint(in: ocrText)
        let tldContradictsSoleSymbol = symbolISO.count == 1
            && regionalHint != nil && regionalHint != symbolISO[0]

        // H4c：H4b 的对称分支——£ 的第三种误读形态，**符号集为空**。
        // 今晚探针实测（2026-08-09）：Vision 对 £ 的误读逐帧不稳定，存在
        // 「£ 连 € 都不是」的帧（丢成字母 E 之类，页尾广告行的 `E10` 同源）。
        // 此时 `decideCurrency` 走分支③（AI/本币兜底）返回 EUR，H4b 的
        // 「symbolISO.count == 1」前提不成立，疑点不亮——用户面对 EUR 50.00
        // 没有一键改 GBP 的候选，而页面上 `amazon.co.uk` 印了两处。
        // 裁定与 H4b 完全对称：**判定值不动**（域名不许升级成独立币种来源），
        // 只把「域名 vs 兜底猜测」的矛盾亮给用户 + 域名币种做成一键候选。
        // 零噪音红线：hint == draft.currency（英国用户 GBP 本币 + 无符号 UK 页
        // → 兜底 GBP == 提示）绝不触发；无域名证据不触发；有符号的场景
        // symbolISO 非空、走 H4b/H4 原分支，这里不掺和。
        let tldContradictsBareFallback = symbolISO.isEmpty
            && regionalHint != nil && regionalHint != draft.currency

        // 零符号议会升级（§0.10 二期，分支③）：签名 = 零符号 + 议会 ≥2 强家族一致 +
        // draft 值等于议会结论 + 结论 ≠ 兜底本来会给的值。
        // 最后一条是**零噪音红线**：兜底本来就对（议会只是附议）时绝不亮新疑点 ——
        // 所以必须拿到 aiCurrency（AI 原值）才能重建兜底；老调用点拿不到，永不触发。
        let zeroSymbolUpgrade: (code: String, backers: [CurrencyCouncilVote])? = {
            guard symbolISO.isEmpty, let aiRaw = aiCurrency else { return nil }
            guard let ruling = councilZeroSymbolRuling(votes: council),
                  ruling.code == draft.currency else { return nil }
            let ai = canonicalCurrency(aiRaw)
            let home = homeCurrency.flatMap { isKnownCurrencyCode($0) ? $0.uppercased() : nil } ?? "GBP"
            let fallback = isKnownCurrencyCode(ai) ? ai : home
            guard ruling.code != fallback else { return nil }
            return ruling
        }()

        // 议会产物把当前值顶到候选第一位时的证据标签（与「当前值永远第一」的卡片约定一致）。
        let adjudicatedFirst: (zh: AuditText, en: AuditText)? = {
            if yenAdjudicated {
                // Apple 票与 script 票同是「页面语言」；TLD/history 各自署名。
                if appleYen == ["JPY"] || yenCouncilRuling?.backer.family == .script {
                    return ("按页面语言", "page language")
                }
                return yenCouncilRuling?.backer.family == .tld
                    ? ("页面域名", "site domain") : ("你的账本", "your ledger")
            }
            if dollarAdjudicated {
                return dollarRuling?.backer.family == .tld
                    ? ("页面域名", "site domain") : ("你的账本", "your ledger")
            }
            // 这两支的证据**整句就是议会依据**：两侧存的是同一个结构化片段，
            // 中/英/法各自在渲染时现拼（`AuditText.localized` 对「模板只有一个 %@」
            // 的形态直接给那个片段本身，不去查一条叫「%@」的假 key）。
            if impeached, let impeachment {
                let basis = councilBasis(impeachment.backers)
                return ("\(basis)", "\(basis)")
            }
            if let upgrade = zeroSymbolUpgrade {
                let basis = councilBasis(upgrade.backers)
                return ("\(basis)", "\(basis)")
            }
            return nil
        }()

        candidates[.currency] = currencyCandidates(current: draft.currency,
                                                   fromSymbols: symbolISO,
                                                   regionalHint: (tldContradictsSoleSymbol || tldContradictsBareFallback)
                                                       ? regionalHint : nil,
                                                   glyphHint: glyphDissent,
                                                   ledgerHint: ledgerDissent,
                                                   aiFallback: zeroSymbolUpgrade != nil
                                                       ? aiCurrency.map(canonicalCurrency) : nil,
                                                   homeCurrency: homeCurrency,
                                                   recentlyUsed: recentCurrencies,
                                                   adjudicatedFirst: adjudicatedFirst,
                                                   yenSibling: yenSibling)
        if !isKnownCurrencyCode(draft.currency) {
            suspicions.append(FieldSuspicion(
                field: .currency, score: 1.0,
                reasonZH: "「\(draft.currency)」不是有效的币种代码",
                reasonEN: "“\(draft.currency)” isn’t a valid currency code"))
        } else if yenAdjudicated {
            // ¥ 类内裁决的告知（0.6，与上标还原同级：是推断、请扫一眼）。
            // 必须排在下面「原文里印的是 CNY」（1.0）之前 —— 对裁决产物那条会误鸣：
            // 符号 ¥ 的确印着，只是它的归属由页面语言/域名/账本定成了日元。
            // 文案按裁决来源分三款（Apple 与 script 同为「页面语言」）。
            let (zh, en): (AuditText, AuditText)
            if appleYen == ["JPY"] || yenCouncilRuling?.backer.family == .script {
                zh = "¥ 按页面语言判为日元，也可能是人民币"
                en = "¥ was read as JPY from the page language — it could be CNY"
            } else if yenCouncilRuling?.backer.family == .tld {
                zh = "¥ 按页面域名判为日元，也可能是人民币"
                en = "¥ was read as JPY from the site domain — it could be CNY"
            } else {
                zh = "¥ 按你的账本习惯判为日元，也可能是人民币"
                en = "¥ was read as JPY from your ledger history — it could be CNY"
            }
            suspicions.append(FieldSuspicion(field: .currency, score: 0.6, reasonZH: zh, reasonEN: en))
        } else if dollarAdjudicated, let ruling = dollarRuling {
            // $ 类内裁决的告知（§0.10 二期，0.6 同级）：裸 $ 被域名/账本判到家族内
            // 另一个成员。与 ¥ 同款：是推断、请扫一眼，USD 永远一键可回。
            // 家族名走 CouncilBasis：拿 `councilFamilyLabel(...).zh` 当实参的话，
            // 法语句子里会嵌着「页面域名」四个汉字（模板已经在译文表里了）。
            let source = councilBasis(ruling.backer.family)
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.6,
                reasonZH: "$ 按\(source)判为 \(draft.currency)，也可能是美元",
                reasonEN: "$ was read as \(draft.currency) from \(source) — it could be USD"))
        } else if impeached, let impeachment {
            // 弹劾成立（§0.10 二期）：默认已翻到议会结论，0.8 疑点列明依据，
            // 原符号币种在候选第一位一键可回 —— 「弹劾成立也永远默认翻转 + 必亮疑点 +
            // 原币种做候选」，绝无静默改写（§0.10 哲学红线）。
            // 必须排在下面「原文里印的是 X」（1.0）之前：那条对弹劾产物会误鸣 ——
            // 符号确实印着 €，但它正是被弹劾的对象。
            let glyph = currencySymbolMap.first { $0.iso == symbolISO[0] }?.mark ?? symbolISO[0]
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.8,
                reasonZH: "原文符号是 \(glyph)，但\(councilBasis(impeachment.backers))都指向 \(draft.currency)——可能是符号认错了",
                reasonEN: "The printed symbol is \(glyph), but \(councilBasis(impeachment.backers)) point to \(draft.currency) — it may have been misread"))
        } else if symbolISO.count == 1 && symbolISO[0] != draft.currency {
            // 文本里只有一种币种线索，草稿却是别的 —— 调用方应该已经用
            // `decideCurrency` 定死了，走到这里说明没走那条路，硬标出来。
            suspicions.append(FieldSuspicion(
                field: .currency, score: 1.0,
                reasonZH: "原文里印的是 \(symbolISO[0])",
                reasonEN: "The text shows \(symbolISO[0])"))
        } else if !symbolISO.isEmpty && !symbolISO.contains(draft.currency) {
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.8,
                reasonZH: "原文里的符号看着像 \(symbolISO[0])",
                reasonEN: "The symbol in the text looks like \(symbolISO[0])"))
        } else if tldContradictsSoleSymbol, let hint = regionalHint {
            // 走到这一支时 draft.currency == symbolISO[0]（前两支没接住）：
            // 值本身按铁证来，是对的姿势；疑点只为把「域名 vs 符号」的矛盾摆到用户眼前。
            let suffix = regionalTLDHits(in: ocrText)
                .first { regionTLDCurrency[$0.suffix] == hint }?.suffix ?? ""
            let glyph = currencySymbolMap.first { $0.iso == symbolISO[0] }?.mark ?? symbolISO[0]
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "页面域名是 .\(suffix)，但印着的符号是 \(glyph)——可能是符号认错了",
                reasonEN: "The page domain is .\(suffix), but the printed symbol is \(glyph) — it may have been misread"))
        } else if let alt = glyphDissent {
            // 字形单票反对（§0.10 三期）：唯一符号铁证维持原判（单家族票力不够弹劾），
            // 但符号区的**原始像素**在分类器眼里更像另一个符号（候选档 0.70~0.95，
            // E→£ 0.785 实测样本走的就是这档）—— 与账本反对完全同款：值不动、
            // 矛盾亮出来、字形币种做一键候选。绝不静默改写（改写档 ≥0.95 且只 →£）。
            let glyph = currencySymbolMap.first { $0.iso == symbolISO[0] }?.mark ?? symbolISO[0]
            let altGlyph = currencySymbolMap.first { $0.iso == alt }?.mark ?? alt
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "原文符号读成了 \(glyph)，但它的字形更像 \(altGlyph)——留意是否认错了",
                reasonEN: "The symbol was read as \(glyph), but its shape looks more like \(altGlyph) — it may have been misread"))
        } else if let alt = ledgerDissent {
            // 账本单票反对（§0.10 二期，H4b 推广）：唯一符号铁证维持原判（弹劾票力
            // 不足），但账本习惯与它矛盾 —— 与 H4b 完全同款的姿势：值不动、矛盾亮出来、
            // 账本币种做一键候选。TLD 反对在上面 H4b 先接住（文案带域名更有用），
            // 字形反对次之（像素级证据比习惯直接），else-if 链保证绝不双亮。
            // A4 反事实（真 EUR 小票 + GBP 历史）落在这里：疑点可以亮，值绝不许翻。
            let glyph = currencySymbolMap.first { $0.iso == symbolISO[0] }?.mark ?? symbolISO[0]
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "你的账本里这家常记 \(alt)，但原文印着的符号是 \(glyph)——留意是否记对",
                reasonEN: "Your ledger usually has this merchant in \(alt), but the printed symbol is \(glyph) — worth a glance"))
        } else if tldContradictsBareFallback, let hint = regionalHint {
            // H4c：符号集为空，走到这里说明币种是 AI/本币兜底猜出来的
            // （`decideCurrency` 分支③），而页面域名指向另一种币种。
            // 值本身不动（兜底已是最优猜测），矛盾摆到用户眼前。
            let suffix = regionalTLDHits(in: ocrText)
                .first { regionTLDCurrency[$0.suffix] == hint }?.suffix ?? ""
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "页面域名是 .\(suffix)，但没认出货币符号，币种是猜的——可能应该是 \(hint)",
                reasonEN: "The page domain is .\(suffix) but no currency symbol was read — the currency is a guess; it may be \(hint)"))
        } else if let upgrade = zeroSymbolUpgrade {
            // 零符号议会升级的告知（§0.10 二期，H4c 式）：没有符号可依，但 ≥2 个强家族
            // 一致，默认已按议会结论填入 —— 依据说给用户听，AI 原值在候选里一键可回。
            // 与 H4c 互斥天然成立：升级后域名结论 == draft 值，tldContradictsBareFallback
            // 不成立；与「读成字母」触发器的互斥靠本分支先行（有升级依据时那句
            // 「可能被读成了字母」信息量更低，不再摞第二条）。
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "没认出货币符号，但\(councilBasis(upgrade.backers))都指向 \(upgrade.code)，已按此填入",
                reasonEN: "No currency symbol was read, but \(councilBasis(upgrade.backers)) point to \(upgrade.code), so it was used"))
        } else if appleCurrencyVotes != nil && appleVotes.isEmpty && symbolISO.isEmpty
                    && hasLetterGluedAmount(in: ocrText) {
            // 「有金额无币种」触发器（§0.10 一期）——「E50.00」的实测签名：
            // 手工符号表空 + DataDetector 全文零 money 匹配 + 金额形状的数字**紧贴着
            // 一个字母**（£/€ 被 Vision 丢成 E 的形态，2026-08-09 探针）。
            // ⚠️ 字母紧贴这一条不是装饰：真·无符号小票（香港 711.5 / 支付宝 -15.00）
            // 同样是「零票+零符号」，Mac 实测 DataDetector 对它们也全零匹配 ——
            // 少了这条整个中文小票场景每单都会被「可能被读成了字母」骚扰（零噪音红线）。
            // 与 H4c 的互斥由 else-if 链保证：有域名矛盾时 H4c 先接住（文案带 TLD 更有用），
            // 这里是**无域名证据**时的通用检出。
            suspicions.append(FieldSuspicion(
                field: .currency, score: 0.7,
                reasonZH: "没认出货币符号，可能被读成了字母",
                reasonEN: "No currency symbol was recognised — it may have been read as a letter"))
        }

        // ── 日期 ────────────────────────────────────────────────────────────
        let printed = printedDates(in: ocrText)
        candidates[.date] = dateCandidates(printed: printed, current: draft.date)
        let aiDateParsed = aiDateRaw.flatMap { TransactionDraft.parseAIDate($0) } != nil
        if !aiFailed && !aiDateParsed && !printed.isEmpty {
            // 今天的行为是静默 fallback 成 Date()（SmartLedgerImageIntent 里的 `?? Date()`）——
            // 补记旧账时这会把日期悄悄记成今天，而正确的日期就印在小票上。
            suspicions.append(FieldSuspicion(
                field: .date, score: 0.6,
                reasonZH: "小票上印着日期，但没读出来",
                reasonEN: "The receipt shows a date that wasn’t parsed"))
        }

        // ── 分层 ────────────────────────────────────────────────────────────
        let flagged = suspicions.filter { $0.score >= flagThreshold }
        let amountStuck = flagged.contains { $0.field == .amount } && (candidates[.amount]?.count ?? 0) <= 1

        let tier: Tier
        if aiFailed || merchantBad || amountStuck || flagged.count >= 3 {
            tier = .two
        } else if flagged.isEmpty {
            tier = .zero
        } else {
            tier = .one
        }

        // 默认展开哪一格：按「加权后最可疑」挑，**分层无关** ——
        // 即使已经是 Tier 2（主推在 App 里改），也没有理由藏起一个点一下就能修好的候选。
        //
        // ⚠️ 权重不是装饰。实测 HK 样本：金额被抓成一道菜（0.8）而分类恰好是
        // Uncategorized（0.9），裸比分数会把用户的注意力引到分类上 —— 而错的是钱。
        // 记账 App 里金额错的代价远高于分类错（分类事后一秒能改，钱错了要翻小票）。
        //
        // 只在**真的有候选可点**的字段上落 focus：一个空的候选条等于让用户点开一片空白，
        // 那一行的点击就成了死操作。（真会发生：全新安装、分类表还是空的时候，
        // 分类必然被标可疑而候选一个都没有。）
        let focus: DraftField? = flagged
            .filter { !(candidates[$0.field] ?? []).isEmpty }
            .max { $0.score * fieldWeight($0.field) < $1.score * fieldWeight($1.field) }?
            .field

        return DraftAudit(suspicions: suspicions,
                          candidates: candidates,
                          tier: tier,
                          focus: focus,
                          blocksRuleLearning: merchantBad)
    }
}

// MARK: - 金额：从 OCR 文本里捞钱

extension DraftAudit {

    /// OCR 文本里出现过的一个「像钱的数字」，以及它同一行左边的标签。
    struct MoneyMention: Sendable, Equatable {
        let value: Double
        let raw: String
        let label: String?
        let lineIndex: Int
        /// 标签里出现了「总计」类关键词。
        let isTotalish: Bool
        /// 标签里出现了「小计 / 税 / 找零 / 余额」类关键词 —— 这些**不是**要记的金额。
        let isDecoy: Bool
        /// 来自**补读通道**（§0.13：1.25× 上采样重读 / RecognizeDocumentsRequest 第二读）。
        /// 补读值进 anyOf 池和候选池，但候选排序里**严格排在主读之后**（两级制）——
        /// 它存在的意义是把 Vision 主读读错的数字捞回天花板，不是和主读抢排名。
        var isAuxiliary: Bool = false
        /// **铁证**：不经过 OCR 的金额（§0.13 葡萄牙财政 QR 的 `O:` 字段 ——
        /// QR 有 Reed-Solomon 纠错，失败模式是「读不出」而不是「读错」，实测 16/16 与 GT 一致）。
        ///
        /// ⚠️ 它和 `isAuxiliary` 是**反向**的两件事：补读要排在主读之后，铁证要压过主读。
        /// 不打这个标记的话，`totalLikelihood` 只看得见「有没有 TOTAL 标签 + 在第几行」——
        /// 于是一张 OCR 把 `TOTAL` 读错的葡萄牙小票上，**读错的那行赢过字节级正确的 QR 值**
        /// （实测 3.09 : 3.00）。默认 false = 老行为逐字节不变。
        var isIronclad: Bool = false
    }

    /// 「这是总额」的正向关键词。
    ///
    /// ⚠️ **这份表是启发式一侧的全量表（46 条），和 `TransactionAIAnalyzer` 的 amount
    /// 描述不是同一份，而且是刻意不同步的。** 那边的 `Prefer a line labelled:` 只列
    /// 9 个代表词（TOTAL / TOTALE COMPLESSIVO / SUMA PLN / TOTAAL / 總計 / 合计 / 合計 /
    /// Amount Due / Importo pagato），下面那批欧陆补表与中文补词**一个都没进 prompt**。
    /// 原因不是漏了：prompt 输入形态的改动必须过全量评测台（§7-2 的四个措辞变体就是
    /// 被评测否决的先例），而同文件那边也记着「只改 prompt 措辞 → 完全无效」。
    ///
    /// ⚠️ 两侧真正的耦合只有一条，别记错：本表 → `totalLikelihood` → `amountChoices`
    /// 的 20 条上限截断，决定**哪些值**进得了 anyOf（一张 mention > 20 且总额不在
    /// 票尾的票上，+3 分就是真总额能不能进候选池的分水岭）；它**不**决定呈现顺序 ——
    /// 那边刻意把排序还原成原文顺序，免得位置本身变成一种诱导。
    /// ⇒ 模型不会被告知 SUMME / YHTEENSÄ / CELKEM 这类词，德语/北欧/中东欧票靠模型
    /// **之后**的 `betterLabelledTotal` + `.amountBetterTotal` 疑点兜（失败方向是
    /// 「多一次点选」，不是静默记错数）。
    static let totalKeywords = [
        "TOTAL", "TOTALE", "TOTAAL", "SUMA", "GESAMT", "IMPORTO", "AMOUNT DUE", "AMOUNT PAID",
        "GRAND TOTAL", "TOTAL DUE", "PAGATO", "TE BETALEN", "A PAGAR", "MONTANT",
        // 欧陆补表（2026-08-10，§0.12 第二轮）。**必须和 decoyPhrases 一起看** ——
        // 这张表是子串匹配，单独扩表会把 `SUMME MWST` 这类一起放进来，
        // 是 decoyPhrases 的硬否决在兜底。
        // ⚠️ `SUMME` 是德语小票**最常见**的总额词，之前只有 `GESAMT`，
        // 真实翻车：`SUMME EUR 18,74` 拿不到 +3 分，输给了 MwSt 汇总块里的 `15,75`。
        "SUMME", "ZU ZAHLEN", "ZAHLBETRAG", "ENDBETRAG",          // DE
        "TE VOLDOEN",                                             // NL
        "TOTALT", "ATT BETALA", "I ALT", "AT BETALE",             // SV / DA / NO
        "YHTEENSÄ", "MAKSETTAVA",                                 // FI
        "CELKEM", "K ÚHRADĚ",                                     // CS
        "RAZEM", "DO ZAPŁATY",                                    // PL
        "ÖSSZESEN", "FIZETENDŐ",                                  // HU
        "NET A PAYER", "NET À PAYER", "A PAYER", "À PAYER",       // FR
        "總計", "总计", "合计", "合計", "實付", "实付", "應付", "应付", "支付金额", "消费金额", "付款金额"
    ]

    /// **陷阱短语：命中即一票否决 `isTotalish`**（不是 +3−3 抵消，是直接不算总额）。
    ///
    /// 为什么需要单独一张表：`totalKeywords` 是子串匹配，`TOTAL` 会命中一切 `TOTAL xxx`。
    /// 而 `decoyKeywords` 只能把它抵消回 0 分 —— 0 分加上「印在票尾」的行位分，
    /// 照样能压过真正的 TOTAL 行。真实翻车样本（Zenodo PT 190 张实拍评测，2026-08-10）：
    ///   · `Total de Imposto ⇥ 0,94`  → 记成 0.94，真值 6.14（税额合计，`IMPOSTO` 不含
    ///     `IVA`/`TAX` 任何一个子串，decoyKeywords 完全抓不到，是纯 +3）
    ///   · `Total ⇥ 18.46 ⇥ 4.25`     → IVA 汇总块的表头列，不是总额
    ///   · `N. TOTAL DE ARTIGOS: ⇥ 8` → **商品件数**被当成 8.00 元；而且它是裸整数，
    ///     正是靠 `isTotalish` 骗过了噪音闸门才进的场
    ///   · `Total (sem IVA) : 69,76`  → 不含税小计，同页的 `com IVA 85,80` 才是要记的
    ///
    /// ⚠️ 这张表只放**明确的短语**（两个词以上，或语义唯一），不放单词 ——
    /// 单词级的压制归 `decoyKeywords`，那边是可以被上下文升级救回来的（Subtotal 家族），
    /// 这边是硬否决、救不回来。放宽一个词进来就可能吃掉真总额。
    static let decoyPhrases = [
        // 税额合计（不是消费额）
        "TOTAL DE IMPOSTO", "TOTAL IMPOSTO", "TOTAL IVA", "TOTALE IVA", "TOTAL TVA",
        "TOTAL VAT", "VAT TOTAL", "TOTAL TAX", "TAX TOTAL", "TOTAAL BTW", "MWST GESAMT",
        "GESAMT MWST", "TOTAL MWST", "IMPOSTO TOTAL",
        // 不含税小计
        "SEM IVA", "SIN IVA", "TOTAL HT", "MONTANT HT", "EXCL. VAT", "EXCL VAT", "NETTO GESAMT",
        // 折扣 / 优惠（英国超市必印）
        "TOTAL SAVINGS", "TOTAL SAVED", "TOTAL DISCOUNT", "TOTAL COUPON", "TOTAL DESCONTO",
        "TOTAL DESCONTOS", "TOTAL ILIQUIDO", "TOTAL ILÍQUIDO",
        // 交给收银员的现金 / 找零 —— 是**大于**总额的整钞，不是消费额。
        // 实测三连（Zenodo PT）：`Total entregue 10,00` 真值 9.90、`20,00` 真值 12.42、
        // `40,00` 真值 38.04 —— 全是「付整钞」的形态，错得很有规律。
        // ⚠️ 葡语 `NUMERÁRIO`（现金）刻意不进表：实测它几乎总是**等于**总额
        // （`Numerário 22.71` 真值就是 22.71），压制它反而有害。
        "TOTAL ENTREGUE", "ENTREGUE", "ENTREGOU", "TROCO", "TOTAL RECEBIDO EM",
    ]

    /// **件数标签 —— 只对「不带小数的裸数字」生效**（这一点是硬要求，见下）。
    ///
    /// 件数写在总额标签里是很常见的版面：`( N. TOTAL DE ARTIGOS: 8 )`（PT）、
    /// `Total No. Items: 3`（UK）、`Items Sold: 49`（UK）。它们都含 `TOTAL`/位置靠后，
    /// 会被当成总额记进账（真实样本：件数 8 记成 8.00 元，真值 20.31）。
    ///
    /// ⚠️ **绝不能整行否决**：同一批语料里还有 `Total No. Items: 24 ⇥ Total Amount ⇥ €99.33`
    /// 和 `Items Sold: ⇥ 49 TOTAL £70.32` —— 件数标签和**真总额**共享同一个 `leftLabel`。
    /// 一刀切会把 99.33 / 70.32 一起打成诱饵（实测就这么翻过车）。
    /// 用「有没有小数」区分是精确的：件数永远是整数，金额永远带两位小数。
    static let itemCountPhrases = [
        "TOTAL DE ARTIGOS", "TOTAL ARTIGOS", "TOTAL DE ITENS", "TOTAL DE PECAS",
        "TOTAL ITEMS", "TOTAL ITEM", "TOTAL QTY", "TOTAL QUANTITY",
        "NO. ITEMS", "NO ITEMS", "NO. OF ITEMS", "NO OF ITEMS", "NUMBER OF ITEMS",
        "ITEMS SOLD", "ITEM COUNT", "ANZAHL", "STUCK", "STÜCK",
    ]

    /// 「含税总额」的正向标记 —— 命中它就**豁免** `IVA`/`VAT`/`BTW` 那几个单词级诱饵。
    /// 葡萄牙/西班牙小票常见 `Total (com IVA) : 85,80`：既含 TOTAL 又含 IVA，
    /// 不豁免的话会被 decoyKeywords 抵消成 0 分，反而输给杂讯。
    static let taxInclusiveMarkers = ["COM IVA", "C/IVA", "CON IVA", "INCL. VAT", "INCL VAT",
                                      "INCL. BTW", "INKL. MWST", "TTC"]

    /// 「应付余额」短语 —— 同样豁免单词级诱饵，并按总额级计分。
    /// 英国小票（咖啡馆/酒吧/停车）常用 `BALANCE DUE` 当总额行，而单词 `BALANCE`
    /// 在 decoyKeywords 里（挡的是礼品卡余额 `Gift Card Balance`）—— 不豁免的话
    /// 真总额被 −3 抵消，输给行项目。真实样本（WildReceipt £ 子集，2026-08-10）：
    /// `BALANCE DUE £5.55` 输给了 `adult hot meal (over £4.50)` 里的 4.50。
    static let balanceDuePhrases = ["BALANCE DUE", "BALANCE TO PAY", "NET A PAYER", "NET À PAYER"]

    /// 长得像金额、其实不是的行。`合共` 在香港单据上是**服务费前的小计**（OPTIMIZATION.md §0.1）。
    static let decoyKeywords = [
        "SUBTOTAL", "SUB TOTAL", "SUB-TOTAL", "NET", "SPRZEDAZ", "BALANCE", "CHANGE", "CASH",
        "TERUGGAVE", "TAX", "VAT", "IVA", "BTW", "PTU", "MWST", "TIP", "SERVICE", "DISCOUNT",
        "RABAT", "KORTING",
        "小计", "小計", "合共", "找零", "現金", "现金", "余额", "餘額", "服務費", "服务费", "税", "稅"
    ]

    /// 促销/融资行的关键词 —— 命中的**整行**数字按诱饵降权。
    ///
    /// 真实翻车样本：Amazon 购物车页尾的「Get a £40 Amazon Gift Card if approved…」，
    /// £40 靠行位加分一度压过真正的 Subtotal（基线评测 2026-08-09，真机翻车的 40 就是它）。
    /// 为什么按整行而不是左侧标签：促销词在数字**右边**，`leftLabel` 只看左边
    /// （label = "Get a £"）抓不到。
    /// ⚠️ "APR" 不进这张表 —— 三字母子串会误中 "APRIL"，用词边界正则单独判。
    /// ⚠️ "SAVE" 刻意不进：过宽（"Save for later" / "Save to Photos"），
    /// 而真正的折扣行（"You saved £3.50"）留给既有 DISCOUNT/RABAT 家族。
    static let promoLineKeywords = [
        "GIFT CARD", "GIFTCARD", "VOUCHER", "COUPON", "CASHBACK",
        "IF APPROVED", "OFFER ENDS", "T&CS",
        // **分期付款**（2026-08-10，§0.12 第二轮实测）：付款完成页底下常挂一行
        // `or 3 interest-free payments of £14.99` —— 单期金额印得比总额还晚，
        // 两者都没有总额标签时它靠行位分直接赢（真实翻车：44.97 记成 14.99）。
        "PAYMENTS OF", "PAYMENT OF", "INTEREST-FREE", "INTEREST FREE",
        "INSTALMENT", "INSTALLMENT", "KLARNA", "CLEARPAY", "PAY IN 3", "PAY LATER",
        // **汇率换算行**：`approx €50.10 · rate 1.1597` 是同一笔钱的另一种写法，
        // 不是要记的金额（真实翻车：43.20 记成 50.10）。记账只记原币，换算归 App 自己。
        "APPROX", "EXCHANGE RATE", "CONVERTED", "AT A RATE OF",
    ]

    static func moneyMentions(in text: String) -> [MoneyMention] {
        // 数字本体。两条分支，顺序有意义（正则从左到右取非重叠匹配，先写的先赢）：
        //
        //  ① 空格千分位，**且必须带两位小数**：`1 234,56` / `12 345 678.90`。
        //     法语/波兰语/捷克语小票就是这么印的。不加这条的话它会被拆成
        //     `1` 和 `234,56` 两个假金额，而真正的 1234.56 一个都对不上 ——
        //     接地校验于是把一张本来全对的小票误报成「金额是拼出来的」。
        //  ② 普通数字：允许点/逗号做千分位或小数点，两端必须是数字。
        //
        // ⚠️ 为什么 ① 一定要求两位小数结尾：这样 `168.00 711.5`（同一行两个独立金额）
        //    不会被粘成一个。没有这个限制就会解析出 16800711.5 这种凭空捏造的数 ——
        //    正是我们要抓的那类错误，不能自己制造。
        //
        // ⚠️ 分支 ① 的空格字符类**必须**含不间断空格。本机实测 fr_FR 的系统渲染是
        //    `1 U+202F 2 3 4 , 5 0 U+00A0 €` —— 而这里从前是两个 **ASCII** 空格
        //    （源码字节实测 `5b 20 20 5d`），于是 `1<U+00A0>234,56` 走不进 ①、
        //    被 ② 从首位数劈开成 **234.56**（少一个数量级），真值 1234.56 一个 mention
        //    都不产生 —— anyOf 与候选池里都没有正确答案，接地校验反而去怪 AI「拼出来的」。
        //    紧邻的 `parseMoney` 早就显式剥掉 U+00A0 / U+2009 了，两处判据必须同口径。
        // ⛔ 别把不可见字符直接贴进源码（肉眼分不出，改一次就丢一种）—— 写成转义常量。
        let thousandsSpaces = "\u{0020}\u{00A0}\u{202F}\u{2009}"
        let pattern = "\\d{1,3}(?:[\(thousandsSpaces)]\\d{3})+[.,]\\d{2}|\\d[\\d.,]*\\d|\\d"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }

        var out: [MoneyMention] = []
        for (index, line) in text.components(separatedBy: .newlines).enumerated() {
            let ns = line as NSString
            let lineHasCurrency = lineLooksMonetary(line)
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))

            // 促销/融资行整行判定（见 promoLineKeywords 的注释）。
            // APR 用词边界单独判：三字母子串会误中 "APRIL"（"Paid 16 April £3.99" 是真格式）。
            let upperLine = line.uppercased()
            let lineIsPromo = promoLineKeywords.contains { upperLine.contains($0) }
                || upperLine.icuRange(of: #"(?<![A-Z])APR(?![A-Z])"#, options: .regularExpression) != nil

            // 这一行是不是**税率汇总块的表格行**（而不是总额行）。
            //
            // 真正的总额行永远是「一个标签 + 一个数字」（`TOTAL ⇥ 22,71`）；
            // 欧陆小票票尾的 IVA/MwSt 汇总块则是多列的：`Total ⇥ 18.46 ⇥ 4.25`
            // （不含税基数 + 税额），`Base ⇥ Taxa ⇥ Valor IVA ⇥ Valor total`。
            // 它的表尾行同样以 `Total` 开头，于是靠 +3 分和行位分稳赢真总额。
            //
            // 实测（Zenodo PT 190 张）：`Total ⇥ 18.46 ⇥ 4.25` 真值 22.71（=18.46+4.25）、
            // `Total ⇥ 8.11 ⇥ 1.87` 真值 9.98 —— **两列之和才是要记的钱，两列本身都不是。**
            //
            // 只数「带小数点的」金额：`TOTAL 3 ITEMS 42.28` 里的裸 3 不算一列，
            // 否则会把合法的总额行误判成表格行。
            let decimalValueCount = matches.reduce(into: 0) { acc, m in
                let raw = ns.substring(with: m.range)
                guard raw.contains(".") || raw.contains(",") else { return }
                guard !isBoundedByDateLikePunctuation(ns: ns, range: m.range) else { return }
                guard parseMoney(raw) != nil else { return }
                acc += 1
            }
            let lineIsTaxBreakdown = decimalValueCount >= 2

            for m in matches {
                let raw = ns.substring(with: m.range)

                // 日期 / 时间 / 比例：紧邻 / - : 的数字不是钱。
                if isBoundedByDateLikePunctuation(ns: ns, range: m.range) { continue }

                // 紧跟百分号的数字是比例，绝不是钱：电池「100%」（cc-overlay 编造
                // PLN 100.00 的来源）、「28.9% APR」、「Save 5%」。
                // 金额后面不会跟 %，这条判定没有误伤面。
                let matchEnd = m.range.location + m.range.length
                if matchEnd < ns.length {
                    let after = ns.substring(with: NSRange(location: matchEnd, length: 1))
                    if after == "%" || after == "％" { continue }
                }

                guard let value = parseMoney(raw) else { continue }

                let label = leftLabel(of: line, before: m.range.location)
                let upperLabel = (label ?? "").uppercased()

                // 陷阱短语一票否决（见 decoyPhrases 的注释）：`Total de Imposto` 这类
                // 既不能算总额、也不能只靠 −3 抵消 —— 抵消后的 0 分加行位分照样能赢。
                // 件数标签只对裸整数生效（见 itemCountPhrases 的注释：件数标签常和
                // 真总额共享同一个 leftLabel，整行否决会连真总额一起杀掉）。
                let rawHasCents = raw.contains(".") || raw.contains(",")
                let phraseDecoy = decoyPhrases.contains { upperLabel.contains($0) }
                    || (!rawHasCents && itemCountPhrases.contains { upperLabel.contains($0) })
                // 短语级豁免：`Total (com IVA)` / `BALANCE DUE` 是真总额，
                // 不豁免会被单词级 IVA / BALANCE 诱饵抵消掉。
                let taxInclusive = taxInclusiveMarkers.contains { upperLabel.contains($0) }
                let balanceDue = balanceDuePhrases.contains { upperLabel.contains($0) }

                // 表格行降级：只摘掉 +3 的总额身份，**不打成诱饵** —— 汇总块里的
                // 数字确实可能恰好等于总额（单一税率的票 base==总额的情况不存在，
                // 但页面上别处的同值 mention 还要靠它做接地校验），打成诱饵会连候选都进不去。
                let isTotalish = !phraseDecoy && !lineIsTaxBreakdown
                    && (balanceDue || totalKeywords.contains { upperLabel.contains($0) })
                let labelDecoy = phraseDecoy
                    || (!taxInclusive && !balanceDue
                        && decoyKeywords.contains { upperLabel.contains($0) })

                // 噪音闸门：年份、门店号、数量这些没有小数、也没有任何货币线索的裸数字丢掉。
                // ⚠️ 促销标志（lineIsPromo）**不参与放行**：labelDecoy 能放行裸数字已经是
                // cc-overlay 翻车的帮凶（`NET` 误中 `NETWORK` 后，裸 4/100 借道进场）——
                // 促销行只降权、不开门，否则「extra E10 Gift Card」里的裸 10 反而会被放进来。
                let hasCents = raw.contains(".") || raw.contains(",")
                guard hasCents || lineHasCurrency || isTotalish || labelDecoy else { continue }

                // **同行已有带小数的金额时，裸整数是数量不是钱。**
                // `TOTAL 3 ITEMS ⇥ 42.28` 的裸 3 靠 `isTotalish` 骗过了上面那道闸门
                // （标签含 TOTAL），拿到和 42.28 一样的 +3 分，再靠出现得早直接赢 ——
                // 记成 3.00 元。同类：`N. TOTAL DE ARTIGOS: 8`、`Parcelas: 2 ⇥ 6,14`。
                // ⚠️ 只在同行有小数金额时才收紧：`TOTAL ⇥ 22`（北欧/匈牙利的整数总额）
                // 那一行 decimalValueCount == 0，照常放行。
                if !hasCents && decimalValueCount >= 1 { continue }

                let isDecoy = labelDecoy || lineIsPromo

                out.append(MoneyMention(value: value, raw: raw, label: label,
                                        lineIndex: index, isTotalish: isTotalish, isDecoy: isDecoy))
            }
        }

        // ── 页面级后处理：Subtotal 的诱饵身份是上下文相关的 ────────────────────
        // 页面上存在真正的 total 级标签（isTotalish 且非诱饵，如 TOTAL / 總計 / TOTAAL）时，
        // Subtotal 是「税前/结算前小计」、维持诱饵；页面上**没有任何 total 级标签**时
        // （Amazon 购物车页：Subtotal 就是要记的那个数），把 Subtotal 家族升级为总额级 ——
        // 否则 +3−3 抵消后它永远输给页尾广告/杂讯的行位加分（基线评测 2026-08-09 实测）。
        // ⚠️ 升级家族只限拉丁 SUBTOTAL 写法。中文「合共 / 小計 / 小计」**刻意不进名单**：
        // 「合共」是香港真实翻车样本的解药（= 服务费前小计，OPTIMIZATION.md §0.1），
        // 铁律要求它永远被压制 —— 即使某页只有「合共」一个标签也不升级。
        let hasTotalLevelLabel = out.contains { $0.isTotalish && !$0.isDecoy }
        if !hasTotalLevelLabel {
            let subtotalFamily = ["SUBTOTAL", "SUB TOTAL", "SUB-TOTAL"]
            out = out.map { m in
                let upper = (m.label ?? "").uppercased()
                guard subtotalFamily.contains(where: { upper.contains($0) }) else { return m }
                return MoneyMention(value: m.value, raw: m.raw, label: m.label,
                                    lineIndex: m.lineIndex, isTotalish: true, isDecoy: false)
            }
        }

        // ── £ 粘连修复：后缀共识 ────────────────────────────────────────────
        // Vision 会把小字号的 £ 直接读成一个**数字**并粘进金额：实测（WildReceipt £ 子集）
        // 同一张票上 `Total: 817.99` + `Cash: 617.99` —— 真值 £17.99，£ 一次被读成 8、
        // 一次被读成 6。字形分类器救不了它（字符已经是数字，不在触发面上）。
        //
        // 但这个错误自带指纹：**两个 mention 的原文只差第一个字符（且都是数字）**。
        // 两张不同金额恰好只差首位的概率极低（要求整数部分 ≥2 位再加两位小数），
        // 而 £ 粘连时「同一个真值 + 不同误读前缀」几乎必然产生这个形态 ——
        // 总额通常在票尾以不同标签（Total / Cash / Card）重复 2~3 次。
        //
        // 动作是**加候选，不改原值**：把共享后缀作为一个新 mention 补进列表
        // （進 anyOf 约束 + 确认卡片候选），绝不去改写或压制原有的两条 ——
        // 万一真是两笔恰好只差首位的金额，多出的候选最多是一颗没人点的胶囊，
        // 而改写错了就是错账。这与「宁可空着也不要假数据」一致：候选是给用户挑的，不是答案。
        var suffixSeen = Set<String>()
        var repaired: [MoneyMention] = []
        for a in out {
            guard a.raw.count >= 5, let first = a.raw.first, first.isNumber else { continue }
            let suffix = String(a.raw.dropFirst())
            // 后缀本身要still像钱：两位小数结尾 + 整数部分 ≥2 位（`X7.99` 对 `Y7.99`
            // 共享 `7.99` 太容易撞真价格，不修）。
            guard suffix.count >= 5, suffix.first?.isNumber == true,
                  let suffixValue = parseMoney(suffix),
                  suffix.icuRange(of: #"^\d{2,}[.,]\d{2}$"#, options: .regularExpression) != nil
            else { continue }
            // 找「只差首字符」的搭档：不同行、首位数字不同、后缀逐字符相同。
            let hasPartner = out.contains { b in
                b.lineIndex != a.lineIndex && b.raw.count == a.raw.count
                    && b.raw.first != a.raw.first && b.raw.first?.isNumber == true
                    && b.raw.dropFirst() == a.raw.dropFirst()
            }
            guard hasPartner else { continue }
            // 页面上已有这个值（比如第三处printed对了）就不用补。
            guard !out.contains(where: { abs($0.value - suffixValue) < 0.005 }) else { continue }
            guard suffixSeen.insert(suffix).inserted else { continue }
            repaired.append(MoneyMention(value: suffixValue, raw: suffix, label: a.label,
                                         lineIndex: a.lineIndex, isTotalish: a.isTotalish,
                                         isDecoy: false))
        }
        out.append(contentsOf: repaired)
        return out
    }

    /// 把 OCR 出来的数字串转成 Double。
    ///
    /// 难点是小数分隔符：欧洲小票写 `8,27`，英美写 `8.27`，还有 `1.234,56` 和 `1,234.56`。
    /// 规则：
    ///   ① 最后一个分隔符后面**恰好 1~2 位数字**才算小数点，否则整串当整数部分；
    ///   ② 整数部分里如果还有分隔符，那它们只能是千分位 —— **每一组都必须恰好 3 位**。
    ///
    /// ⚠️ 第 ② 条不是洁癖，是用来挡日期的。点号分隔的日期 `30.03.2019` 完全符合
    /// 「数字 + 分隔符」的形状，没有这条就会被解析成 `30032019`，然后：
    ///   · 它会作为一个候选胶囊出现在卡片上（用户点一下就记了三千万）；
    ///   · 更糟的是它进了 mention 列表却对不上 AI 的金额，接地校验于是误报
    ///     「这个金额是拼出来的」—— 一张本来全对的小票被标成可疑。
    /// `2019.03.30` 同理（会被读成 201903.30，还带两位小数，更难发现）。
    static func parseMoney(_ raw: String) -> Double? {
        // ⚠️ 四种空格一起剥，和 `moneyMentions` 的 `thousandsSpaces` 逐字同集 ——
        //    少剥一种（此前少了 U+202F，法语系统渲染的窄不间断空格）会让整个 token
        //    `Double(...)` 解析失败、返回 nil，等于把那笔钱从候选池里删掉。
        let s = raw.replacingOccurrences(of: " ", with: "")
                   .replacingOccurrences(of: "\u{00A0}", with: "")
                   .replacingOccurrences(of: "\u{202F}", with: "")
                   .replacingOccurrences(of: "\u{2009}", with: "")
        guard !s.isEmpty else { return nil }

        let separators = CharacterSet(charactersIn: ".,")
        let lastSep = s.rangeOfCharacter(from: separators, options: .backwards)?.lowerBound

        var head = s
        var tail = ""
        if let sep = lastSep {
            let decimals = s.distance(from: s.index(after: sep), to: s.endIndex)
            if decimals >= 1 && decimals <= 2 {
                head = String(s[s.startIndex..<sep])
                tail = String(s[s.index(after: sep)...])
            }
        }

        // 整数部分：要么没有分隔符，要么是标准千分位（首组 1~3 位，其余每组恰好 3 位）。
        let groups = head.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init)
        guard let first = groups.first, !first.isEmpty else { return nil }
        if groups.count > 1 {
            guard first.count <= 3, groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        }

        let normalized = groups.joined() + (tail.isEmpty ? "" : "." + tail)
        guard let value = Double(normalized), value.isFinite, value > 0, value < 1e9 else { return nil }
        return value
    }

    /// 还原「上标便士」。
    ///
    /// 电商网页（Amazon / eBay 这类）把便士渲染成**上标**：`£42²⁸`。
    /// Vision 会把它读成一个整数 **`£4228`** —— 拿真实 Amazon 购物车截图实测过，
    /// 而且**裁剪放大到 8× 也一样**，字符级 `boundingBox(for:)` 又只有词级粒度
    /// （`Vision.swiftinterface:291`，同一个词里每个字符返回的框完全相同）。
    /// 结论：**上标这个信息在 OCR 阶段就永久丢失了**，只能在文本层还原。
    ///
    /// 但不能无脑「最后两位当便士」—— 一张写着 `TOTAL £150` 的小票会被还原成 `£1.50`，
    /// 同样是 100 倍的错，只是方向相反。所以用一个**页面级**信号来判断：
    ///
    ///   这一页上只要有**任何一个**价格带着显式小数点（`£3.29`），
    ///   就说明这个页面是用显式小数渲染的 → 那些不带小数点的整数就是真的整数，不动它。
    ///   反之，全页的价格**一个小数点都没有** → 多半就是上标样式 → 还原。
    ///
    /// 实测：Amazon 购物车（`£4228` / `£2114`，全页无小数点）→ 还原成 42.28 / 21.14 ✅；
    /// 微信支付页（`¥38.00` 自带小数点）→ 不动 ✅；香港小票（`總計 711.5`，
    /// 金额前面没有货币符号）→ 根本不进入判断 ✅。
    ///
    /// ⚠️⚠️ **已知的、2026-08-16 PM 结案「接受」的一条**（原 §7-33，别再当成待修）：
    /// 页面级信号在**整页只有整数价的单价页**上不成立 —— 一张全页写着
    /// `TOTAL £150` / `£12` 这种只有整数的页面里，`£150` 会被当成上标便士还原成 `£1.50`。
    /// （下面 `hasExplicitDecimals` 那句的保护面只覆盖「页面上**至少还有一个**两位小数价格」的页，
    ///  ⛔ **单价页不在保护面内** —— 别把那句注释读成「这个反例已经被挡住了」。）
    ///
    /// **接受的依据是失败方向，不是「不会发生」**：
    /// 还原发生时 `changed = true`，确认卡片会**明说**「网页把便士印成了上标，金额是还原出来的，
    /// 确认一下」，**并把原值摆成候选**（`原文是 %@%@，没有便士`）——
    /// 所以它是「**错的，但不是静默的**」，用户在确认卡上一点就纠回来。
    /// 与 §7-31（3 位小数币种）/ §7-32（两个总额）两条拍板同一把尺：
    /// **失败方向必须落在「多一次点选」那一侧，⛔ 而不是「静默错数」。**
    /// ⚠️ 正因如此，历轮把它排除在「会静默记错数据的活 bug」清单之外是对的。
    /// ⛔ 想收窄它之前先想清楚代价：把页面级信号换成更严的判据会让 Amazon 购物车
    ///    那一族（全页无小数点、`£4228` = 真的 42.28）重新失守，而那一族是这个函数存在的理由。
    ///
    /// ⚠️ **字母记号里的 `$` 不还原**（下一版 · 截图发 Claude 那一轮核出来的毛病，方案 §2.3a 第 6 条）：
    /// `NT$285` / `HK$128` / `R$ 150` 里的 `$` 也匹配「符号后面紧跟数字」，上面那个「整页只有整数价」
    /// 的口子对台币是整类币种都开着的（台币平时没有小数），所以 `NT$285` 会变成 `NT$2.85`。
    /// 整数位还原现在跳过这样的匹配：`$` 前面紧挨着的那一串字母（向左取到非字母为止）**整串**是
    /// `CurrencyMarks.unambiguous` 里某个「字母 + `$`」记号的字母部分（NT、HK、R、US、CA、A、S、NZ、MX、CDN、AUS、CAN……，
    /// 以那张表为准，表里加了新的它自己跟着走）。别的字母串（`Was$4228`、`Tax$4228`、`TOTAL$4228`，识字吞掉空格后
    /// 粘在 `$` 前的词）照旧还原、照旧提醒。页面级信号 `hasExplicitDecimals` 和 ° 形态的还原都不受影响。
    /// ⚠️ 已知副作用：表里的 `US$` / `CA$` / `A$` / `S$` / `CDN$` 等后面的上标便士同样不再还原（静默按整数记）。
    /// ⚠️ **这一笔还盖不住的**（单测 `knownUncoveredShapesAreStillRestored` 钉着今天的样子）：
    ///   · `NT $285`（记号和 `$` 之间有空格）→ 照旧还原成 `NT $2.85`；
    ///   · 台湾 / 香港页上裸的 `$285` → 还原成 `$2.85`（前面没有字母，认不出是哪种元）；
    ///   · `TotalNT$285`（长词粘在记号前面）→ 字母串是 `TotalNT`、不在表里，还原成 `TotalNT$2.85`；
    ///   · 表里没有的写法（`NTD$285`、`TWD$285`）同样还原。
    ///
    /// - Returns: 还原后的文本，以及**是否真的改动过** —— 改动过要让确认卡片明说
    ///   「便士是我还原的」，因为这一步终究是个推断。
    static func normalizeSuperscriptPrices(_ text: String) -> (text: String, changed: Bool) {
        // 只处理「货币符号紧跟数字」的形态。裸数字（小票上的 `711.5`）不碰。
        // ¥ 刻意不在列：它既可能是 CNY（两位小数）也可能是 JPY（无小数），猜错代价太大。
        let pattern = #"([£$€])\s?(\d[\d.,]*\d|\d)"#
        guard let re = try? NSRegularExpression(pattern: pattern) else { return (text, false) }
        let ns = text as NSString
        let matches = re.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return (text, false) }

        // 页面级信号：有没有任何一个价格带着「小数点 + 恰好两位」。
        // ⚠️ 必须在 ° 还原**之前**、用原始文本的 match 计算：`€50°0` 在这里 digits 止于 °
        // （="50"），天然不计入 —— ° 形态还原出来的小数是推断产物，
        // 不能反过来当「这一页用显式小数渲染」的证据。
        let hasExplicitDecimals = matches.contains { m in
            let digits = ns.substring(with: m.range(at: 2))
            guard let sep = digits.lastIndex(where: { $0 == "." || $0 == "," }) else { return false }
            return digits.distance(from: digits.index(after: sep), to: digits.endIndex) == 2
        }

        var result = text
        var changed = false

        // ° 形态直还原：上标便士的第三种 OCR 形态（2026-08 拿本机 Amazon 购物车实测：
        // 页面印 `£50⁰⁰`，Vision 读成 `€50°0` —— 第一个上标 0 被认成 degree 符号）。
        // ° 夹在「货币符号+数字」中间本身就是上标铁证（正常价格里不可能出现 °），
        // 所以它**不受**页面级信号约束，° 的位置就是小数点的位置，整数部分恒为 ° 前的数字：
        //   · ° 后 1 位（`€50°0`）：° 本身是被误读的**第一个便士位的 0** → 便士 = "0"+尾数 → €50.00；
        //   · ° 后 2 位（`€50°49`）：便士已有两位，° 只是分隔噪音 → €50.49。
        // º（U+00BA，序数符号）是 topCandidates 里实测到的同型变体，一并容忍。
        // 价格外的 °（`220°C`）没有货币符号，不进匹配；° 后 0 位或 ≥3 位数字的不动（无便士可分）。
        if let degRe = try? NSRegularExpression(pattern: #"([£$€])\s?(\d{1,5})[°º](\d{1,2})(?!\d)"#) {
            let degNs = result as NSString
            for m in degRe.matches(in: result, range: NSRange(location: 0, length: degNs.length)).reversed() {
                let symbol = degNs.substring(with: m.range(at: 1))
                let head = degNs.substring(with: m.range(at: 2))
                let tail = degNs.substring(with: m.range(at: 3))
                let pence = tail.count == 1 ? "0" + tail : tail
                let restored = "\(symbol)\(head).\(pence)"
                guard let range = Range(m.range, in: result) else { continue }
                result.replaceSubrange(range, with: restored)
                changed = true
            }
        }

        // ⚠️ **这就是那道保护面，而它有一个已知的洞**：它只覆盖「页面上至少还有一个
        //    两位小数价格」的页 —— **整页只有整数价的单价页不在里面**（`TOTAL £150` → `£1.50`）。
        //    ⛔ 别把上面 doc 里那句「用页面级信号来判断」读成「那个反例已经被挡住了」。
        //    这条 2026-08-16 由 PM 结案为「接受」，依据与出口见本函数的 doc 注释。
        guard !hasExplicitDecimals else { return (result, changed) }

        // 整数位还原：在（可能已被 ° 还原过的）文本上重新匹配。
        // ° 还原出的 `€50.00` 带分隔符、过不了 allSatisfy(isNumber)，不会被二次还原。
        let ns2 = result as NSString
        // 「字母 + `$`」记号的字母部分（`NT`、`HK`、`R`、`US`……），取自 `CurrencyMarks.unambiguous`，不另抄一份。
        var letterDollarMarks = Set<String>()
        for entry in CurrencyMarks.unambiguous where entry.mark.hasSuffix("$") {
            let head = String(entry.mark.dropLast())
            if !head.isEmpty, head.allSatisfy({ $0.isASCII && $0.isLetter }) { letterDollarMarks.insert(head) }
        }
        let upperCase: ClosedRange<UInt16> = 0x41...0x5A
        let lowerCase: ClosedRange<UInt16> = 0x61...0x7A
        for m in re.matches(in: result, range: NSRange(location: 0, length: ns2.length)).reversed() {
            let symbol = ns2.substring(with: m.range(at: 1))
            let digits = ns2.substring(with: m.range(at: 2))
            // 只还原「纯数字、3~7 位」的：1~2 位没有便士可分；分隔符已在上面排除了整页。
            guard digits.allSatisfy(\.isNumber), (3...7).contains(digits.count) else { continue }
            // 字母记号里的 `$`（`NT$285`、`HK$128`、`R$ 150`）不是网页上标便士的版式，不还原。
            // 台币平时就没有小数，港币、巴西雷亚尔的价签也常是整数；不挡的话整页没有带两位小数的价格时
            // `NT$285` 会被还原成 `NT$2.85`，台湾的截图第一选择就是错的。
            // 判据：`$` 前面紧挨着的那一串字母（向左取到非字母为止）**整串**是 `letterDollarMarks`（取自
            // `CurrencyMarks.unambiguous`）里的一个。不是「前面有字母就跳过」：识字吞掉空格后粘在 `$` 前的词
            // （`Was$4228`、`Tax$4228`、`TOTAL$4228`，见 `CurrencyMarks.letterBoundedPattern` 的注释）要照旧还原、照旧提醒。
            if symbol == "$" {
                let dollarAt = m.range(at: 1).location
                var runStart = dollarAt
                while runStart > 0 {
                    let c = ns2.character(at: runStart - 1)
                    guard upperCase.contains(c) || lowerCase.contains(c) else { break }
                    runStart -= 1
                }
                let run = ns2.substring(with: NSRange(location: runStart, length: dollarAt - runStart))
                if letterDollarMarks.contains(run) { continue }
            }
            let cut = digits.index(digits.endIndex, offsetBy: -2)
            let restored = "\(symbol)\(digits[..<cut]).\(digits[cut...])"
            guard let range = Range(m.range, in: result) else { continue }
            result.replaceSubrange(range, with: restored)
            changed = true
        }
        return (result, changed)
    }

    /// 整页拒绝 —— 「这张截图根本不是付款页」的保守判定。
    ///
    /// 真实翻车样本 cc-overlay（基线评测 2026-08-09）：控制中心/快捷指令覆盖层污染的
    /// 截图，OCR 只读到『Network Provider 4G⇥100%』等 4 行系统 UI，而管线原本没有任何
    /// 拒绝闸门 —— 一路走到草稿、编造出 PLN 100.00（100 来自电池百分比，还借了
    /// decoyKeywords 里 `NET` 误中 `NETWORK` 的道）。正确行为是拒绝并引导重截。
    ///
    /// 三组条件必须**同时**成立才拒（宁可漏拒、不可误拒 —— 误拒等于把一笔真消费
    /// 挡在门外，比多弹一张烂草稿卡片贵得多）：
    ///  ① 系统状态栏/控制中心特征：某一行同时含蜂窝制式（3G/4G/5G/LTE，词边界，
    ///     避免误中 "4Gadgets" 这类店名）与百分比数字（电池），
    ///     或整行出现 "NETWORK PROVIDER"（运营商占位名）；
    ///  ② 全页无任何货币线索：没有一行 `lineLooksMonetary`，且 `currencyFromSymbols` 为空；
    ///  ③ 没有任何「像消费金额」的 mention：既没有带小数分隔符的，也没有 totalish 标签的。
    ///
    /// 带状态栏的**真付款页**不会被误拒：微信付款页有 ¥38.00（②③ 都不成立）、
    /// Amazon 购物车有 £/€（② 不成立）、香港小票有 168.00/711.5（③ 不成立）。
    ///
    /// - Returns: nil = 正常放行；非 nil = 拒绝原因（给诊断日志用的整句话）。
    static func nonPaymentCaptureReason(ocrText: String) -> String? {
        let lines = ocrText.components(separatedBy: .newlines)

        // ① 状态栏/系统 UI 特征
        let statusBarLine = lines.first { line in
            let u = line.uppercased()
            if u.contains("NETWORK PROVIDER") { return true }
            let hasCell = u.icuRange(of: #"(?<![A-Z0-9])(?:[345]G|LTE)(?![A-Z0-9])"#,
                                  options: .regularExpression) != nil
            let hasPercent = u.icuRange(of: #"\d{1,3}\s?[%％]"#, options: .regularExpression) != nil
            return hasCell && hasPercent
        }
        guard let trigger = statusBarLine else { return nil }

        // ② 全页无货币线索。⚠️ 这里走**宽**判据（见 lineHasWideCurrencyEvidence）——
        //    闸门的方向是「宁可漏拒」，与 moneyMentions 的噪音闸门正好相反。
        guard !lines.contains(where: lineHasWideCurrencyEvidence) else { return nil }
        guard currencyFromSymbols(in: ocrText).isEmpty else { return nil }

        // ③ 无任何像消费金额的 mention
        let mentions = moneyMentions(in: ocrText)
        let hasSpendLike = mentions.contains { m in
            m.isTotalish || m.raw.contains(".") || m.raw.contains(",")
        }
        guard !hasSpendLike else { return nil }

        return "疑似系统 UI 污染（\(trigger.trimmingCharacters(in: .whitespaces))），且全页无货币符号、无带小数金额、无总额标签"
    }

    /// 这一行有没有货币线索（符号或 ISO 代码）。
    ///
    /// ⚠️ `CharacterSet(charactersIn: "…zł")` 是个陷阱：它把字符串拆成**单个字符**的集合，
    /// 于是拉丁字母 `z` 自己就成了「货币符号」——「Pizza Margherita 2」会被判成货币行，
    /// 那个裸的 `2` 就此绕过噪音闸门混进候选。波兰币符号必须整体匹配。
    ///
    /// ⚠️ **只加不会撞进拉丁单词的字形**。这个函数有两个消费点，其中一个是
    /// `moneyMentions` 的噪音闸门（`hasCents || lineHasCurrency || …`）——
    /// 往里塞多字母缩写（"TL" / "RM" / "CAD" / "TRY"）会让 `BOTTLE` / `CONFIRM` /
    /// `CADBURY` / `PANTRY` 里的裸整数全部拿到进场券，那正是 §0.10 记的 cc-overlay
    /// 翻车模式。要放宽**拒绝闸门**请改 `lineHasWideCurrencyEvidence`，别改这里。
    static func lineLooksMonetary(_ line: String) -> Bool {
        // 单字形货币符号：非拉丁字形，不可能出现在英文单词里，加进来零撞形风险。
        // ₹ INR · ₺ TRY · ₫ VND · ₱ PHP · ฿ THB · ₪ ILS · ₴ UAH · ₦ NGN · ₸ KZT
        if line.rangeOfCharacter(from: CharacterSet(charactersIn: "£$€¥₤₩₽₹₺₫₱฿₪₴₦₸")) != nil { return true }
        // 带变音符的字母记号：**整体匹配、大小写形写全**（同 `ambiguousFallbacks` 那条纪律）。
        // `Kč` 两种形从前一个都没有，于是捷克付款页 `Platba dokončena / Částka ⇥ 250 Kč`
        // 实测 `moneyMentions` **全空** —— 标签 `Částka` 不在 `totalKeywords`、金额是整数
        // （捷克废除哈莱士后小票常是整数），噪音闸门把唯一正确的总额也丢了；后果就是
        // `isBoundedByDateLikePunctuation` 那块碑写的两条：`amountChoices` 空 ⇒ 防模型
        // 凭空做加法的 anyOf 约束静默关掉，`amountCandidates` 空 ⇒ 确认卡零可点候选。
        // ⚠️ 唯一会被多开一次门的是「以 KČ/ZŁ 开头的全大写词」，与既有 `ZŁ` 那支同级；
        // 撞形实测阴性：`Děkujeme za nákup` / `Účtenka 12` / `PŮJČKA 30` / `Kozlovice 12`。
        if line.contains("zł") || line.contains("ZŁ") || line.contains("Zł") { return true }
        if line.contains("Kč") || line.contains("KČ") { return true }
        let upper = line.uppercased()
        return ["GBP", "USD", "EUR", "CNY", "HKD", "JPY", "PLN", "RMB", "元", "圓", "円"]
            .contains { upper.contains($0) }
    }

    /// 拒绝闸门**专用**的、更宽的货币证据判据。
    ///
    /// 为什么要单独一份：`nonPaymentCaptureReason` 的纪律是「宁可漏拒、不可误拒 ——
    /// 误拒等于把一笔真消费挡在门外」，而 `lineLooksMonetary` 的纪律恰恰相反
    /// （它给裸整数开门，必须窄）。2026-08-15 实测的两张真付款页就卡在这个矛盾上：
    /// `Turkcell 5G 87% / Ödeme Başarılı / TOPLAM ⇥ 1234 TL` 与
    /// `Viettel 5G 78% / … / Số tiền ⇥ 12000 ₫` 都被判成「疑似系统 UI 污染」，
    /// 用户拿到的是「这张截图里没有付款信息」。
    /// 触发条件是四个同时成立：整数金额 + 币种记号不在表里 + 标签不命中 totalKeywords +
    /// 状态栏行同时有蜂窝制式和电量百分比 —— 目标市场（GBP/EUR/CHF）不受影响。
    ///
    /// ⚠️ 判据是**词边界**匹配不是 `contains`：`\bTL\b` 不会中 `BOTTLE`，
    /// 而 `contains("TL")` 会 —— 这条只在这里成立是因为这里只影响「拒不拒」，
    /// 多认一个记号最坏的结果是少拒一张图。
    static func lineHasWideCurrencyEvidence(_ line: String) -> Bool {
        if lineLooksMonetary(line) { return true }
        let upper = line.uppercased()
        // 前后都不是字母（数字算边界：`12000TL` 是合法版式，`\b` 会拒掉它）。
        return upper.icuRange(of: #"(?<![A-Z])(?:TL|RM|RP|KR|KČ|KC|LEI|ZL|"#
                           + #"CHF|SEK|NOK|DKK|ISK|CZK|HUF|RON|BGN|TRY|"#
                           + #"VND|THB|INR|IDR|MYR|PHP|SGD|AUD|NZD|CAD|"#
                           + #"BRL|MXN|ZAR|AED|SAR|ILS|KRW|TWD|CLP|COP|ARS|"#
                           + #"BHD|KWD|OMR|TND|JOD|LYD)(?![A-Z])"#,
                           options: .regularExpression) != nil
    }

    /// 数字紧挨着 `/ - :` 时，它属于日期或时间，不是金额。
    ///
    /// ⚠️ 但**前置的 `-` 要区别对待**，这里踩过一个很贵的坑：
    /// 微信 / 支付宝 / 银行明细都用负号表示支出（`-15.00`），一刀切地拒掉之后，
    /// **恰恰在这几种最常见的付款页上**：
    ///   · `amountChoices` 为空 → `constrainAmount` 变 false →
    ///     那个防止模型凭空做加法（63.42 那次）的 anyOf 约束**静默关掉**；
    ///   · `amountCandidates` 为空 → 确认时一个可点的候选都给不出来。
    /// 判据：`-` 前面还是数字才是日期/区间（`30-03-2019`、`10-15`）；
    /// 在行首、或前面是空白/货币符号，那就是个负号。
    private static func isBoundedByDateLikePunctuation(ns: NSString, range: NSRange) -> Bool {
        let bad = CharacterSet(charactersIn: "/:")
        if range.location > 0 {
            let before = ns.substring(with: NSRange(location: range.location - 1, length: 1))
            if before.rangeOfCharacter(from: bad) != nil { return true }
            if before == "-" {
                // 再往前看一格：数字 → 是日期/区间；否则是负号（支出），放行。
                if range.location >= 2 {
                    let twoBack = ns.substring(with: NSRange(location: range.location - 2, length: 1))
                    if twoBack.rangeOfCharacter(from: .decimalDigits) != nil { return true }
                }
            }
        }
        let end = range.location + range.length
        if end < ns.length {
            let after = ns.substring(with: NSRange(location: end, length: 1))
            if after.rangeOfCharacter(from: bad) != nil { return true }
            // 后面跟着 `-数字` 也是日期（`2019-03-30` 的头一段）。
            if after == "-", end + 1 < ns.length,
               ns.substring(with: NSRange(location: end + 1, length: 1))
                 .rangeOfCharacter(from: .decimalDigits) != nil { return true }
        }
        return false
    }

    /// 取同一行、数字左边的标签。`ReceiptOCR` 用 TAB 分列，所以优先按 TAB 切。
    private static func leftLabel(of line: String, before location: Int) -> String? {
        let ns = line as NSString
        guard location > 0 else { return nil }
        var head = ns.substring(to: location)
        if head.contains("\t") {
            // ⚠️ 把数字**左边的所有列拼起来**当标签，别只取紧邻那一列。
            //
            // 只取最后一列会被币种前缀吃掉语义标签：阿鲁巴小票的
            // `Cash⇥Afl. 10.00` 拆出来是 ["Cash", "Afl. "]，取最后一列得到 "Afl."，
            // 于是 `Cash` 这个**诱饵关键词丢了** —— 递出去的现金 10.00
            // 既没被挡在模型的候选之外，也会被摆到用户面前当可选项。
            let cols = head.components(separatedBy: "\t").filter {
                !$0.trimmingCharacters(in: .whitespaces).isEmpty
            }
            head = cols.joined(separator: " ")
        }
        let cleaned = head.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":：=*·-")))
        return cleaned.isEmpty ? nil : cleaned
    }

    /// 存在「标签像总额、金额还更大」的数字，而 AI 选的那个没有总额标签 → AI 大概率抓了行项目。
    static func betterLabelledTotal(mentions: [MoneyMention], current: Double) -> MoneyMention? {
        // ⭐ 铁证（财政 QR）先于**所有**启发式判据：它不是「更像总额」，是已知正确
        // （§0.13 实测 16/16 与 GT 一致、零错配）。只要它和当前值不是同一个数，
        // 就一定要说出来 —— 不看大小、也不看当前值落没落在总额行上。
        //
        // ⚠️ 这两道豁免是 2026-08-15 补的，各自都堵着一个**静默**失效：
        //  · 不看大小：OCR 把总额读**大**（61,00 → 81,00）时老写法一个字都不提；
        //  · 不看 `currentIsTotalish`：而「OCR 读错总额」的常态恰恰就是读错 TOTAL 那一行
        //    的数字 —— 于是 AI 照 prompt 选了 TOTAL 行、`currentIsTotalish` 成立、
        //    整条铁证通道在它自己的目标场景上零输出。从前的注释只推理了
        //    「铁证 == 主读」的等值情形（那一档由 `merging` 打标合并，本来就不会走到这里）。
        // ⛔ 别把**铁证**这两道豁免推广到非铁证：非铁证没有「已知正确」的背书，
        //    所以它照旧「只朝上看」（`> current`），且下面那道短路照旧在场。
        // ⚠️ **陈账纠正**（2026-08-15，§7-32 窄开时逐行核出来的）：这句注释从前写的是
        //    「短路挡的是『TOTAL DISCOUNT 比 TOTAL 大』这类噪音」——**那是假的**。
        //    `TOTAL DISCOUNT` 命中 `decoyPhrases` → `phraseDecoy` → `isTotalish == false`，
        //    当前值落在它上面时 `currentTotalish` 根本是空的，短路一次都没生效过；
        //    真正挡住那类噪音的是下面 filter 里的 `$0.isTotalish && !$0.isDecoy`。
        //    短路**真正**挡着的只有一档，见下面那段。
        if let ironclad = mentions.first(where: \.isIronclad),
           abs(ironclad.value - current) >= 0.005 {
            return ironclad
        }
        let currentTotalish = mentions.filter {
            abs($0.value - current) < 0.005 && $0.isTotalish
        }
        // §7-32 的**窄开**（2026-08-15，PM 拍板）：短路只保留「当前值落在一个
        // **总额级但被判成诱饵**的标签上」那一档；「同一页有两个不同值的
        // 总额级（且非诱饵）标签、AI 选了其中较小的那个」从此**亮疑点 + 另一个值进候选**。
        //
        // 为什么这一档可以开：走到这里说明两条 mention **都**过了
        // `isTotalish && !isDecoy` —— 也就是两行都印着真正的总额级标签
        //（`TOTAL` / `AMOUNT PAID` / `總計` …）却给出两个不同的数。这在票面上
        // 本身就是个矛盾，用户扫一眼就能裁决，而静默选小的那个 = 少记钱。
        // 失败方向是「多一次疑点 / 多一次点选」，不是静默错数。
        //
        // ⛔ **仍然不许推广的那一档**：`currentTotalish` 里一条非诱饵的都没有时
        //（如促销行 `TOTAL GIFT CARD ⇥ 40.00` —— 含 `TOTAL` 所以 `isTotalish`，
        // 又因 `GIFT CARD` 在 `promoLineKeywords` 里而 `isDecoy`）照旧沉默：
        // 那一档没有「两个都像总额」的背书，放开 = 拿假阳换假阴。
        // 反向测试 `IroncladTotalSuspicionTests.totalishDecoyLinesStayQuiet`
        // 钉的就是这一档。
        // ⚠️ 这里原来写的是 `withoutIroncladTheShortCircuitStands` —— **全仓不存在这个函数**
        //（2026-08-16 grep 复核：只有 `PROJECT.md` 与这一行两处援引它，都指向空）。
        // 防线一直在，陈的是名字。⛔ 引用测试名之前先 grep 一次，这是第二次踩了。
        //
        // ⛔ **另外两档也仍然短路**（两条都是本轮跑全量测试当场撞出来的，不是推理出来的）：
        //  ① 当前值就是**铁证**那个数 —— 铁证是已知正确的，没有任何启发式判据能反驳它。
        //     `FiscalQRTests.ironcladChosenStaysQuiet` 钉着：OCR 把 TOTAL 读成 75.01、
        //     QR 说 15.01、AI 选中了 15.01 —— 此时拿读错的 75.01 去劝用户改是纯倒退。
        //  ② 窄开这一支只认**主读**（见下面 filter 里的 `isAuxiliary`）。
        guard !currentTotalish.contains(where: \.isIronclad) else { return nil }
        let openedByTwoTotals = !currentTotalish.isEmpty
        if openedByTwoTotals, !currentTotalish.contains(where: { !$0.isDecoy }) {
            return nil
        }
        return mentions
            .filter {
                $0.isTotalish && !$0.isDecoy && $0.value > current + 0.005
                    // ⚠️ 补读通道（1.25× 重读 / 第二读）只在**窄开**这一支里被排除：
                    // 它存在的理由是「主读根本没读出来」时的天花板救援，拿它去反驳一个
                    // **已经落在总额行上**的主读值 = 用低置信度的第二读推翻第一读。
                    // 老那一支（当前值不在任何总额行上）照旧含补读，逐字节不变。
                    && (!openedByTwoTotals || !$0.isAuxiliary)
            }
            .max { $0.value < $1.value }
    }

    /// **3 位小数币种的事后重解释**（§7-31）：`12.500` 在 BHD/KWD/OMR/TND/JOD/LYD 上是
    /// 「12 第纳尔 500 菲尔」，而 `parseMoney` 把那个点当成千分位读成了 **12500**。
    ///
    /// ⛔ **不动 `parseMoney` 的通用判据**（那会伤别的币种：GBP 的 `12.500` 就是一万二千五）。
    /// 也不把币种裁定前移 —— 币种在 **AI 之后**才定，而 `amountChoices`（模型的 anyOf）
    /// 在 **AI 之前**就要出结果；前移会动整条证据议会，并塌掉
    /// `TransactionAIAnalyzer.swift:181` 那条「模型能选的 = 用户能选的」不变量。
    /// 所以这里只做**事后**动作：**值一个字不动**，加一个候选、亮一个疑点 ——
    /// 与「弹劾成立也永远默认翻转 + 必亮疑点 + 原币种做候选」同一条哲学：绝不静默改写。
    /// 方向上这是「多一次疑点 / 多一次点选」，不是「静默错数」。
    ///
    /// 判据与钱包侧（`WalletAmountParser.decode` 第 ④ 条）是**同一个函数**
    /// （`MinorUnitReading.trailingGroupIsDecimal`），⛔ 别在这里抄第二份。
    ///
    /// - Returns: 另一种读法的值 + 它在票面上的原始串（`12.500`，用来在疑点里点名
    ///   **纸上印着的那一串**，而不是 App 自己算出来的数）；不适用时 nil。
    static func minorUnitAlternative(mentions: [MoneyMention],
                                     amount: Double,
                                     currency: String) -> (value: Double, raw: String)? {
        let units = MoneyRounding.minorUnits(currency)
        guard let source = mentions.first(where: {
            abs($0.value - amount) < 0.005
                && MinorUnitReading.trailingGroupIsDecimal(token: $0.raw, minorUnits: units)
        }) else { return nil }
        // 两种读法只差「最后 3 位是不是小数」——所以另一种读法恒等于 ÷1000。
        // 走 `MoneyRounding.round` 而不是裸除：抹掉浮点尾巴的算式全仓只许有那一个。
        let alternative = MoneyRounding.round(amount / 1000, decimals: units)
        guard alternative > 0 else { return nil }
        return (alternative, source.raw)
    }

    /// 「这个数字有多像要记的那笔钱」：总额标签 +3，诱饵标签 −3，越靠后的行略微加分
    /// （总额通常印在底部）。
    ///
    /// 铁证 +10：它不是「更像总额」，而是**已知正确**，必须压过 `3 + 任意行位分`
    /// （行位分每行 0.01，得有 700 行才追得上，实拍小票不存在）。
    static func totalLikelihood(_ m: MoneyMention) -> Double {
        var s = 0.0
        if m.isTotalish { s += 3 }
        if m.isDecoy { s -= 3 }
        if m.isIronclad { s += 10 }
        s += Double(m.lineIndex) * 0.01
        return s
    }

    static func amountCandidates(mentions: [MoneyMention], current: Double) -> [DraftCandidate] {
        func score(_ m: MoneyMention) -> Double { totalLikelihood(m) }

        var seen = Set<String>()
        var ranked: [DraftCandidate] = []

        // 当前值永远在第一位（选中态由卡片自己画）。
        let currentKey = formatAmount(current)
        seen.insert(currentKey)
        ranked.append(DraftCandidate(value: currentKey, display: currentKey,
                                     evidenceZH: "当前", evidenceEN: "current"))

        // **两级制**：主读候选先排满，补读候选只补剩余的空位。
        // 理由（§0.13 评测实证）：补读与主读同权竞排时，PT 语料 Top-3 从 92.1% 掉到
        // 90.0% —— 补读噪音会把主读的正确答案挤出前 3。补读的使命是救「主读没读出来」
        // 的天花板（anyOf 池不分级、全都在），不是抢排名。
        // 当前值是 0（= 存不下去的草稿，见 audit 的 A0 分支）时，诱饵行也放进来：
        // 「余额 £1,234.56」当然不是这一笔的金额，但它是这张图上**唯一**的数字 ——
        // 摆一个可以点、点完再改，好过摆一条只有「0.00」的死候选条。
        // ⛔ 只在这一档放宽：正常草稿上放行诱饵会把「Cash 10.00」摆到阿鲁巴那张票上。
        let allowDecoys = current == 0
        let tiers = [mentions.filter { !$0.isAuxiliary }, mentions.filter(\.isAuxiliary)]
        for tier in tiers {
            for m in tier.sorted(by: { score($0) > score($1) }) {
                let key = formatAmount(m.value)
                guard !seen.contains(key) else { continue }
                guard allowDecoys || !m.isDecoy || m.isTotalish else { continue }   // 明确的诱饵行不进候选
                seen.insert(key)
                // 证据词：铁证走专用措辞。裸标签 "QR" 会在卡片上变成「QR 61.00」，
                // 而纸面上并没有一行叫 QR —— 用户会低头去找一个不存在的东西。
                // ⚠️ `m.label` 是**小票上印着的字**，不是文案：走 `AuditText.data`，
                // 它在任何语言下都原样显示，绝不会被拿去查译文表。
                ranked.append(DraftCandidate(
                    value: key, display: key,
                    evidenceZH: m.isIronclad ? "财政 QR" : m.label.map(AuditText.data),
                    evidenceEN: m.isIronclad ? "fiscal QR" : m.label.map(AuditText.data)))
                if ranked.count >= 4 { break }
            }
            if ranked.count >= 4 { break }
        }
        return ranked
    }

    /// 把**铁证**金额（财政 QR 的 `O:` 字段，见 `ReceiptOCR.DeepReadResult.fiscalQRTotal`）
    /// 并进 mention 列表。
    ///
    /// ⚠️ 是「合并」不是「追加」：OCR 读对的时候，铁证和主读**本来就是同一个数**。
    /// 拆成两条会同时坏三处 —— 同一个金额在候选池里占掉两格；`betterLabelledTotal`
    /// 挑中的是没打铁证标记的那条；而 AI 恰好选中这个值时，主读那条要是没落在
    /// 总额行上（`isTotalish == false`），`currentIsTotalish` 的短路就失效，
    /// 于是对着一个**已经被铁证确认**的金额报「小票上 TOTAL 那行是 …」。
    ///
    /// 主读里已有同值 → 就地打标，并补上 `isTotalish`（QR 的 `O:` 按定义就是含税总额，
    /// 哪怕它在纸上恰好落在一行没有标签的位置）；一条都没有（OCR 把这个数读错了 ——
    /// 这正是铁证存在的意义）→ 追加一条。
    static func merging(ironcladTotal value: Double, into mentions: [MoneyMention]) -> [MoneyMention] {
        var out = mentions
        var merged = false
        for i in out.indices where abs(out[i].value - value) < 0.005 {
            // 同时**摘掉** isAuxiliary：两级制是用来压住补读噪音的，而这个值已经被
            // 一条不经过 OCR 的通道确认过，不是噪音。留着它，`amountCandidates` 会把
            // 铁证压到主读之后 —— 主读没读出总额的那张票（补读救回来的那种）正好是
            // 最需要它排第一的一张。
            out[i] = MoneyMention(value: out[i].value, raw: out[i].raw, label: out[i].label,
                                  lineIndex: out[i].lineIndex, isTotalish: true,
                                  isDecoy: out[i].isDecoy, isAuxiliary: false,
                                  isIronclad: true)
            merged = true
        }
        guard !merged else { return out }
        // lineIndex 0 是个占位（这个值根本不在纸上）——排序不靠它，靠 isIronclad 的 +10。
        out.append(MoneyMention(value: value, raw: formatAmount(value), label: "QR",
                                lineIndex: 0, isTotalish: true, isDecoy: false,
                                isIronclad: true))
        return out
    }

    /// 把补读通道的文本解析成**打了 isAuxiliary 标记**的 mention，只保留主读没有的值。
    ///
    /// 补读文本是「未经版面重建」的逐行输出（1.25× 重读 / DocRequest transcript），
    /// 标签照常从行内取（`Amt Due £26.83` 的补读常常连标签一起修好）。
    /// 上标便士还原同样要做 —— 补读和主读必须过同一套归一化。
    static func auxiliaryMentions(primary: [MoneyMention], auxTexts: [String]) -> [MoneyMention] {
        var out: [MoneyMention] = []
        for aux in auxTexts {
            let (normalized, _) = normalizeSuperscriptPrices(aux)
            for m in moneyMentions(in: normalized) {
                guard !primary.contains(where: { abs($0.value - m.value) < 0.005 }),
                      !out.contains(where: { abs($0.value - m.value) < 0.005 }) else { continue }
                var flagged = m
                flagged.isAuxiliary = true
                out.append(flagged)
            }
        }
        return out
    }

    static func formatAmount(_ v: Double) -> String {
        String(format: "%.2f", v)
    }

    /// AI 整条失败时（模型没就绪 / 护栏 / 上下文超长）的兜底草稿：**不问 AI**，
    /// 纯靠版面启发式从 OCR 文本里凑一份。
    ///
    /// 为什么值得做：今天 AI 一失败这一笔就白截了 —— 用户看到一条红色横幅，
    /// 付款页已经翻过去了，只能凭记忆事后补。有了这份兜底，卡片照样弹出来，
    /// 金额多半已经是对的（总额行的标签是最强的信号，和 AI 无关），
    /// 每一格都摆着候选，改一下就能存。
    ///
    /// 它**不假装自己准**：调用方会把 `aiFailed: true` 传给 `audit`，卡片直接进 Tier 2、
    /// 顶部挂错误横幅。这是「给个起点」，不是「替代 AI」。
    static func heuristicDraft(ocrText: String, fallbackCurrency: String = "GBP") -> TransactionDraft {
        let mentions = moneyMentions(in: ocrText)
        let amount = mentions
            .filter { !$0.isDecoy || $0.isTotalish }
            .max { totalLikelihood($0) < totalLikelihood($1) }?
            .value ?? 0

        let merchant = merchantCandidates(ocrText: ocrText, current: "")
            .first?.value ?? ""

        let currency = currencyFromSymbols(in: ocrText).first ?? fallbackCurrency

        let date = printedDates(in: ocrText).first
            .flatMap { TransactionDraft.parseAIDate($0) } ?? Date()

        return TransactionDraft(amount: amount,
                                currency: currency,
                                merchant: merchant,
                                categoryName: "Uncategorized",
                                date: date)
    }
}

// MARK: - 商户 / 分类 / 币种 / 日期的候选

extension DraftAudit {

    /// 付款状态只按归一化后的整串匹配，避免误伤「Paid Coffee」等真商户。
    private static let paymentStatusMerchants: Set<String> = [
        "支付成功", "付款成功", "交易成功", "支付完成", "已支付",
        "payment complete", "payment successful", "paid", "done", "completed", "success"
    ]

    /// 状态词首尾常带的装饰（「支付成功！」「✓ Payment Complete」「（已支付）」）：
    /// 只在**整串比对之前**从两端剥掉，⛔ 不碰中间 —— `Success! Bakery` 仍是一家店。
    private static let statusEdgeDecoration = CharacterSet.punctuationCharacters
        .union(.symbols)
        .union(.whitespacesAndNewlines)
        // 变体选择符与零宽连接符（U+FE0E / U+FE0F / U+200D）：`✔️`、`☑️` 这类 emoji 序列的尾巴不是 symbol，
        // 不并进来 `trimmingCharacters` 会剥到 VS16 就停，「✔️ Payment Complete」认不成状态词
        //（2026-10-13 审查在宿主逐字镜像实测；OCR 很少出 VS16，模型输出可能带）。
        .union(CharacterSet(charactersIn: "\u{FE0E}\u{FE0F}\u{200D}"))

    /// 商户名不可用：空、"none"、太短、付款状态，或者根本没有字母/汉字。
    static func isUnusableMerchant(_ name: String) -> Bool {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t.lowercased() == "none" || t.count < 2 { return true }
        let normalized = t.folding(options: [.caseInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: statusEdgeDecoration)
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if paymentStatusMerchants.contains(normalized) { return true }
        return t.rangeOfCharacter(from: .letters) == nil
    }

    /// 商户名几乎总是印在小票最上面几行，直接把前几行当候选。
    static func merchantCandidates(ocrText: String, current: String) -> [DraftCandidate] {
        var out: [DraftCandidate] = []
        var seen = Set<String>()

        let cur = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !isUnusableMerchant(cur) {
            seen.insert(cur.lowercased())
            out.append(DraftCandidate(value: cur, display: cur, evidenceZH: "当前", evidenceEN: "current"))
        }

        for line in ocrText.components(separatedBy: .newlines).prefix(8) {
            // 带钱的行是行项目（`avocado salad  88.00`），不是店名 ——
            // 必须整行判断：按 TAB 切完之后左边那一列自己是不含数字的，只看列会漏。
            guard moneyMentions(in: line).isEmpty else { continue }

            // 一行里可能有好几列。**先把每一列都过一遍筛子，再在合格的里面挑最长的** ——
            // 不能先挑最长再筛：真实小票第一行常是「明星海鮮酒家（北角）\tTel: 2570 1234」，
            // 电话那一列更长，先挑长的就会把整行判死，店名反而丢了。
            let best = line.components(separatedBy: "\t")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { column in
                    guard !isUnusableMerchant(column), column.count <= 40 else { return false }
                    // 数字占比过半的是金额/电话/单号，不是店名。
                    let digits = column.filter { $0.isNumber }.count
                    return Double(digits) / Double(column.count) < 0.5
                }
                .max { $0.count < $1.count } ?? ""
            guard !best.isEmpty else { continue }
            guard seen.insert(best.lowercased()).inserted else { continue }
            out.append(DraftCandidate(value: best, display: best,
                                      evidenceZH: "原文", evidenceEN: "from text"))
            if out.count >= 4 { break }
        }
        return out
    }

    /// - Parameter aiSuggestion: AI 原本给的分类。§0.8 ⑤ 规则优先对调后 `current` 可能已是
    ///   规则值，AI 的原值从这里进来、以「AI 建议」的身份做成候选。
    ///
    /// 为什么在这一层拼接而不是在 intent 层：候选的采集、去重、封顶和证据标签
    /// （「当前/你的规则/AI」）全部住在 DraftAudit 里，这里加一个入参是唯一不产生
    /// 第二份拼接逻辑的位置 —— 而且 `.list` 档和卡片档读的是同一份 `audit.candidates`，
    /// 在这里改一处，两种形态自动一致，还能离线单测（intent 层拼接三者皆失）。
    static func categoryCandidates(current: String,
                                   ruleSuggestion: String?,
                                   aiSuggestion: String? = nil,
                                   known: [String]) -> [DraftCandidate] {
        var out: [DraftCandidate] = []
        var seen = Set<String>()

        func push(_ name: String, zh: AuditText?, en: AuditText?) {
            let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, t != "Uncategorized", seen.insert(t).inserted else { return }
            out.append(DraftCandidate(value: t, display: t, evidenceZH: zh, evidenceEN: en))
        }

        // 当前值：被规则对调过（== 规则值）就标「你的规则」，否则还是 AI 的原值、标「AI」。
        if let rule = ruleSuggestion, rule == current {
            push(current, zh: "你的规则", en: "your rule")
        } else {
            push(current, zh: "AI", en: "AI")
        }
        // 对调后 AI 的原值降级成一个可点的候选；和 current 相同（没对调）时被 seen 去重。
        if let ai = aiSuggestion { push(ai, zh: "AI 建议", en: "AI suggested") }
        if let rule = ruleSuggestion { push(rule, zh: "你的规则", en: "your rule") }
        for name in known { push(name, zh: nil, en: nil) }
        // 封顶 9：v7 默认九家店（`DefaultShops`），封 8 会让按名字排第九的那家（Travel · 出行）在 AI 失败卡上点不到（T-NOTES ⑤-4）
        return Array(out.prefix(9))
    }

    /// **只属于识别链路**的补充记号：本身有歧义，但这条路上有明确的兜底裁定。
    ///
    /// ⛔ **别把它并进 `CurrencyMarks.unambiguous`** —— 钱包自动化那条路对同一批记号的
    /// 纪律**正好相反**：它**弃权**（`WalletAmountParser.inferCurrency` 返回 nil，
    /// 把裁定权交还给「参数 > 推断 > 主币种」），因为那条路**没有确认卡片**、
    /// 猜错就是静默错账。这条路上每一个判定都会经过确认卡片，猜错至多多一次点选，
    /// 所以宁可给个起点。**两条路方向不同，判据各写各的**（OPTIMIZATION §0.24-⑥）。
    ///
    /// ⚠️ `¥` 硬默认 CNY 是 §0.10 定下的：手工表判 CNY，JPY 由 DataDetector 的页面语言
    /// 信号裁决（`yenFamily`）。裸 `$` 同理横跨 USD/CAD/AUD/…，这里一贯默认 USD。
    /// **这两条本轮一个字没动**，各有测试钉着。
    ///
    /// ⚠️⚠️ **一个字母记号的大小写形必须成对写进表里** —— `CurrencyMarks.scan` 的
    /// `contains` 是**大小写敏感**的，而波兰财政小票（`PARAGON FISKALNY`）与捷克 POS 票的
    /// 常态版式是全大写、印的是 `ZŁ` / `KČ`。只登记小写形时实测：整页 `SUMA PLN⇥45,00 ZŁ`
    /// + AI 答 GBP → 符号集为空 → 落到 `decideCurrency` 分支③吃 AI 的猜测，得到
    /// **(GBP, certain:false)、候选池只有 `["GBP"]`、币种疑点 0 条**
    /// （纸质小票没有域名，audit 那条 else-if 链一支都接不住）。首字母大写形 `Zł` 同档，一并登记。
    ///
    /// ⛔ **别改成把 `CurrencyMarks.scan` 整体大小写不敏感**：那张表是**共享**的，
    /// 钱包自动化那条路（纪律相反、没有确认卡）会跟着变，且 `C$`/`A$`/`S$`/`CHF`
    /// 这些短记号一旦大小写无关，撞形面无法评估。
    /// ⛔ **也别把无变音符形 `ZL` / `KC` 塞进来。** 注意理由已经变了：`scan` 现在对全 ASCII
    /// 字母记号走词边界，`KOZLOVICE` / `MUZLA` 那类**词内**撞形确实不会再发生（实测）——
    /// 但**孤立的两字母 ASCII token** 会：加进去之后 `TICKET KC 12` / `SEAT 12 KC` /
    /// `MODEL ZL 500` / `REF ZL 88` 全部变成 `certain = true` 的币种铁证（实测）。
    /// `ZŁ` / `KČ` 带变音符，结构上不可能出现在这类噪音里，这才是它们能进这张表的理由。
    /// （`lineHasWideCurrencyEvidence` 敢收 `ZL|KC`，是因为它只影响「拒不拒」，
    /// 多认一个记号最坏只是少拒一张图 —— 判据不同，别照抄。）
    static let ambiguousFallbacks: [(mark: String, iso: String)] = [
        ("zł", "PLN"), ("Zł", "PLN"), ("ZŁ", "PLN"),
        ("Kč", "CZK"), ("KČ", "CZK"),
        ("CHF", "CHF"),
        ("¥", "CNY"), ("$", "USD"),
    ]

    /// 只在**事后校验**里用的符号 → ISO 映射 = 共享的无歧义记号 + 本链路的歧义兜底。
    /// ⚠️ 绝对不要把这张表塞进 AI 的 prompt —— `TransactionAIAnalyzer.swift:175` 记录过：
    /// 列了对照表之后模型会把荷兰小票判成 PLN，例子本身成了干扰源。
    ///
    /// ⛔ **无歧义那一半住在 `CurrencyMarks.unambiguous`，别在这里另抄一份** ——
    /// 「表不全 = 判错且判成铁证」的完整教训、以及本轮补进去的 `SG$` / `EC$` / `WS$` / `BS$`
    /// 与九个非拉丁单字形，都记在那个文件的注释里。
    static var currencySymbolMap: [(mark: String, iso: String)] {
        CurrencyMarks.unambiguous + ambiguousFallbacks
    }

    /// 文本里出现过哪些币种（按符号/代码判断）。机制在 `CurrencyMarks.scan`
    /// （长记号优先 + 吃掉已匹配的部分；⛔ 别在这里重写一遍）。
    static func currencyFromSymbols(in text: String) -> [String] {
        CurrencyMarks.scan(text, table: currencySymbolMap)
    }

    /// 「E50.00」签名（§0.10 一期）：金额形状的数字（两位小数结尾）紧贴着一个**孤立
    /// 字母**开头 —— £/€ 被 Vision 丢成字母（`Subtotal E50.00`、广告行 `E10` 同源，
    /// 2026-08-09 探针实测）后留下的痕迹。
    /// 约束刻意收紧：
    ///   · 字母前不能还是字母（`ITEM 12.50` 的 `M` 不算 —— 那是单词结尾，不是被吃的符号；
    ///     真被吃的符号总是独立的一个字形）；
    ///   · 必须两位小数结尾（`EH14`、`Vi349` 这类型号/邮编不带小数，天然出局）。
    static func hasLetterGluedAmount(in text: String) -> Bool {
        text.icuRange(of: #"(?<![A-Za-z])[A-Za-z]\d{1,7}[.,]\d{2}(?!\d)"#,
                   options: .regularExpression) != nil
    }

    /// 页面地区证据：域名后缀 → 该地区的记账币种。
    ///
    /// ⚠️ 两个用途，都**不改写符号铁证**、也不要把它升级成独立的币种来源
    /// （域名说明网站的地区，不说明这一笔的币种 —— 在 .co.uk 网站上照样能买美元计价的东西）：
    ///   · 符号线索**冲突**时作消歧（`decideCurrency` 分支②）：两种符号并存 ⇒ 必有一个
    ///     是 OCR 误读，此时它才有资格挑出「哪个符号更可信」；
    ///   · 符号**唯一**但与域名矛盾时（H4b，`audit` 币种段）：判定值不动，只追加疑点
    ///     并把域名币种做成候选 —— 全页 £ 被统一误读成 € 时没有冲突可消，矛盾本身要亮出来。
    /// 刻意只匹配小写（域名总是小写；句号粘连的句首是大写，`items.It` 不会误中）。
    /// §0.10 一期扩表：日/中/港 + 欧洲非欧元区。`.co.jp` / `.com.hk` / `.com.cn` 不必单列 ——
    /// 正则在第一段（co/com）失配后会在第二个点上重试，`jp`/`hk`/`cn` 照样命中。
    static let regionTLDCurrency: [String: String] = [
        "co.uk": "GBP", "uk": "GBP",
        "ie": "EUR", "de": "EUR", "fr": "EUR", "it": "EUR", "es": "EUR",
        "nl": "EUR", "at": "EUR", "be": "EUR", "fi": "EUR", "pt": "EUR",
        "jp": "JPY", "cn": "CNY", "hk": "HKD",
        "pl": "PLN", "cz": "CZK", "ch": "CHF",
        "se": "SEK", "dk": "DKK", "no": "NOK",
    ]

    /// 文本里命中的所有地区后缀（原文形态、按出现顺序、不去重）。
    /// H4b 的疑点文案要引用「页面上印的那个后缀」（.co.uk），所以把原文留下来。
    /// 模式从 `regionTLDCurrency` 的键**派生**（长键优先，保证 `co.uk` 赢过 `uk`）——
    /// 手写两份清单在 §0.10 扩表时已经差点漂移过一次。
    static func regionalTLDHits(in text: String) -> [(suffix: String, iso: String)] {
        let alternatives = regionTLDCurrency.keys
            .sorted { $0.count > $1.count || ($0.count == $1.count && $0 < $1) }
            .map { NSRegularExpression.escapedPattern(for: $0) }
            .joined(separator: "|")
        guard let re = try? NSRegularExpression(
            pattern: #"\.("# + alternatives + #")(?![A-Za-z])"#) else { return [] }
        let ns = text as NSString
        return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            let suffix = ns.substring(with: m.range(at: 1))
            guard let iso = regionTLDCurrency[suffix] else { return nil }
            return (suffix, iso)
        }
    }

    /// 文本里的域名后缀指向哪个币种。多个后缀不一致（既有 .co.uk 又有 .de）时返回 nil。
    static func regionalCurrencyHint(in text: String) -> String? {
        let hints = Set(regionalTLDHits(in: text).map(\.iso))
        return hints.count == 1 ? hints.first : nil
    }

    /// ¥ 符号的两个法定归属（§0.10）：手工表硬默认 CNY，DataDetector 按页面语言裁决。
    /// $ 家族刻意**不设**对应物 —— Apple 对 $ 恒判 USD（region 提示都扳不动，Mac 实测），
    /// 类内没有可用的语言信号，HK$/NT$/A$ 这些长符号本身就无歧义。
    static let yenFamily: Set<String> = ["CNY", "JPY"]

    /// Apple DataDetector 票的归一：大写、去重、只留合法 ISO（保序）。
    /// `nil`（没跑检测）与 `[]`（跑了、零匹配）在 `audit` 里语义不同，这里保留区分交调用方。
    static func normalizedAppleVotes(_ votes: [String]?) -> [String] {
        var out: [String] = []
        for vote in votes ?? [] {
            let c = vote.uppercased()
            if isKnownCurrencyCode(c), !out.contains(c) { out.append(c) }
        }
        return out
    }

    // MARK: 币种证据议会（§0.10 二期；三期加入 glyph 家族）
    //
    // 决策树骨架（decideCurrency 的 ①②③ 分支）不动，在分支上加一层「议会」：
    // 独立信号家族对币种投票，票值两档（强 1.0 / 弱 0.5），on-image（印在图上）
    // 与 off-image（账本派生）严格区分 —— 哲学红线：「印在图上的证据优先」精化为
    // 「弹劾需 ≥1 个 on-image 家族、纯账本历史永不单独翻案」（OPTIMIZATION.md §0.10）。
    // 三期：路线①字形分类器按二期预留的接线板挂进来 —— 第五家族 glyph
    // （on-image 强票，候选档 0.70~0.95 的分类结果；≥0.95 档直接改写文本、不走票）。

    /// 议会的一票。
    struct CurrencyCouncilVote: Sendable, Equatable {
        enum Family: String, Sendable {
            case tld        // 页面域名后缀（既有 regionalCurrencyHint）
            case script     // 页面文字系统（假名 / 简繁汉字）
            case decimal    // 小数写法（逗号=欧陆、点=英伦）—— 只在 £↔€ 之争里计票
            case history    // 商户币种记忆（账本实时派生，唯一的 off-image 家族）
            case glyph      // 符号字形分类器（§0.10 三期，像素级证据，on-image）
        }
        let family: Family
        let code: String
        let weight: Double
        /// 证据是否印在图上。弹劾门槛二靠它：纯账本票永不单独翻案。
        let onImage: Bool
    }

    // ── 议会常量表（写死成显式常量，测试逐一钉住）─────────────────────────────
    /// 强票：TLD / script / history。
    static let councilStrongVote: Double = 1.0
    /// 弱票：decimal —— 它只是弹劾计票里的加重砝码 / 真 € 页面的护城河，永不单独告发。
    static let councilWeakVote: Double = 0.5
    /// 弹劾门槛一：替代币种票力 ≥ 2.0（≥2 个独立强家族一致；decimal 0.5 永远凑不满缺口）。
    /// 门槛二：替代币种至少一张 **on-image** 票（结构条件，见 councilImpeachment）。
    /// 门槛三：铁证自身票力 == 0（任何一个家族支持铁证即维持，含 decimal 的 0.5）。
    static let impeachmentMinimumTally: Double = 2.0
    /// 弹劾只适用于**已知字形混淆类** £↔€（Vision conf=1.00 的自信误读，§0.9 取证）。
    /// ¥/$ 刻意不在此表：它们是「家族类」—— 符号本身不指定国别，走类内裁决而非弹劾。
    static let glyphConfusionAlternate: [String: String] = ["GBP": "EUR", "EUR": "GBP"]
    /// $ 家族的法定成员（裸 $ 的类内席位）。CNY 不在列：$ 永远不是人民币的符号。
    static let dollarFamily: Set<String> = ["USD", "HKD", "TWD", "AUD", "CAD"]

    /// script 家族的字符级门槛。
    /// 假名 ≥2 = 日文页铁判（平假名 U+3040-309F + 片假名 U+30A0-30FF，中文页零假名）。
    static let scriptKanaMinimum = 2
    /// 汉字 ≥4 才请 NLLanguageRecognizer —— 防 OCR 噪声：波兰小票凭空冒出一两个汉字的
    /// 历史教训（真实发生过），两三个杂字不足以断言这是中文页。
    static let scriptHanMinimum = 4
    /// zh-Hans 概率下限。低于它弃权 —— 短文本上 recognizer 本来就不可靠
    /// （NLLanguageRecognizer.h 自己的注释这么说），宁可不投不可乱投。
    static let scriptHansConfidenceFloor = 0.6

    /// script 家族：页面文字系统 → 币种票。**字符级判据优先**，recognizer 只做简繁裁决。
    ///
    /// 判定顺序（2026-08-09 Mac 探针逐条实测，scratchpad scriptprobe）：
    ///   ① 假名 ≥2 → JPY。字符级铁判：recognizer 在「FamilyMart 渋谷店\nレシート」这类
    ///      混排短文本上会给出 en=1.00 的荒唐答案，假名本身才是靠得住的证据。
    ///   ② 汉字 ≥4 → 受约束 NLLanguageRecognizer 做简繁裁决，约束集
    ///      [zh-Hans, zh-Hant, ja, en]（languageConstraints，iOS 12+，已对
    ///      iPhoneOS26.5.sdk NLLanguageRecognizer.h:50 核实）：
    ///        · zh-Hans > 0.6 → CNY（微信/支付宝页实测 0.85~0.95，远超线）；
    ///        · zh-Hant → **弃权**：繁体是 HKD/TWD/CNY 三分天下，硬猜必错其二；
    ///        · en → **永不投票**：en 在约束集里只当「垃圾桶」——拉丁为主、混几个
    ///          汉字杂讯的页面（波兰小票 +5 个 OCR 噪声汉字实测 en=1.00）落到它头上
    ///          而不是被硬塞进某个 CJK 桶；真英文页（爱尔兰 € 小票）更不能因语言投票。
    ///   ③ 其余（汉字 <4 / 概率不过线）→ 弃权。
    static func scriptCurrencyVote(in text: String) -> String? {
        var kana = 0, han = 0
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x3040...0x30FF: kana += 1
            case 0x4E00...0x9FFF: han += 1
            default: break
            }
        }
        if kana >= scriptKanaMinimum { return "JPY" }
        guard han >= scriptHanMinimum else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.simplifiedChinese, .traditionalChinese, .japanese, .english]
        recognizer.processString(text)
        let hypotheses = recognizer.languageHypotheses(withMaximum: 4)
        if (hypotheses[.simplifiedChinese] ?? 0) > scriptHansConfidenceFloor { return "CNY" }
        return nil
    }

    /// decimal 家族：金额的小数分隔符形态。逗号小数（`14,21`）→ 欧陆（EUR 票）、
    /// 点小数（`50.00`）→ 英伦（GBP 票）。混用或全无 → 弃权。
    /// 只看「货币符号紧邻的金额」和「行内独立的两位小数金额」。
    ///
    /// ⚠️ 右界必须是 `(?![\d.,])(?!\s?%)`，不是 `(?!\d)`。原来只拒「右边还是数字」时，
    /// **点号日期与百分比会自己投出 dot 票**：`Datum 30.03.2019` 里 `30` `.` `03` 整体命中
    /// （右边是 `.`，老的 `(?!\d)` 放行），`100.00%` / `21.00 %` 同理。于是一张真欧元小票
    /// 上 comma 与 dot 同时非零 → 返回 nil，**decimal 家族在它唯一该生效的场景里恒弃权**。
    /// 代价实测过：`councilImpeachment` 的门槛三是「铁证自身票力 == 0」，decimal 那 0.5 分
    /// 正是真 € 页的护城河 —— 给 `amazon.co.uk + €2,50 / €14,21` 那张回归 fixture
    /// **多印一行** `Besteldatum 30.03.2019`，判定就从 `(EUR, certain:true)` 塌成
    /// `(GBP, certain:false)`，页上印着的 € 被账本+域名弹劾掉。
    /// 同文件的 `moneyMentions` 早就用千分位分组校验拒掉了 `30.03.2019`，这条正则是漏抄。
    ///
    /// ⚠️ **如实记下修不掉的那一半**：形状与真金额完全同构的点号 token —— 点号时间
    /// `Ora 14.35`、收银台/店号 `Kasse 03.02` —— 正则层面区分不了，仍会致弃权。
    /// 失败方向是**弃权**（少一张 0.5 票）不是投错票，这是可接受的一档。
    static func decimalStyleVote(in text: String) -> String? {
        guard let re = try? NSRegularExpression(
            pattern: #"[£€$¥]\s?\d{1,6}([.,])\d{2}(?![\d.,])(?!\s?%)"#
                   + #"|(?<=\s|\t)\d{1,6}([.,])\d{2}(?![\d.,])(?!\s?%)"#)
        else { return nil }
        let ns = text as NSString
        var comma = 0, dot = 0
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            for group in [1, 2] where m.range(at: group).location != NSNotFound {
                if ns.substring(with: m.range(at: group)) == "," { comma += 1 } else { dot += 1 }
            }
        }
        if comma > 0 && dot == 0 { return "EUR" }
        if dot > 0 && comma == 0 { return "GBP" }
        return nil
    }

    /// 采集全部议会票。`historyCurrency` 是商户币种记忆
    /// （`TransactionManager.merchantCurrencyHistory`，账本实时派生），采集在调用方、
    /// 以参数注入 —— 本文件保持不碰 SwiftData。
    ///
    /// `glyphVote` 是字形分类器候选档的票（§0.10 三期，`ReceiptOCR.Result.glyphVote`，
    /// 分类在 OCR 的 async 上下文完成、随文本一起传出）—— 同样以参数注入，
    /// 本文件保持纯同步、不碰 CoreML。只可能是 GBP/EUR（其余类在 ReceiptOCR 里
    /// 就弃权了），on-image 强票：它读的是符号区的**原始像素**，不是被误读的文本。
    static func currencyCouncilVotes(ocrText: String,
                                     historyCurrency: String?,
                                     glyphVote: String? = nil) -> [CurrencyCouncilVote] {
        var votes: [CurrencyCouncilVote] = []
        if let glyph = glyphVote?.uppercased(), glyphConfusionAlternate.keys.contains(glyph) {
            votes.append(CurrencyCouncilVote(family: .glyph, code: glyph,
                                             weight: councilStrongVote, onImage: true))
        }
        if let tld = regionalCurrencyHint(in: ocrText) {
            votes.append(CurrencyCouncilVote(family: .tld, code: tld,
                                             weight: councilStrongVote, onImage: true))
        }
        if let script = scriptCurrencyVote(in: ocrText) {
            votes.append(CurrencyCouncilVote(family: .script, code: script,
                                             weight: councilStrongVote, onImage: true))
        }
        if let decimal = decimalStyleVote(in: ocrText) {
            votes.append(CurrencyCouncilVote(family: .decimal, code: decimal,
                                             weight: councilWeakVote, onImage: true))
        }
        if let history = historyCurrency?.uppercased(), isKnownCurrencyCode(history) {
            votes.append(CurrencyCouncilVote(family: .history, code: history,
                                             weight: councilStrongVote, onImage: false))
        }
        return votes
    }

    /// 计票。`disputePair` 是当前争议的两个币种；**decimal 只在争议双方恰为 £↔€ 时计票**
    /// —— 红线：它在调研原型里曾给香港小票（点小数）投过 GBP，越权即噪声。
    /// 零符号分支（③）传 nil ⇒ decimal 永远不计。测试钉死。
    static func councilTally(_ code: String,
                             votes: [CurrencyCouncilVote],
                             disputePair: Set<String>?) -> Double {
        votes.reduce(0) { sum, vote in
            guard vote.code == code else { return sum }
            if vote.family == .decimal, disputePair != ["GBP", "EUR"] { return sum }
            return sum + vote.weight
        }
    }

    /// 分支①的弹劾：唯一符号铁证属 £↔€ 混淆类时，三道硬门槛全过才翻。
    /// 返回 nil = 维持铁证；非 nil = 弹劾成立（调用方返回 certain=false，
    /// audit 亮 0.8 疑点 + 原符号币种做候选）。
    ///
    /// ⚠️ 只对**手工符号票**的铁证弹劾（调用方保证 found.count == 1）。Apple 同码票
    /// 不构成对铁证的独立支持 —— 它读的是同一段 OCR 文本里的同一个误读字形。
    static func councilImpeachment(iron: String,
                                   votes: [CurrencyCouncilVote])
        -> (code: String, backers: [CurrencyCouncilVote])? {
        guard let alt = glyphConfusionAlternate[iron] else { return nil }
        let pair: Set<String> = [iron, alt]
        // 门槛一：替代币种票力 ≥ 2.0。script 从不投 GBP/EUR，所以达标是
        // TLD / history / glyph（三期起）里任意两强同票（decimal 至多再加 0.5）——
        // 「域名和你的账本都指向 GBP」「域名和符号字形都指向 GBP」这些文案由此而来。
        guard councilTally(alt, votes: votes, disputePair: pair) >= impeachmentMinimumTally
        else { return nil }
        let backers = votes.filter { $0.code == alt }
        // 门槛二：至少一张 on-image 票。今天 history 是唯一 off-image 家族、
        // 单票 1.0 过不了门槛一，这道门似乎多余 —— 它不是。它是 A4 反事实的
        // 结构保证：将来任何新 off-image 家族加进来，纯账本合议仍然翻不了案。
        guard backers.contains(where: \.onImage) else { return nil }
        // 门槛三：铁证零票力。真 € 小票的逗号小数会在这里给 EUR 上 0.5 的护城河 ——
        // decimal 家族存在的意义正是这个，不是去告发谁。
        guard councilTally(iron, votes: votes, disputePair: pair) == 0 else { return nil }
        return (alt, backers)
    }

    /// ¥ 类内裁决的议会意见（**Apple 票缺席时**才轮到它，优先级见 decideCurrency）。
    /// 类内融合：on-image（script/TLD）一致意见 > 账本历史。
    ///   · on-image 一致指向某成员 → 就是它（日本 FamilyMart 的假名赢过 CNY 历史 ——
    ///     旅行场景的反事实钉死这条：图上的证据 > 用户的习惯）；
    ///   · on-image 缺席 → 历史补位（¥ 的字形本来就分不出成员，类内默认 CNY 只是
    ///     硬规定不是证据，账本习惯是真空里最好的先验 —— 这**不是**「历史翻铁证」，
    ///     红线针对的是 £/€ 那种字形本身可辨的真铁证）；
    ///   · on-image 自相矛盾（假名 + .cn 域名之类）→ 弃权，维持 CNY 现状。
    static func councilYenRuling(votes: [CurrencyCouncilVote])
        -> (code: String, backer: CurrencyCouncilVote)? {
        let classVotes = votes.filter { yenFamily.contains($0.code) }
        let onImage = classVotes.filter(\.onImage)
        let onImageCodes = Set(onImage.map(\.code))
        if onImageCodes.count == 1 {
            // 文案偏好 script 做代言（「按页面语言」与一期 Apple 票同款措辞）。
            let backer = onImage.first { $0.family == .script } ?? onImage[0]
            return (backer.code, backer)
        }
        if onImageCodes.isEmpty, let history = classVotes.first(where: { $0.family == .history }) {
            return (history.code, history)
        }
        return nil
    }

    /// $ 类内裁决（裸 $ 唯一时）。与 ¥ 同款融合：on-image > 历史；只裁到 dollarFamily
    /// 的非 USD 席位（USD 是硬默认，无需裁决维持）。
    /// 信号现实：script 对 $ 类**刻意弃权**（zh-Hant 是 HKD/TWD/CNY 三分，见
    /// scriptCurrencyVote），Apple 对 $ 恒判 USD（票无信息量，一期 Mac 实测）——
    /// 所以 TLD（.hk）和 history 是唯二能进类内的票。
    static func councilDollarRuling(votes: [CurrencyCouncilVote])
        -> (code: String, backer: CurrencyCouncilVote)? {
        let classVotes = votes.filter { dollarFamily.contains($0.code) && $0.code != "USD" }
        let onImage = classVotes.filter(\.onImage)
        if Set(onImage.map(\.code)).count == 1 {
            return (onImage[0].code, onImage[0])
        }
        if onImage.isEmpty, let history = classVotes.first(where: { $0.family == .history }) {
            return (history.code, history)
        }
        return nil
    }

    /// 分支③（零符号）的议会升级：≥2 个强家族一致（tally ≥ 2.0，decimal 不计 ——
    /// councilTally 传 disputePair: nil）**且无强反对票**才把兜底默认升级成议会结论。
    /// 单家族 → 维持现状（H4c 的单 TLD 疑点姿势不变）。
    /// 升级仍非铁证：audit 亮 H4c 式疑点说明依据，AI 原值保留一键回改。
    static func councilZeroSymbolRuling(votes: [CurrencyCouncilVote])
        -> (code: String, backers: [CurrencyCouncilVote])? {
        let codes = Set(votes.map(\.code))
        let winner = codes
            .map { (code: $0, tally: councilTally($0, votes: votes, disputePair: nil)) }
            .max { $0.tally < $1.tally }
        guard let winner, winner.tally >= impeachmentMinimumTally else { return nil }
        // 无强反对：别的币种有 ≥1.0 的票就按兵不动 —— 零符号下议会要更谦逊，
        // 分裂的证词轮不到它拍板。
        guard !votes.contains(where: { $0.code != winner.code && $0.weight >= councilStrongVote })
        else { return nil }
        return (winner.code, votes.filter { $0.code == winner.code && $0.family != .decimal })
    }

    /// 疑点文案 / 候选证据里的家族名（强票家族才上桌面，decimal 不署名）。
    static func councilFamilyLabel(_ family: CurrencyCouncilVote.Family) -> (zh: String, en: String) {
        switch family {
        case .tld:      return ("页面域名", "the site domain")
        case .script:   return ("页面文字", "the page script")
        case .decimal:  return ("小数写法", "the decimal style")
        case .history:  return ("你的账本", "your ledger")
        case .glyph:    return ("符号字形", "the symbol’s shape")
        }
    }

    /// 「谁投的票」这半句话 —— **只留家族列表**，拼句子推迟到渲染时（见 `AuditText`）。
    ///
    /// 从前这里是 `councilBasisZH` / `councilBasisEN` 两个函数，各自
    /// `joined(separator: "和")` / `" and "` 当场拼成成品串。中文那一份是**实参**：
    /// 疑点模板一进译文表，「页面域名和你的账本」就会被原样回填进法语句子。
    /// 连接词同理 —— 中文「和」不带空格、英文是「 and 」、法文是「 et 」，
    /// 它本身就是文案，得自己走一次 `L()`。
    struct CouncilBasis: Hashable, Sendable {
        let families: [CurrencyCouncilVote.Family]
    }

    /// 强票家族才上桌面（decimal 不署名）—— 判据与从前的 `councilBasisZH` 一字不差。
    static func councilBasis(_ backers: [CurrencyCouncilVote]) -> CouncilBasis {
        CouncilBasis(families: backers.filter { $0.weight >= councilStrongVote }.map(\.family))
    }

    /// 单家族署名（¥/$ 类内裁决那两句「按页面域名判为 …」）。
    /// 不走上面那个重载是因为裁决的 backer 是**一张票**，没有「够不够强」的问题。
    static func councilBasis(_ family: CurrencyCouncilVote.Family) -> CouncilBasis {
        CouncilBasis(families: [family])
    }

    /// 中文、英文保留既有输出；四语用带冠词的句中形态及系统列表连接词。
    /// 证据胶囊的 `councilFamilyLabel` 短标签不变。
    static func councilBasisText(_ families: [CurrencyCouncilVote.Family],
                                 _ lang: String) -> String {
        guard ["fr", "de", "es", "pt"].contains(lang) else {
            return families
                .map { L(zh: councilFamilyLabel($0).zh, en: councilFamilyLabel($0).en, lang) }
                .joined(separator: L("和", " and ", lang))
        }
        let labels = families.map { family in
            switch family {
            case .tld: return L("句中依据：页面域名", "the site domain", lang)
            case .script: return L("句中依据：页面文字", "the page script", lang)
            case .decimal: return L("句中依据：小数写法", "the decimal style", lang)
            case .history: return L("句中依据：你的账本", "your ledger", lang)
            case .glyph: return L("句中依据：符号字形", "the symbol’s shape", lang)
            }
        }
        return labels.formatted(.list(type: .and).locale(Locale(identifier: lang)))
    }

    /// 定下这一笔的币种。
    ///
    /// 依据用户的两条观察，两条都成立且很强：
    ///   ① **一张截图里不可能出现两种币种的消费** —— 所以只要文本里的币种线索是唯一的，
    ///      那就是答案，不需要也不应该让 AI 来决定；
    ///   ② **日常消费绝大多数是本币** —— 拿不准时，本币比模型的猜测靠谱得多。
    ///
    /// 真实翻车样本：Amazon.co.uk 购物车页上明明白白印着 `£`，符号识别也正确判出 GBP，
    /// 但 AI 说 EUR，而当时的代码让 AI 赢了 —— 一笔英镑消费被记成欧元。
    ///
    /// - Returns: 币种代码，以及**是否是铁证**（有唯一符号线索）。铁证时不必再打扰用户。
    ///
    /// §0.10 一期：`appleVotes` 是 Apple `DataDetection.DataDetector` 对同一段 OCR 文本
    /// 判出的币种集合（**第二证据通道**）。检测是 async 的，所以在 intent/PhotoBackfill
    /// 的 async 上下文里跑、结果从这里传进来 —— 本函数保持纯同步、Mac 离线可测。
    /// `nil` = 没跑检测（老调用点/单测），行为与从前逐字节一致。
    ///
    /// §0.10 二期：`historyCurrency` 是商户币种记忆
    /// （`TransactionManager.merchantCurrencyHistory` 的多数决结果，账本实时派生），
    /// 同样在调用方采集、以参数注入。`nil` = 没查（老调用点/首次商户）。
    /// 议会（TLD/script/decimal/history 四家族）只在分支①的弹劾/类内裁决和
    /// 分支③的零符号升级上介入，骨架与既有行为一字不动。
    ///
    /// §0.10 三期：`glyphVote` 是字形分类器候选档的票（`ReceiptOCR.Result.glyphVote`，
    /// 只可能是 GBP/EUR），进议会当第五家族（on-image 强票）。`nil` = 没跑 / 弃权 /
    /// 老调用点，行为与二期逐字节一致。≥0.95 的改写档不经这里 —— 它在 ReceiptOCR
    /// 返回文本之前就把字符改回 £，铁证由 currencyFromSymbols 自然恢复。
    static func decideCurrency(ocrText: String,
                               aiCurrency: String,
                               homeCurrency: String,
                               appleVotes: [String]? = nil,
                               historyCurrency: String? = nil,
                               glyphVote: String? = nil) -> (code: String, certain: Bool) {
        let found = currencyFromSymbols(in: ocrText)
        // 先把本地缩写归一成 ISO（AFL→AWG 等），否则下面的有效性判断会误判成「无效」，
        // 静默退回本币 —— 实测阿鲁巴小票就是这么被记成英镑的。
        let ai = canonicalCurrency(aiCurrency)
        let home = isKnownCurrencyCode(homeCurrency) ? homeCurrency.uppercased() : "GBP"
        let apple = normalizedAppleVotes(appleVotes)
        // §0.10 二期：议会票箱。audit 用**同一个函数、同一份输入**重建它 —— 两处判定
        // 永不漂移（audit 只认签名、不盲信调用方，与 yenAdjudicated 的安全带同款思路）。
        let council = currencyCouncilVotes(ocrText: ocrText, historyCurrency: historyCurrency,
                                           glyphVote: glyphVote)

        // ¥ 家族类内裁决（在并集**之前**特判）：手工表对 ¥ 硬默认 CNY，而 DataDetector
        // 会看页面语言 —— 假名上下文给 JPY、中文给 CNY（2026-08-09 Mac 实测）。
        // 符号 ¥ 唯一（found == [CNY]，¥ 是手工表里 CNY 的唯一来源）且 Apple 票**明确
        // 只说 JPY** 时，用它当默认，但 certain=false —— 语言线索是推断不是铁证，
        // `audit` 会补一条「按页面语言判为日元」疑点 + 把 CNY 做成一键候选。
        // Apple 票说 CNY（同意）、两票都有（自相矛盾）或没票：维持现状，CNY 照旧铁证。
        let appleYen = apple.filter { yenFamily.contains($0) }
        if found == ["CNY"], appleYen == ["JPY"] {
            return ("JPY", false)
        }
        // §0.10 二期补充：Apple 票**缺席**时议会也能做类内裁决（script/TLD > history，
        // 融合规则见 councilYenRuling）。优先级想清楚了写在这：
        //   Apple（页面语言的专职裁判，一期实测过可靠性边界）
        //   > 议会 on-image（假名/汉字/域名 —— 图上的证据，旅行场景里赢过历史）
        //   > 账本历史（真空补位）。
        // Apple 两票自相矛盾（JPY+CNY 同现）时议会同样按兵不动 —— 语言信号已经混乱，
        // 再让别的家族拍板只会放大噪声（既有测试钉死此时 CNY 铁证）。
        if found == ["CNY"], appleYen.isEmpty,
           let ruling = councilYenRuling(votes: council), ruling.code == "JPY" {
            return ("JPY", false)
        }

        // 并集去重：Apple 的新增票并进手工票，再走原有 ①②③ 分支。
        // ⚠️ ¥ 家族票在手工票含 CNY 时**不进并集** —— 类内分歧已由上面裁决/维持现状，
        // 放进来会制造 [CNY, JPY] 的假冲突，把铁证场景挤进分支②。
        var merged = found
        for vote in apple where !merged.contains(vote) {
            if yenFamily.contains(vote) && found.contains("CNY") { continue }
            merged.append(vote)
        }

        // ① 线索唯一 → 就是它。AI 说什么都不算数。
        //    ⚠️ 铁证（certain=true）只属于**手工符号票**：Apple 独票（手工表为空、
        //    仅 Apple 认出）只当默认、不升铁证 —— 票溯源不到字形，$ 恒判 USD、
        //    ¥ 按语言猜这类硬默认不许压过本币/候选逻辑（§0.10 红线）。
        //    实测收益：全角 ￥88.50 手工表看不见（盲区），Apple 给 CNY → 默认 CNY
        //    而不再滑进分支③吃 AI 的猜测。
        if merged.count == 1 {
            // §0.10 二期：$ 类内裁决（裸 $ 唯一时才是歧义类；HK$/NT$/A$ 长符号无歧义、
            // found 不会是 USD）。与 ¥ 同款：类内成员切换不是弹劾，certain=false，
            // audit 亮 0.6 疑点 + USD 做一键候选。
            if found == ["USD"], let ruling = councilDollarRuling(votes: council) {
                return (ruling.code, false)
            }
            // §0.10 二期：弹劾层。只对手工铁证（found.count == 1）且铁证属 £↔€ 混淆类；
            // 三道硬门槛全在 councilImpeachment 里。弹劾成立也**绝无静默改写**：
            // certain=false ⇒ audit 亮 0.8 疑点（列明依据）+ 原符号币种做一键候选。
            // Apple 同码票刻意不算铁证的支持票 —— 它读的是同一个被误读的字形，
            // 不是独立证据（所以弹劾判定只看 council 四家族）。
            if found.count == 1, let impeachment = councilImpeachment(iron: found[0], votes: council) {
                return (impeachment.code, false)
            }
            return (merged[0], found.count == 1)
        }

        // ② 有多种线索（比如小票上同时印了 US$ 和当地币）：
        //    先用页面上的地区证据（域名后缀）消歧，再看 AI，否则本币，再否则取第一个。
        //
        //    地区证据为什么排在 AI 前面：Vision 会把小字号的 £ 误读成 €（2026-08 实测
        //    Amazon 购物车：`£50⁰⁰` 读成 `€50°0`，且 topCandidates(5) 里一个 £ 都没有，
        //    2x 放大 / 指定 en-GB / 关语言纠偏都救不回来）。两种符号并存 ⇒ 必有一个是
        //    误读，「唯一符号=铁证」失效后，原顺序会放行 AI 的错答案（真机翻车 EUR），
        //    而页面自己就写着 `amazon.co.uk` —— 印在图上的证据 > AI 的猜测。
        //    §0.10 起集合是手工+Apple 的并集（无 Apple 票时 merged == found，一字不变）。
        if merged.count > 1 {
            if let regional = regionalCurrencyHint(in: ocrText), merged.contains(regional) {
                return (regional, false)
            }
            if merged.contains(ai) { return (ai, false) }
            if merged.contains(home) { return (home, false) }
            return (merged[0], false)
        }

        // ③ 一点线索都没有（付款页只有个裸数字）：AI 的答案有效就用，否则退到本币。
        //    不敢在这里硬用本币 —— 中文小票常常不印符号，硬套本币会把出国消费全记错。
        //
        //    §0.10 二期：零符号下 ≥2 个强家族一致（且无强反对）时，议会结论压过兜底
        //    （「全 E」帧：域名 + 账本同指 GBP，兜底的 EUR 让位）。单家族维持现状 ——
        //    H4c 的纪律不变：单票域名仍然不许升级成独立币种来源。
        //    零噪音红线：议会结论 == 兜底值时下面这行等于没走，audit 也不亮任何新疑点。
        let fallback = isKnownCurrencyCode(ai) ? ai : home
        if let ruling = councilZeroSymbolRuling(votes: council), ruling.code != fallback {
            return (ruling.code, false)
        }
        return (fallback, false)
    }

    /// ⚠️ 用 `Locale.Currency(_:).isISOCurrency`（Foundation.swiftinterface:9404 / :15096，iOS 16+），
    /// **不用** `Locale.isoCurrencyCodes` —— 后者自 iOS 16 起已弃用（:14993），
    /// 引进来会破坏本项目「0 warning」的编译状态。
    /// 小票上印的本地缩写 → ISO 4217。
    ///
    /// 实测：阿鲁巴小票印的是 `AFL`（当地对 Aruban florin 的叫法），ISO 代码其实是 `AWG`。
    /// 没有这张表时 `AFL` 过不了 `isKnownCurrencyCode`，于是**静默退回本币** ——
    /// 一笔阿鲁巴消费被记成英镑。这类「本地叫法 ≠ ISO」的情况在小票上很常见。
    ///
    /// ⚠️ 只用于**事后归一化**，别塞进 prompt（`TransactionAIAnalyzer.swift:175` 记着为什么：
    /// 在 prompt 里列币种对照表会把荷兰小票带偏成 PLN）。
    static let currencyAliases: [String: String] = [
        "AFL": "AWG",   // 阿鲁巴弗罗林
        "RMB": "CNY", "元": "CNY", "￥": "CNY",
        "NTD": "TWD", "NT": "TWD",
        "KC": "CZK", "KČ": "CZK",
        "ZL": "PLN", "ZŁ": "PLN",
        "RM": "MYR",
        "SFR": "CHF",
        "PTS": "EUR",   // 老西班牙小票偶尔还印比塞塔字样
    ]

    /// 把本地缩写归一成 ISO 代码；本来就是 ISO 的原样返回。
    static func canonicalCurrency(_ raw: String) -> String {
        let c = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let mapped = currencyAliases[c] { return mapped }
        return c
    }

    /// ISO 4217 里**存在**、但不可能给一笔交易计价的保留段。
    ///
    /// ⛔⛔ **绝对不能写成「`X` 开头一律拒」** —— `XCD`（东加勒比元）/ `XOF`（西非 CFA 法郎）/
    /// `XAF`（中非 CFA 法郎）/ `XPF`（CFP 法郎）/ `XCG`（加勒比盾，2025 启用）
    /// 是**真在流通的法定货币**，前缀规则会把这五种币种的用户静默打回本币 ——
    /// 比它要修的洞更贵。这五个名字写在这里就是为了挡住下一个「顺手简化成前缀判断」的人。
    /// ⚠️ `XCG` 放不放行**跟系统 ICU 走**，⛔ 这张表不挡它、也⛔ 别为它另开白名单：
    ///   系统 ICU 没收它时（模拟器 runtime 实测：iOS 26.1 / 26.2 带的是 ICU 76）被 Foundation
    ///   那一层挡掉、退回本币；收了之后（iOS 26.5 / 27.0 runtime 与 macOS 27 宿主带的是 ICU 78）当场放行。
    ///   同一份二进制在两种系统上结论不同是**设计如此**（部署目标 iOS 26.0 的在案边界）。
    /// ⚠️ `XAD`（阿拉伯记账第纳尔）是 ICU 78 随 `XCG` 一起认作 ISO 的**记账单位**，与 `XDR` / `XUA` / `XSU`
    ///   同一类 —— ICU 76 上 Foundation 自己就挡它，ICU 78 上不在这张表里就会被当成可计价币种。
    private static let nonTransactableISOCodes: Set<String> = [
        "XXX", "XTS",                                     // 无货币/不涉及货币 · 测试保留码
        "XAU", "XAG", "XPT", "XPD",                       // 贵金属（黄金/白银/铂/钯）
        "XDR", "XBA", "XBB", "XBC", "XBD", "XUA", "XSU",  // SDR · 欧洲记账单位 · 非洲/苏克雷记账单位
        "XAD",                                            // 阿拉伯记账第纳尔（ICU 78 起才认作 ISO）
    ]

    /// 这个码**能不能给一笔交易计价** —— 判据刻意不是「ISO 4217 里有没有这个码」。
    ///
    /// ⚠️ `Locale.Currency(_:).isISOCurrency` 对 `XXX`（无货币）、`XTS`（测试保留）、
    /// 贵金属与记账单位一律返回 true，而模型的「我不知道」正好长成 `XXX`
    /// （prompt 要它 `Report the ISO code`，currency 那一格又**没有** anyOf 约束）。
    /// 这个函数是全链路唯一的币种有效性闸门，放行的后果实测：`decideCurrency` 分支③
    /// 不退本币、`audit` 那条 1.0 疑点不亮（连橙点都没有）、`MoneyRounding.minorUnits("XXX")`
    /// = 2、英文 locale 下渲染成 `¤12.34`，而且**没有汇率能折算它** ——
    /// `CurrencyConversion` 是全有或全无，一笔 XXX 会让整卡当月的 ≈ 折算合计一起消失。
    /// 收在这一处，`decideCurrency` / `HomeCurrency.set` / `CapabilityRegistry.currency` /
    /// `ExchangeRateTable.sanitized` 那几个下游都跟着收口，各自不必再加一道。
    ///
    /// ⛔ 别把这道闸搬进 `TransactionManager.save()`：那边刻意不把非 ISO 码回落本币
    /// （碑在那边，理由是「改写它是静默篡改一笔账的币种」）。修在闸门，不修在存储层。
    /// ⚠️ 「是不是 ISO」**运行时**问系统 ICU，⛔ 别换成写死的白名单：系统新收录的流通货币
    ///   （`XCG`）随系统升级自然放行；新收录的**记账单位**（`XAD`）要进上面那张否定表 ——
    ///   读者在 `NonTransactableCurrencyCodeTests`（两种 runtime 各自的结论都钉着）。
    static func isKnownCurrencyCode(_ code: String) -> Bool {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard c.count == 3, !nonTransactableISOCodes.contains(c) else { return false }
        return Locale.Currency(c).isISOCurrency
    }

    /// 币种候选。
    ///
    /// ⚠️ 排序是有讲究的，别改成「AI 的答案永远排第一」：
    /// 原来就是那样，于是 Amazon 页上 AI 猜的 EUR 排在铁证 GBP 前面。
    /// 现在的顺序是「证据 > 本币 > 你常用的 > AI 的猜测」，
    /// 而且**不再有硬编码的币种列表** —— 那个列表只会往选项里塞噪音
    /// （你在英国记账，没理由每次都被问要不要记成 HKD）。
    ///
    /// - Parameters:
    ///   - fromSymbols: 文本里的符号线索（铁证）。
    ///   - regionalHint: H4b/H4c —— 页面域名与判定矛盾时的域名币种。只在矛盾成立时传，
    ///     排在当前值（H4b 是唯一符号、H4c 是兜底猜测）之后的第一候选位：
    ///     `.list` 档剔掉当前值后，它就是头号一键选项（「币种改为 GBP（页面域名）」）。
    ///   - ledgerHint: 账本单票反对（§0.10 二期 H4b 推广）时的账本币种 ——
    ///     与 regionalHint 同款地位：矛盾成立才传，做成一键候选。
    ///   - aiFallback: 零符号议会升级（§0.10 二期）时 AI 的原值 —— 升级是推断，
    ///     AI 本来的答案必须留一条一键回改的路。
    ///   - homeCurrency: 用户设的主要币种。
    ///   - recentlyUsed: 账本里最近真的用过的币种，按常用度排。
    ///   - adjudicatedFirst: 议会产物（¥/$ 类内裁决、弹劾、零符号升级）生效时，
    ///     当前值要**先于** fromSymbols 进场占住第一位 —— 否则原文符号币种排最前，
    ///     与「当前值永远第一」的卡片约定打架；原符号币种紧随其后成头号一键候选。
    ///     元组是当前值的证据标签（「按页面语言」「页面域名和你的账本」……）。
    ///   - yenSibling: ¥ 家族的另一半（无裁决时的 JPY）。排在证据类候选之后、
    ///     本币之前 —— 它是「字形本身分不出」的常备出路，不是新证据。
    static func currencyCandidates(current: String,
                                   fromSymbols: [String],
                                   regionalHint: String? = nil,
                                   glyphHint: String? = nil,
                                   ledgerHint: String? = nil,
                                   aiFallback: String? = nil,
                                   homeCurrency: String? = nil,
                                   recentlyUsed: [String] = [],
                                   adjudicatedFirst: (zh: AuditText, en: AuditText)? = nil,
                                   yenSibling: String? = nil) -> [DraftCandidate] {
        var out: [DraftCandidate] = []
        var seen = Set<String>()

        func push(_ code: String, zh: AuditText?, en: AuditText?) {
            let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            guard isKnownCurrencyCode(c), seen.insert(c).inserted else { return }
            out.append(DraftCandidate(value: c, display: c, evidenceZH: zh, evidenceEN: en))
        }

        if let adjudicatedFirst { push(current, zh: adjudicatedFirst.zh, en: adjudicatedFirst.en) }
        for iso in fromSymbols { push(iso, zh: "原文符号", en: "symbol in text") }
        // H4c：符号集为空时当前值不会经由上一行进场——先把它放到第一位
        // （当前值永远排最前，与金额候选一致），域名提示才能「紧随当前值之后」。
        // H4b（fromSymbols == [当前值]）不受影响：这一行被 seen 去重；
        // 其余路径 regionalHint == nil，一个字不变。
        if fromSymbols.isEmpty, regionalHint != nil { push(current, zh: "AI", en: "AI") }
        if let regionalHint { push(regionalHint, zh: "页面域名", en: "site domain") }
        if let glyphHint { push(glyphHint, zh: "符号字形", en: "symbol shape") }
        if let ledgerHint { push(ledgerHint, zh: "你的账本", en: "your ledger") }
        if let aiFallback { push(aiFallback, zh: "AI", en: "AI") }
        if let yenSibling { push(yenSibling, zh: "¥ 符号歧义", en: "¥ is ambiguous") }
        if let homeCurrency { push(homeCurrency, zh: "主要币种", en: "your main") }
        for code in recentlyUsed { push(code, zh: "常用", en: "recent") }
        push(current, zh: "AI", en: "AI")
        return Array(out.prefix(5))
    }

    /// 从原文里找印着的日期，返回 yyyy-MM-dd。
    ///
    /// ⚠️ 美国以外印的是日在前（30/03/2019 = 3 月 30 日）—— 这和
    /// `TransactionAIAnalyzer` 给模型的说明是同一条规则，别改成月在前。
    /// **仅当日在前读不通、月在前读得通时**才换读法（`08/15/2025`：15 不是月），
    /// 两边都读得通（`05/08/…`）一律按日在前 —— 那一档不猜。
    ///
    /// ⚠️ **两位年必须认**（2026-08-15 补）：`Data: 15/08/25` 是葡/欧陆 POS 的常见版式。
    /// 从前两条正则都硬要求 4 位年，于是 `printedDates == []` →
    /// `isDateGrounded` 恒 false → 管线**丢掉 AI 的正确日期**退回 `Date()`，
    /// 而 `audit` 的日期疑点判据是「AI 的日期没解析出来」（它解析成功了），于是
    /// **一句疑点都不亮**、候选里也只有「今天 / 昨天」—— 账被静默排进错误的月份。
    /// ⛔ 两位年的正则必须带 `(?![0-9])`：不然 `15/08/2025` 会被它先吃成「年 20」。
    static func printedDates(in text: String) -> [String] {
        var out: [String] = []

        func push(_ y: Int, _ m: Int, _ d: Int) {
            guard (1...12).contains(m), (1...31).contains(d), (2000...2100).contains(y) else { return }
            let s = String(format: "%04d-%02d-%02d", y, m, d)
            // 走同一个严格解析器：它会拒掉 2019-13-99 这种 OCR 坏值，也会拒掉未来日期。
            guard TransactionDraft.parseAIDate(s) != nil, !out.contains(s) else { return }
            out.append(s)
        }

        /// 日在前优先、读不通再试月在前。
        func pushDayFirst(_ a: Int, _ b: Int, _ y: Int) {
            if (1...12).contains(b) { push(y, b, a) }        // dd/MM
            else if (1...12).contains(a) { push(y, a, b) }   // MM/dd（美式，日在前读不通时）
        }

        // yyyy-MM-dd / yyyy.MM.dd / yyyy/MM/dd
        scan(text, #"(\d{4})[-./](\d{1,2})[-./](\d{1,2})"#) { g in push(g[0], g[1], g[2]) }
        // dd-MM-yyyy / dd.MM.yyyy / dd/MM/yyyy（日在前；月在前是回退读法）
        scan(text, #"(\d{1,2})[-./](\d{1,2})[-./](\d{4})"#) { g in pushDayFirst(g[0], g[1], g[2]) }
        // dd-MM-yy / dd.MM.yy / dd/MM/yy（两位年一律补 20xx —— 表内只认 2000…2100）
        // ⚠️ 已知代价（取证后接受）：英国**银行分行代码**印成 `07-01-16` 时会被读成
        //    2016-01-07。后果只是候选里多一颗没人会点的日期胶囊，而漏掉两位年的后果是
        //    把整笔账静默排进错误的月份 —— 两害相权。未来日期由 `parseAIDate` 自己挡掉。
        scan(text, #"(?<![0-9])(\d{1,2})[-./](\d{1,2})[-./](\d{2})(?![0-9])"#) { g in
            pushDayFirst(g[0], g[1], 2000 + g[2])
        }
        // 2019年3月30日
        scan(text, #"(\d{4})年(\d{1,2})月(\d{1,2})日"#) { g in push(g[0], g[1], g[2]) }
        // 英文月份：14 Mar 2026 / Mar 14, 2026 —— 银行 App 的明细页几乎都是这种写法。
        scanNamedMonths(text) { y, m, d in push(y, m, d) }

        // ⚠️ 上限不是 4：银行明细页一屏就有十几条日期，而返回顺序是「正则种类」
        //    不是文档顺序 —— 4 个 ISO 日期就能把命名月份那一族整个挤掉，
        //    于是**印在纸上的真日期**判不接地、被当成 AI 编的丢掉。
        return Array(out.prefix(12))
    }

    private static let monthNames: [String: Int] = [
        "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6,
        "jul": 7, "aug": 8, "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12,
    ]

    private static func scanNamedMonths(_ text: String, _ body: (Int, Int, Int) -> Void) {
        let ns = text as NSString
        // 14 Mar 2026 / 14 March 2026
        if let re = try? NSRegularExpression(pattern: #"(\d{1,2})\s+([A-Za-z]{3,9})\.?,?\s+(\d{4})"#) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let d = Int(ns.substring(with: m.range(at: 1))),
                      let y = Int(ns.substring(with: m.range(at: 3))),
                      let mo = monthNames[ns.substring(with: m.range(at: 2)).lowercased().prefix(4).description]
                            ?? monthNames[ns.substring(with: m.range(at: 2)).lowercased().prefix(3).description]
                else { continue }
                body(y, mo, d)
            }
        }
        // Mar 14, 2026 / March 14 2026
        if let re = try? NSRegularExpression(pattern: #"([A-Za-z]{3,9})\.?\s+(\d{1,2}),?\s+(\d{4})"#) {
            for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let d = Int(ns.substring(with: m.range(at: 2))),
                      let y = Int(ns.substring(with: m.range(at: 3))),
                      let mo = monthNames[ns.substring(with: m.range(at: 1)).lowercased().prefix(4).description]
                            ?? monthNames[ns.substring(with: m.range(at: 1)).lowercased().prefix(3).description]
                else { continue }
                body(y, mo, d)
            }
        }
    }

    /// AI 报的日期是不是**原文里真有的**。
    ///
    /// 实测：Apple Pay 那种只有金额和卡号的付款页上，模型会**凭空造一个日期**
    /// （造出了 2024-04-01）。日期错了不像金额那么显眼，但它会把这一笔排到错误的月份、
    /// 让月度合计和分析页一起算错，而且事后极难发现。
    ///
    /// ⚠️ 刻意做成**事后校验**，而不是用 `anyOf` 约束 date 那一格。
    /// 实测过 anyOf 版：日期确实修好了，但**荷兰小票的币种从 EUR 翻成了 PLN** ——
    /// 约束解码是联合分布，动一个属性的 schema 会把六个字段一起搅动
    /// （OPTIMIZATION.md §0.2 记的就是同一类事故）。事后校验零扰动。
    static func isDateGrounded(_ raw: String, in ocrText: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "none" else { return true }  // "none" 本来就没编
        return printedDates(in: ocrText).contains(trimmed)
    }

    private static func scan(_ text: String, _ pattern: String, _ body: ([Int]) -> Void) {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return }
        let ns = text as NSString
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var groups: [Int] = []
            for i in 1..<m.numberOfRanges {
                guard let v = Int(ns.substring(with: m.range(at: i))) else { groups = []; break }
                groups.append(v)
            }
            if groups.count == 3 { body(groups) }
        }
    }

    static func dateCandidates(printed: [String], current: Date) -> [DraftCandidate] {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = .current

        var out: [DraftCandidate] = []
        var seen = Set<String>()

        func push(_ key: String, zh: AuditText, en: AuditText) {
            guard seen.insert(key).inserted else { return }
            out.append(DraftCandidate(value: key, display: key, evidenceZH: zh, evidenceEN: en))
        }

        push(fmt.string(from: current), zh: "当前", en: "current")
        for p in printed { push(p, zh: "小票上", en: "on receipt") }
        push(fmt.string(from: Date()), zh: "今天", en: "today")
        if let y = Calendar.current.date(byAdding: .day, value: -1, to: Date()) {
            push(fmt.string(from: y), zh: "昨天", en: "yesterday")
        }
        return Array(out.prefix(5))
    }
}

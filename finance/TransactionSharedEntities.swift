// 文件名: TransactionSharedEntities.swift
import AppIntents
import SwiftData
import Foundation

// 📦 1. 交易草稿
struct TransactionDraft: Codable {
    var amount: Double
    var currency: String
    var merchant: String
    var categoryName: String
    /// nil identifies an older handoff, whose nonempty category stays protected.
    /// New handoffs distinguish a user's choice from an AI suggestion.
    var categoryWasUserSelected: Bool? = nil
    /// nil keeps old/OCR handoffs unchanged; new sentence handoffs carry code-side provenance.
    ///
    /// ⚠️ 存的是 `LedgerCategoryEvidence` 的 **rawValue**；App 侧读写走 `categoryEvidence`（类型化的计算属性，
    /// 在 `Services/LedgerSentenceEntry.swift` 的扩展里）。理由：本文件同时编进 widget 扩展（`project.pbxproj` 的成员例外表），
    /// 而那个枚举住在只编进 App、又要被 `scripts/ailab` 单独编译的 `Services/LedgerSentenceSchema.swift`。
    /// ⛔ 别把枚举挪进本文件（整合树 bb159652 那样挪，ailab 的冻结源码清单就单独编不过），也⛔ 别把那份句子解析文件加进扩展。
    /// ⭐ 线上格式不变：JSON 键照旧叫 `categoryEvidence`（下面 `CodingKeys`），值照旧是 `userText` / `merchantRule` / `noEvidence`
    /// （读者 `TransactionDraftWireFormatTests`）。
    var categoryEvidenceRawValue: String? = nil

    var categoryProtectsUserChoice: Bool {
        !categoryName.isEmpty && categoryName != "Uncategorized" && (categoryWasUserSelected ?? true)
    }

    var date: Date = Date()
    var location: LocationData? = nil
    var cardName: String? = nil
    /// 资金流动档位（`LedgerEntryKind` 的 rawValue；R-M4）。nil = 普通消费。
    ///
    /// ⚠️⚠️ **它只由代码侧词表填**（`LedgerSentenceRules.kind(for:)`，一句话记账那条路）——
    /// OCR/截图链路与快捷指令**永远不填**（AI 的 schema 里没有这一格，模型编不出它来；
    /// `note` 那条碑的同一个理由）。表单拿它当预填初值，落库前用户看得见、改得掉。
    /// ⚠️ Optional + 默认 nil ⇒ 旧缓存的 JSON（`draftCache`）照常解得开。
    var entryKind: String? = nil
    /// 这一笔用掉/买下了**几次**（W1，课时卡；库里那一格是 `Transaction.quantity`）。
    /// nil = 这一笔没有次数。
    ///
    /// ⚠️⚠️ **它与 `entryKind` 是同一档**：**只由代码侧正则填**
    /// （`LedgerSentenceRules.sessionCountPrior`，一句话记账那条路）——
    /// OCR/截图链路与刷卡自动化**永远不填**（AI 的 schema 里没有这一格，
    /// 模型编不出它来；`note` 与 `entryKind` 两块碑的同一个理由）。
    /// ⚠️⚠️ **单位不在这个结构里，这是刻意的**：`unit` 是自由文本，而
    /// `Transaction.unit` 那块碑写着「⛔ AI 永不填」。写侧要用时由代码从
    /// `Transaction.sessionUnit` 取，于是**结构上**不可能有人把一个编出来的单位写进库。
    /// ⚠️ **恒为正**：符号由金额定，判据只有 `StoredValueBalance.sessionCount` 一处。
    /// ⚠️ Optional + 默认 nil ⇒ 旧缓存的 JSON（`draftCache`）照常解得开。
    ///
    /// ⭐⭐ **W4（2026-08-19）起整条链通了**：写它的是 `LedgerSentenceDraft.transactionDraft`，
    /// 读它的有**两个落库点**，各配一条会红的读者：
    ///  ① `AddTransactionFormView.init(draft:token:)` 拿它预填「次数」那一行，
    ///     **`FormSnapshot` 的基线同值**（否则一张刚打开的表单当场算成「改过了」，
    ///     用户点返回会挨一句问他从没做过的事）；
    ///  ② `LogSentenceIntent` **先在确认框上印一行、再传给 `saveAndFinish`**
    ///     （印了不传 = 确认「3 次」落库零次，同 `entryKind` 那条碑）。
    /// ⭐ 草稿卡（`SmartSettingsView.logCard`）也随这一轮一起印 ——
    /// **卡上承诺的每一格表单都接得住**，这句话现在对次数也成立了。
    /// ⚠️ 门控只有上游一道（`LedgerSentenceExtractor` 的 `ModuleToggle.sessionCountRowVisible`），
    /// 而表单那一行今天读的是**同一个函数**（W4 收掉了「同判据两份实现」）。
    var quantity: Double? = nil

    // MARK: - 波 3（2026-09-02）：J2 那道门要求的四格
    //
    // ⭐⭐ **这四格与上面 `entryKind` / `quantity` 是同一档，⛔ 不是 `note` 那块碑的翻案**：
    //    它们**全部由代码侧判据填**（切段 / 两张布尔词表 / 活名单），
    //    schema 里一格都没有 —— `LedgerSentenceSchema.fieldPlans` 至今**只有两格**。
    //    ⇒ 「⛔ AI 永不填」那句话在**「模型编不出这一格」**这个意义上一个字没松；
    //    变的是「这一格能不能从用户自己那句话里读出来」。
    // ⚠️ 蓝图 §2 的 J2 判据逐字是：`TransactionDraft` 的每一个属性都要在
    //    `fieldPlans`（模型侧）或**代码侧先验**里有归属，且⛔ 没有「结构上不存在这一格」
    //    的属性。这四格补的正是那三个「结构上不存在」。
    // ⚠️ 全部 Optional + 默认值 ⇒ 旧缓存的 JSON（`draftCache`）照常解得开。

    /// 备注（B3-01）。**值是从用户那句话里原样切下来的一段**
    /// （`LedgerSentenceRules.notePrior`：备注标记之后到句末）——
    /// ⇒ `Transaction.note` 那块碑的理由（「模型会编造，而编造的备注与真的无从分辨」）
    /// 在这一格上**结构上不成立**：每一个字符都来自输入串。
    /// ⛔ OCR / 截图 / 刷卡三条路仍然**永不填**它（那几条路的载体不经过 `notePrior`）。
    var note: String? = nil

    /// 储值账户名（B3-04）。值域 = `LedgerKindFootprint.accountNames` 活名单，
    /// ⛔ 不给裸自由串（卡名是余额的分桶键，碑在 `Transaction.accountName`）。
    /// ⚠️ 与 `cardName`（付款方式）是两件事，⛔ 别混。
    var accountName: String? = nil

    /// 共享/分摊标（B3-02）。非 nil 时是 `Transaction.sharedSplitTag` 这个契约值。
    /// ⚠️ **它只表达「打上首版那个标」** —— ⛔ 带着未来分组名的行不由这条路产生
    /// （草稿那一格是布尔，碑在 `LedgerSentenceDraft.shared`）。
    var splitTag: String? = nil

    /// 税务标（B3-03）。非 nil 时是 `Transaction.taxRelevantTag` 这个契约值。
    /// ⚠️ 表单那一行的门控是**起步值为真**（⛔ 不常驻）—— 打第一个税务标的入口
    /// 仍然是详情页那颗开关（2026-08-31 的裁定本波没翻案）。
    var taxTag: String? = nil

    /// AA 名单（2026-09-20）。nil = 这一笔没有名单。
    ///
    /// ⚠️ 归属（J2 那道门要的那一格）= **代码侧先验** `LedgerSentenceRules.splitNames`，
    /// 与 `note` / `accountName` 同一档：`fieldPlans` 里没有它，模型编不出它来。
    /// ⛔ OCR / 截图 / 刷卡三条路**永不填**它（那几条路的载体根本不经过切段器）。
    /// ⚠️ Optional + 默认 nil ⇒ 旧缓存的 JSON（`draftCache`）照常解得开。
    ///
    /// ⚠️ **它到这里就下车了** —— 消费者是 AA 计算器的播种，⛔ **永不进 `Transaction`**：
    /// 桥落的那几行欠账里，名字各自是那一行的 `merchant`。⇒ 导出 / 账单页零改动。
    /// ⚠️ 隐私口径：它会随草稿 JSON 落一次 `UserDefaults` 的交接槽（与 merchant 同档，
    /// 射程 ttl 10 分钟、消费即删）。⛔ 与 `LedgerDiagnostics` 那条「只记结构、不记金额」
    /// 不是同一条约定 —— 那边是永久面包屑，**名字一个都不许进去**。
    ///
    /// ⚠️⚠️ **会红的读者不是 J2 那道门**：`financeTests/WaveThreeCoverageTests.swift` 的
    /// `everyDraftCellHasAnOwner` 是**逐格硬写**的断言清单（无反射），加一格它照样全绿。
    /// ⇒ 这一格的机器读者是那条测试里**手工补上的**两行断言，⛔ 别写成「J2 自己会红」。
    var splitNames: [String]? = nil

    struct LocationData: Codable {
        let lat: Double
        let lon: Double
        let name: String?
    }

    /// 与合成版逐格同名，唯一的映射是 `categoryEvidenceRawValue` ⇄ JSON 键 `categoryEvidence`（碑在那一格上）。
    /// ⛔ 加一格存储属性就要在这里加一个 case —— 漏了它就不进交接 JSON（`TransactionDraftWireFormatTests` 钉着全量键名）。
    enum CodingKeys: String, CodingKey {
        case amount, currency, merchant, categoryName, categoryWasUserSelected
        case categoryEvidenceRawValue = "categoryEvidence"
        case date, location, cardName, entryKind, quantity, note, accountName, splitTag, taxTag, splitNames
    }
}


extension TransactionDraft {
    /// 把 AI 提取的日期字符串转成 Date。
    ///
    /// schema 要求模型在小票上没有日期时返回字面量 "none"。除此之外还要防：
    /// 格式不对、以及**未来日期**（OCR 把 2019 读成 2079 这类）——
    /// 一笔记到未来的账会被排到列表最上面，且月度统计永远算不进去。
    static func parseAIDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "none" else { return nil }

        // ⚠️ 这里刻意用 DateFormatter（en_US_POSIX 固定格式），别「升级」成
        // Date.ParseStrategy —— 后者对非法日期是**宽容滚动**的：实测 "2019-13-99"
        // 会被滚成 2020-04-08（一个错误的有效日期，2026-08-11 复测），而 DateFormatter 严格返回 nil。
        // 对 OCR 可能读出坏值的 AI 输出，严格拒绝才是对的。这是 Apple 官方推荐用
        // en_US_POSIX DateFormatter 解析固定格式的场景，不是过时用法。
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        guard let date = formatter.date(from: trimmed) else { return nil }

        // 允许一天的宽容量，避免时区把「今天」判成未来。
        guard date <= Date().addingTimeInterval(86_400) else { return nil }
        return date
    }

    /// AI 的 cardName 同样用 "none" 表示没有。
    static func parseAICardName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.lowercased() != "none" else { return nil }
        return trimmed
    }

    /// AI 的 merchant 也是哨兵制：schema 明令「没有商户名就写 `none`」
    /// （`TransactionAIAnalyzer` 的 tuned 描述末句），端侧模型确实照做。
    /// 三个哨兵从此三个解码器，⛔ 别再让 merchant 这一格裸传。
    ///
    /// ⚠️ **返回空串，不是返回 "none"、也不是 Optional**（这是与上面两个兄弟唯一的形态差异，
    /// 因为 `TransactionDraft.merchant` 本身就不是 Optional）。空串是这条链路上唯一被
    /// 下游**全部**接住的形态：`DraftAudit.isUnusableMerchant` 照旧亮商户疑点 +
    /// `blocksRuleLearning`；商户币种历史那一格**根本不去查**（两条采集管线在调用点按
    /// `isUnusableMerchant` 短路，`TransactionManager.merchantCurrencyHistory` 自己的入口闸也是它）。
    ///
    /// 留着字面串会出什么事（实测，不是推演；当时那道闸只挡空串）：`"none"` 是 4 个字符、过得了它，
    /// 于是**所有没认出商户的小票共用同一个币种历史桶**，给币种议会喂一张权重 1.0 的
    /// off-image 票 —— 账本里攒下几笔 `none/HKD` 之后，再截一张裸 `$42.00` 的美国付款页，
    /// 判定就从 `(USD, certain:true)` 变成 `(HKD, certain:false)`（同一份探针，只差这一张票）。
    /// 而且 `TransactionManager` 的导入路径上就刻着
    /// 「⛔ 别把空商户折成哨兵值」那块碑，AI schema 生产的正是碑上禁止的东西。
    ///
    /// ⛔ 别把这道解码搬进 `TransactionManager.save()`：那会把「用户手动输入 none」
    /// 一起吞掉。哨兵是 AI 链路的产物，解码就留在链路入口，与 date / cardName 同一条纪律。
    static func parseAIMerchant(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased() != "none" else { return "" }
        return trimmed
    }

    func toJson() -> String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func fromJson(_ json: String) -> TransactionDraft? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(TransactionDraft.self, from: data)
    }
}

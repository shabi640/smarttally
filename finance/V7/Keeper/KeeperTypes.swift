//
//  KeeperTypes.swift
//  finance · v7 掌柜（P1-E7，契约 §4）
//
//  掌柜对外的全部值类型：草稿（07 掌柜带路 / 18 AA 预填）、答案（15 问答块）、确认小票（改账 / 设电力），
//  以及 `KeeperOutcome`（掌柜对一句话的六种回法）。U2 / U6 / N 只认这里的类型。
//
//  与契约 §4 的差异（都是**加法**，理由写在各自的类型上，汇总在 docs/v7/E7-NOTES.md ③）：
//  · `location` 换成 `ReceiptLocation` 结构 —— 契约写的是元组，元组不 Hashable，`ReceiptDraft: Hashable` 编不过；
//  · `ReceiptDraft` 多 `entry` / `incomeSource` / `warrantyUntil` / `shopName` 四格：契约的形状说不出「这是一笔进账 / 借出 /
//    借入 / 还款」，而掌柜要能把「工资 3200」「借给小李 200」「问小王借了 500」「还了 200」都摆成草稿（简报规则 2）；
//  · `KeeperProposal.Kind` 多 `setLimit` / `removeLimit` / `postDueBill` / `sticker` 四档（简报规则 4：设额度、
//    答先问我账单；「这个贴税」是给已有小票贴纸）。
//

import Foundation
import SwiftData

// MARK: - 贴纸

/// 小票上的贴纸（64 屏：税 · 保 · 线上 · AA · 报销 · 退款）。rawValue 稳定，可进 JSON。
enum Sticker: String, CaseIterable, Codable, Hashable, Sendable {
    case tax, warranty, online, aa, claim, refund

    /// 屏上那张贴纸的字（中文一个字 / 英文按 UI-SPEC §12.1：Tax · Warranty · Online · Split · Claim · Refund）。
    func label(lang: String = AppLanguage.current) -> String {
        switch self {
        case .tax:      return L("税", "Tax", lang)
        case .warranty: return L("保", "Warranty", lang)
        case .online:   return L("线上", "Online", lang)
        case .aa:       return L("AA", "Split", lang)
        case .claim:    return L("报销", "Claim", lang)
        case .refund:   return L("退款", "Refund", lang)
        }
    }
}

// MARK: - 草稿

/// 这一笔是哪一种钱（钱庄的四种 + 进账 + 普通小票）。
///
/// 落库口径照 DATA-NOTES ⑥-8 / FIXTURE §5（`signedAmount` / `ledgerEntryKind` 两个派生量就是这张表）：
/// | entry | entryKind | 符号 | category | merchant |
/// |---|---|---|---|---|
/// | spend | nil（贴了「报销」= reimbursable） | 正（贴了「退款」= 负） | 店的规范名 | 店名 / 商户 |
/// | income | income | 负 | `IncomeSource` 键 | 谁给的 |
/// | lent | loanOut | 正 | "Bank" | 借给谁 |
/// | borrowed | loanOut | 负 | "Bank" | 问谁借的 |
/// | repaid（我还别人） | loanRepay | 正 | "Bank" | 还给谁 |
/// | gotBack（别人还我） | loanRepay | 负 | "Bank" | 谁还的 |
enum ReceiptEntry: String, CaseIterable, Codable, Hashable, Sendable {
    case spend, income, lent, borrowed, repaid, gotBack

    /// 钱庄的行（不算花掉、不进电力）。
    var isBank: Bool { self != .spend }
}

/// 只来自快捷指令的位置（用户决策 13：App 内不请求定位）。
/// ⚠️ 契约 §4 写的是元组 `(lat:lon:name:)`；元组不 Hashable，这里换成同名三格的结构。
struct ReceiptLocation: Hashable, Codable, Sendable {
    var lat: Double
    var lon: Double
    var name: String?
}

/// AA 分摊（18 屏：一共 / 我的那份 / 几个人 / 名字）。
///
/// ⚠️ `people` = 一共几个人（**含我自己**），与 `AASplit.share(total:n:code:)` 的 `n` 同一口径；
/// `names` 只装用户自己说出口的名字（⛔ 不替他补「我」，碑在 `LedgerSentenceDraft.splitNames`）。
/// E3 的 `IOUEngine.createAA` 用的是本地 `AASplitInput`，合流时总控对接（简报）。
///
/// **谁先付的**（N3，RULINGS F3-11 / F3-12）：`payer` = nil 是我付的（别人欠我，`iouCount` 张欠条）；
/// 有名字 = 那个人先付了，我欠他我的那份（一张「我欠」的欠条，店里只记我的那份）。三种形状：
/// | 形状 | `payer` | `people` | 写下去（`ReceiptWriter.pay`） |
/// |---|---|---|---|
/// | 我付的 AA | nil | ≥ 2 | 我的那份进店 + 每人一张「欠我」 |
/// | 别人付的 AA | 名字 | ≥ 2 | 我的那份进店 + 一张「我欠付钱那人」 |
/// | 只知道我的那份（`isShareOnly`）| 名字 | < 2（`total == mine`）| 同上一行，只是库里不知道一共和人数 |
/// Codable：旧数据没有 `payer` 这一格 ⇒ 解出来是 nil（我付的），与加这一格之前一样。
struct AASplitDraft: Hashable, Codable, Sendable {
    var total: Double
    var mine: Double
    var people: Int
    var names: [String] = []
    /// 谁先付的：nil = 我付的；有名字 = 那个人先付了、我欠他我的那份。读的时候用 `payerName`（去掉空白、空串当 nil）。
    var payer: String? = nil

    /// 先付钱的那个人（不是我）：`payer` 去掉首尾空白；没有 / 空串 = nil（= 我付的）。
    var payerName: String? {
        let t = (payer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// 别人付的（含「只知道我的那份」）。
    var paidBySomeoneElse: Bool { payerName != nil }

    /// 只知道我的那份（F3-12「小李付的，我欠他 24」：没有一共、没有人数）：别人付的且 `people < 2`。
    /// 这种草稿 `total == mine`；调用方一律问这里，别各写各的判断。
    var isShareOnly: Bool { payerName != nil && people < 2 }

    /// 别人一共欠我多少（我付的 = 一共 − 我的那份；别人付的 = 0，是我欠人家）。
    var othersOwe: Double { paidBySomeoneElse ? 0 : max(0, total - mine) }
    /// 欠条张数：我付的一人一张（几个人 − 1）；别人付的只有我欠付钱那人的一张。
    var iouCount: Int { paidBySomeoneElse ? 1 : max(0, people - 1) }

    /// 平分：我的那份走 1.0 的 `AASplit.share`（按币种最小单位取整，全 App 唯一那份算术）。
    /// 别人付的（`payer` 有名字）：我的那份 = `AASplit.myShare(payerIsMe: false)`（基数，零头归付钱的人 —— 同 `IOUEngine.aaShares`）。
    static func even(total: Double, people: Int, currency: String, names: [String] = [],
                     payer: String? = nil) -> AASplitDraft {
        let n = max(1, people)
        let total = MockupLongSum.ls(total, code: currency)   // 调试口子（长数）：Release 里原样返回
        var d = AASplitDraft(total: total, mine: AASplit.share(total: total, n: n, code: currency),
                             people: n, names: names, payer: payer)
        if d.paidBySomeoneElse {
            d.mine = AASplit.myShare(total: total, n: n, code: currency, payerIsMe: false)
        }
        MockupLongSum.noteDerived([d.mine, d.othersOwe, d.othersOwe / Double(max(1, d.iouCount))])
        return d
    }

    /// 只知道我的那份（F3-12）：`total == mine`、`people = 1`、名字空。
    static func shareOnly(mine: Double, payer: String) -> AASplitDraft {
        AASplitDraft(total: MockupLongSum.ls(mine), mine: MockupLongSum.ls(mine), people: 1, names: [], payer: payer)   // 调试口子（长数）
    }

    /// 这份草稿写不写得下去（`ReceiptWriter.pay` 不会拒）：
    /// · 只知道我的那份：我的那份 ≥ 一个最小单位；
    /// · AA（我付的 / 别人付的）：`AAMath.split` 分得开（人数 2…50、每份 ≥ 一个最小单位、自定的我那份在 0 和一共之间）。
    /// 草稿卡的「记上 / 付款」前要问这一句（原来只按我付的问：别人付的、只知道我的那份会被误判成分不开）。
    func isWritable(currency: String) -> Bool {
        if isShareOnly {
            return mine.isFinite && MoneyRounding.toMinorUnits(mine, code: currency).rounded() > 0
        }
        return AAMath.split(total: total, people: people, mine: mine, payerIsMe: !paidBySomeoneElse,
                            currency: currency) != nil
    }
}

/// 一张还没落库的小票（07 掌柜带路 / 18 AA / 06 进店预填）。⛔ 掌柜**不落库**：付款那一下才写（U2）。
///
/// ⚠️ `amount` 恒为**正**（用户说出口的那个数）；方向看 `entry` 与 `stickers.contains(.refund)`，
/// 落库的符号与档位请读 `signedAmount` / `ledgerEntryKind`（口径表在 `ReceiptEntry`）。
struct ReceiptDraft: Hashable {
    var shopID: UUID?
    var merchant: String?
    var amount: Double?
    var currencyCode: String
    var date: Date
    var note: String?
    var stickers: Set<Sticker>
    var source: String
    var aa: AASplitDraft?
    var location: ReceiptLocation?
    // —— 契约外补的四格（见文件头）——
    /// 哪一种钱。默认普通小票。
    var entry: ReceiptEntry = .spend
    /// 进账的来源（`entry == .income` 才有）。
    var incomeSource: IncomeSource? = nil
    /// 保到哪天（贴了「保」才有；「洗衣机保两年」= 小票日期 + 2 年）。
    var warrantyUntil: Date? = nil
    /// 店的规范名（`shopID` 解不出来时的兜底提示，例如交接草稿里只有分类名）。
    var shopName: String? = nil

    init(shopID: UUID? = nil, merchant: String? = nil, amount: Double? = nil, currencyCode: String,
         date: Date, note: String? = nil, stickers: Set<Sticker> = [], source: String = ReceiptSource.keeper,
         aa: AASplitDraft? = nil, location: ReceiptLocation? = nil, entry: ReceiptEntry = .spend,
         incomeSource: IncomeSource? = nil, warrantyUntil: Date? = nil, shopName: String? = nil) {
        self.shopID = shopID
        self.merchant = merchant
        self.amount = MockupLongSum.draftAmountOverride ?? MockupLongSum.ls(amount, code: currencyCode)   // 调试口子（长数）
        self.currencyCode = currencyCode
        self.date = date
        self.note = note
        self.stickers = stickers
        self.source = source
        self.aa = aa
        self.location = location
        self.entry = entry
        self.incomeSource = incomeSource
        self.warrantyUntil = warrantyUntil
        self.shopName = shopName
    }

    /// 落库时的档位（`Transaction.entryKind`）。nil = 普通小票。
    var ledgerEntryKind: LedgerEntryKind? {
        switch entry {
        case .spend:             return stickers.contains(.claim) ? .reimbursable : nil
        case .income:            return .income
        case .lent, .borrowed:   return .loanOut
        case .repaid, .gotBack:  return .loanRepay
        }
    }

    /// 落库时的符号（v7 口径：正 = 花出去，负 = 钱进来）。AA 时是**我的那份**。
    var signedAmount: Double? {
        let base = aa?.mine ?? amount
        guard let base else { return nil }
        let magnitude = abs(base)
        switch entry {
        case .spend:                         return stickers.contains(.refund) ? -magnitude : magnitude
        case .income, .borrowed, .gotBack:   return -magnitude
        case .lent, .repaid:                 return magnitude
        }
    }

    /// 能不能付款（07 屏大钮亮不亮）：只看金额（同 1.0 `LedgerSentenceDraft.canConfirm` 的判据）。
    var canPay: Bool { (amount ?? 0) > 0 }
}

extension ReceiptDraft {

    /// 1.0 交接草稿（快捷指令 / 截图 / 一句话记账写进 App Group 的 `TransactionDraft`）→ v7 草稿。
    ///
    /// · 店：`context` 给了就按 `categoryName` 走 `ShopNaming.resolve`（规范名、中文名、英文名都认）找到那家店的 id；
    ///   没给 / 找不到 ⇒ `shopID == nil`，`shopName` 留着原串给 07 屏提示。「Uncategorized」/ 空串 ⇒ 两格都空。
    /// · 金额：交接草稿里退款是负数（1.0 口径）⇒ 取绝对值 + 贴「退款」。
    /// · 档位：`entryKind` 照 v7 口径翻成 `entry`（loanOut 看符号分借出 / 借入，loanRepay 看符号分我还 / 还我）；
    ///   reimbursable ⇒ 贴「报销」。topUp / savingsDeposit 在 v7 里没有掌柜草稿的说法 ⇒ 当普通小票。
    /// · 共享标 / 税务标 ⇒ 贴「AA」/「税」；名单进 `aa.names`（几个人 = 名单长度，名单本身就含「我」——
    ///   同 1.0 `splitNames` 的口径；名单空就不建 `aa`，交给 18 屏的 AA 行自己问）。
    /// · 位置原样；`source` 一律 `shortcut`（交接只来自快捷指令那几条路）。
    init(legacy d: TransactionDraft, context: ModelContext? = nil) {
        let rawCategory = d.categoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        let meaningful = !rawCategory.isEmpty && rawCategory != "Uncategorized"
        var shop: TransactionCategory?
        if meaningful, let context { shop = ShopNaming.resolve(rawCategory, context: context) }

        var stickers: Set<Sticker> = []
        var entry: ReceiptEntry = .spend
        let kind = d.entryKind.flatMap(LedgerEntryKind.init(rawValue:))
        switch kind {
        case .loanOut?:       entry = d.amount < 0 ? .borrowed : .lent
        case .loanRepay?:     entry = d.amount < 0 ? .gotBack : .repaid
        case .income?:        entry = .income
        case .reimbursable?:  stickers.insert(.claim)
        default:              break
        }
        if entry == .spend, d.amount < 0 { stickers.insert(.refund) }
        if d.splitTag == Transaction.sharedSplitTag { stickers.insert(.aa) }
        if d.taxTag == Transaction.taxRelevantTag { stickers.insert(.tax) }

        let merchant = d.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let amount = d.amount == 0 ? nil : abs(d.amount)
        var aa: AASplitDraft?
        if let names = d.splitNames, !names.isEmpty, let amount {
            aa = AASplitDraft.even(total: amount, people: names.count, currency: d.currency, names: names)
        }
        self.init(shopID: shop.map(KeeperFacts.shopID(for:)),
                  merchant: merchant.isEmpty ? nil : merchant,
                  amount: amount,
                  currencyCode: d.currency.uppercased(),
                  date: d.date,
                  note: d.note,
                  stickers: stickers,
                  source: ReceiptSource.shortcut,
                  aa: aa,
                  location: d.location.map { ReceiptLocation(lat: $0.lat, lon: $0.lon, name: $0.name) },
                  entry: entry,
                  incomeSource: entry == .income ? IncomeSource(rawValue: rawCategory) : nil,
                  shopName: meaningful ? (shop?.name ?? rawCategory) : nil)
    }
}

// MARK: - 改一张小票的补丁

/// 掌柜「改」那一档要动的几格（nil = 不动）。U2 / U6 的确认弹层印它，`KeeperEngine.apply` 写它。
struct ReceiptPatch: Hashable, Codable, Sendable {
    var amount: Double?
    var date: Date?
    var note: String?
    var shopName: String?
    var addStickers: Set<Sticker> = []
    var removeStickers: Set<Sticker> = []
    var warrantyUntil: Date?

    var isEmpty: Bool {
        amount == nil && date == nil && note == nil && shopName == nil
            && addStickers.isEmpty && removeStickers.isEmpty && warrantyUntil == nil
    }
}

// MARK: - 掌柜的回法

/// 掌柜对一句话的回法（契约 §4）。
enum KeeperOutcome {
    /// 07 掌柜带路：填好给你看，付款才写。`keeperLine` 是模板句（数字从库里算，⛔ 不由模型写）。
    case draft(ReceiptDraft, keeperLine: String)
    /// 15：钱数和小票，不出百分比。
    case answer(KeeperAnswer)
    /// 改账 / 删 / 设电力 / 设额度 / 答「先问我」账单：摆一张确认小票，按「好」才 `apply`。
    case proposal(KeeperProposal)
    /// 追问（槽位缺失 / 说不清是记还是问）：一句话 + 几颗 chips。
    case followUp(question: String, chips: [String])
    /// 拒绝 / 闲话一句（短句、不说教，已过 `KeeperWords.sanitize`）。
    case say(String)
    /// 模型不可用：UI 把掌柜条置灰「掌柜不在，点店面进店」。
    case unavailable
    /// 摆一张卡 / 带去某一页（AI 接口批 F5，规格 §9 第 6 步；契约 §2.18）：「看上个月的月结单」「8 号那天买了什么」这类规则认得出的句子。
    /// 会话编排拿到就交给展示出口（`AssistantPresenter`）。⚠️ 只有 `KeeperEngine.reply` 会给这一档；老路的 `handle` 不给
    /// （老路的壳不认识展示出口，`handle` 的行为不变）。
    case present(KeeperPresentRequest)
}

/// 15 屏的答案块。
struct KeeperAnswer: Hashable {
    /// ANS 块标题：「本月 · 咖啡」/ "THIS MONTH · COFFEE"。
    var k: String
    /// 大字钱数（一个币种一个数；多币种时只放主币种，别的币种写进 `text`）。
    var big: String?
    /// 事实句（模板拼接；没有百分比）。下面 `say` 有值时它不上屏（会话流用 `say` 和结构化的几格），
    /// 只留给按同一份事实对字的读者（`get_spending(show: true)` 那张卡与它逐字比，AIB3SpendingTests）。
    var text: String
    /// 命中的小票（最新在前，最多 20 张；屏上印前三张）。
    var receiptIDs: [UUID]
    /// 追问贴纸。
    var chips: [String]

    // —— V2A（2026-11-11）：问花掉多少（`KeeperEngine.answer(for:)` 的 `.totals` 那一支）才填的几格；
    //    别的支、钱庄的答案都不填（nil），映射照旧拿 `text` 拆（`KeeperChatMapper.answerParts`）。

    /// 掌柜那一句（稿图 15「这个月咖啡 £73.80，10 次，比上月同期多 £6；额度还剩 £46.20。」，`KeeperCopy.answerSay`）。
    var say: String? = nil
    /// 卡上「10 张」的张数（= 大数那一批小票的张数）。
    var count: Int? = nil
    /// 卡上「· 星巴克 7 张」：问一家店、店里有突出的一家时才有。
    var top: KeeperAnswerTop? = nil
    /// 口径小字（「只算店里的小票，退款抵减」）；nil = 不印。
    var note: String? = nil
    /// 卡底「去咖啡铺 ›」：问的是一家店时那家店；不是问店 = nil。
    var shop: KeeperAnswerShop? = nil
    /// 别的币种（第五轮 R5A · 稿图 187，UI-SPEC §3.24）：卡上大数下面那行「另有 €40 · 1 张」与小票里的币种小标题；
    /// `receiptIDs` 里它们的行排在主币种的后面。nil = 只有一个币种。问花了多少、钱庄的「谁 / 哪几张 / 收回还出」几支填。
    var others: KeeperAnswerOthers? = nil
}

/// 答案卡上「星巴克 7 张」那一家（商户名照小票，张数 = 这一家在大数那批里的正数小票张数）。
struct KeeperAnswerTop: Hashable {
    var name: String
    var count: Int
}

/// 答案卡底「去咖啡铺 ›」那家店：`id` = `TransactionCategory.id`（去 `.shop(id)`），`name` = 按回答的语言印的店名（「咖啡」/ "Coffee"）。
struct KeeperAnswerShop: Hashable {
    var id: UUID
    var name: String
}

/// 掌柜摆出来的确认小票（STSheet.keeperConfirm 用它）。
struct KeeperProposal: Hashable, Identifiable {
    var id: UUID
    var summaryZh: String
    var summaryEn: String
    /// 后果行（47 屏那种：店本月变多少、账本那格、章收回几个、电力退回多少……）。按当时的语言已经渲染好，
    /// 每行 =「标签 · 值」；要分两栏印（稿里 `rc` 的 lines）读 `lines`。
    var consequences: [String]
    var kind: Kind
    /// 同 `consequences`，分成标签与值两栏（47 屏「吃饭铺 | 本月变成 £363.50 · 11 次」）。契约外补的一格。
    var lines: [KeeperLine] = []
    /// 用户当时那句话（回执的 detail 带着它：52 屏「掌柜做的（带『掌柜』标和你当时那句话）」）。
    var utterance: String = ""

    enum Kind: Hashable {
        case setPower(Double)
        case removePower
        case edit(receiptID: UUID, patch: ReceiptPatch)
        case delete(receiptID: UUID)
        /// 批量改（1.0 `BulkLedgerEdit`）：`token` 找回引擎内存里的那张预览。
        case batch(count: Int, token: String)
        case rule(merchant: String, shop: String)
        // —— 契约外补的四档（见文件头）——
        /// 按店额度：`shop` = 店的规范名。
        case setLimit(shop: String, amount: Double)
        case removeLimit(shop: String)
        /// 「电费 68」答「先问我」账单：`name` = 模板的商户名。
        case postDueBill(name: String, amount: Double)
        /// 给已有小票贴 / 揭贴纸（「这个贴税」）。
        case sticker(receiptID: UUID, add: Sticker)
        // —— AI 接口批 F5 补的两档（规格 §9 第 5 步「掌柜补提案：撤销、收摊」；契约 §2.18）——
        /// 撤销一条回执（「撤销」「撤回刚才那次」）：按「好」才 `HistoryEngine.undo(_:actor: .keeper)`。
        case undo(recordID: UUID)
        /// 收摊 / 补收某一天（「帮我收摊」「把昨天的补收了」）：按「好」才 `DayCloseEngine.close`。
        case closeDay(dayKey: String)
    }

    func summary(lang: String = AppLanguage.current) -> String {
        L(zh: summaryZh, en: summaryEn, lang)
    }
}

/// 确认小票上的一行：标签 + 值。
struct KeeperLine: Hashable, Sendable {
    var label: String
    var value: String
    var joined: String { label.isEmpty ? value : "\(label) · \(value)" }
}

// MARK: - 引擎协议

@MainActor protocol KeeperEngineProtocol {
    func handle(_ text: String, context: ModelContext) async -> KeeperOutcome
    func apply(_ proposal: KeeperProposal, context: ModelContext) throws -> ChangeRecord
    var isAvailable: Bool { get }
}

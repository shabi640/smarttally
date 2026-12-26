//
//  KeeperChatModel.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.5；归属：总控。视图在 Screens/Keeper/Chat/，归 A1 / A2 / A3）
//
//  掌柜频道的会话流（稿图 15、73–92；UI-SPEC §3.18）。一轮 = 你的一句 + 掌柜的一句（可以没有）+ 几块卡。
//  块的种类就是稿图 kit.js 里那几个名字：`draftCard` `confirmCard` `stub` `ansCard`(+`cfoot`) `picks` `gostrip` `dayCard`
//  `thinking`，加上月结单卡、趋势卡、电力条、同意卡、连不上、要联网。
//
//  谁往里放：
//  · 掌柜引擎的回法（端侧 / 规则 / 云端抽取）经 `KeeperChatMapper`（A3）换成块；
//  · 带工具的那条路经展示出口 `AssistantPresenter`（B1）和预览存储 `AssistantPreviewStore`（C1）放；
//  · 稿图屏的 prepare 直接 `KeeperChat.shared.begin(…)` 再 `turn.add(…)`。
//  只在内存里：App 被系统结束就没了（UI-SPEC §3.18；所以刚打开是 90 屏的空状态）。
//
//  ⚠️ 两条纪律（都栽过，见 docs/v7/U6-NOTES.md ⑥-2 与 CLAUDE.md 的类型深度那条）：
//  · **卡的数据一律是引用类型（final class）**，视图只存一个指针。⛔ 视图属性里别按值存 `ReceiptDraft` / `KeeperProposal` /
//    `STRoute` / `AssistantJSON` 这类枚举套枚举的大值 —— 确认弹层按值存 `KeeperProposal` 实拍一弹出就崩过。
//  · **块 → 视图只在一处分派**（`KeeperChatBlockView`，A3），每个 case 擦成 `AnyView`；十几档的 `switch` 直接写进
//    `@ViewBuilder` 会把视图类型嵌到十几层深，真机 1 MB 的栈撑不住（模拟器 8 MB 测不出来）。
//
//  与旧的 `KeeperTranscript`（Screens/Keeper/KeeperTranscript.swift，一轮 = 一个 `KeeperOutcome`）的关系：
//  骨架阶段两套并存、`KeeperHome` 还在画旧的；单元 A3 把 `KeeperHome` 迁到这一套并退掉旧的。
//

import Foundation
import Observation

// MARK: - 会话流

@Observable @MainActor
final class KeeperChat {

    /// 全 App 一段对话（掌柜条在每个频道都在，同一个掌柜）。
    static let shared = KeeperChat()

    private(set) var turns: [KeeperChatTurn] = []

    init() {}

    /// 90 屏的空状态：一句都还没说过。
    var isEmpty: Bool { turns.isEmpty }

    /// 开一轮。`said` 为空 = 掌柜自己起的一轮（没有 YOU 那一条）。`scrollsIntoView`：说话进来的要滚到底，稿图 prepare 塞的不要。
    @discardableResult
    func begin(said: String, at: Date? = nil, scrollsIntoView: Bool = true) -> KeeperChatTurn {
        let turn = KeeperChatTurn(said: said, at: at ?? StreetClock.now(), scrollsIntoView: scrollsIntoView)
        turns.append(turn)
        return turn
    }

    /// 清掉这段对话（单测；设置里撤回联网同意时）。
    func reset() { turns = [] }
}

/// 会话流里的一轮。
@Observable @MainActor
final class KeeperChatTurn: Identifiable {
    let id = UUID()
    let at: Date
    /// 你说的那句（空 = 没有 YOU 那一条）。
    let said: String
    let scrollsIntoView: Bool
    /// 掌柜的一句（稿图 `say`）。画在卡的上面，不管它和卡谁先到；nil = 这一轮没有话（78 的 AA 草稿、91 的确认小票）。
    /// 例外（UX1 · D2）：这一轮打头的同意卡（以及紧跟着、答了「好」的那一张）排在这句话**之前** ——
    /// 先问要不要联网、再是掌柜的回答（`KeeperChatTurnOrder`，`KeeperChatViews.swift`）。
    var say: KeeperSay?
    /// 这一轮的卡，按摆出来的先后。
    private(set) var blocks: [KeeperChatBlock] = []
    /// 掌柜在想（稿图 88：头像 + 三颗方块 +「掌柜在翻账本」）。
    var isThinking = false

    init(said: String, at: Date, scrollsIntoView: Bool = true) {
        self.said = said
        self.at = at
        self.scrollsIntoView = scrollsIntoView
    }

    func add(_ block: KeeperChatBlock) { blocks.append(block) }

    /// 把一块换成另一块（例：同意卡答完之后换成结果）。找不到就追加。
    func replace(_ id: UUID, with block: KeeperChatBlock) {
        if let index = blocks.firstIndex(where: { $0.id == id }) { blocks[index] = block } else { blocks.append(block) }
    }

    func remove(_ id: UUID) { blocks.removeAll { $0.id == id } }
}

/// 掌柜的一句。`bold` = 句子里要加粗的那几段（照 `STStripPart`）。
struct KeeperSay: Hashable, Sendable {
    var text: String
    var bold: [String] = []

    init(_ text: String, bold: [String] = []) {
        self.text = text
        self.bold = bold
    }
}

/// 会话流里的一块。每一档装的都是引用类型。
enum KeeperChatBlock: Identifiable {
    /// 草稿卡（73 / 78 / 85）。A1。
    case draft(KeeperDraftCardModel)
    /// 确认小票（74 / 75 / 77 / 91 / 92）。A1。
    case confirm(KeeperConfirmCardModel)
    /// 回执卡 / 没办 / 没办成 / 过期 / 等着（74–76 / 87）。A1。
    case stub(KeeperStubModel)
    /// 答案卡 + 卡底（15 / 79 / 80 / 84）。A2。
    case answer(KeeperAnswerCardModel)
    /// 一行小票卡（84 的「打开刚才那笔」）。A2。
    case receiptRow(KeeperReceiptRowModel)
    /// 月结单卡（81）。A2。
    case statement(KeeperStatementCardModel)
    /// 趋势卡（82）。A2。
    case trend(KeeperTrendCardModel)
    /// 某一天的卡（83）。A2。
    case day(KeeperDayCardModel)
    /// 街上那一条电力条（82）。A2。
    case power(KeeperPowerBlockModel)
    /// 追问贴纸 / 卡后面那排贴纸 /「看完整说明 ›」/「再试一次」（85 / 86 / 88）。A2。
    case picks(KeeperPicksModel)
    /// 去处条（86 / 87）。A2。
    case gostrip(KeeperGoStripModel)
    /// 联网同意卡（88）。A3。
    case consent(KeeperConsentCardModel)
    /// 「这句要联网才答得了」下面那颗「让掌柜联网」。A3。
    case needsCloud(KeeperNeedsCloudModel)
    /// 卡后面的掌柜一句（第四轮 W7b · 稿图 169 / 170）：停下 / 一分钟到点时，这一轮已经摆了卡（办成的回执卡、还等着按的草稿卡）——
    /// 那一句排在卡的后面、「再试一次」前面（「上面这张草稿还在」）。一轮的 `say` 永远画在卡上面，这种话放不进去。
    case line(KeeperLineModel)

    var id: UUID {
        switch self {
        case .draft(let m): return m.id
        case .confirm(let m): return m.id
        case .stub(let m): return m.id
        case .answer(let m): return m.id
        case .receiptRow(let m): return m.id
        case .statement(let m): return m.id
        case .trend(let m): return m.id
        case .day(let m): return m.id
        case .power(let m): return m.id
        case .picks(let m): return m.id
        case .gostrip(let m): return m.id
        case .consent(let m): return m.id
        case .needsCloud(let m): return m.id
        case .line(let m): return m.id
        }
    }
}

/// 卡后面的那一句（`KeeperChatBlock.line`）。样子同一轮的 `say`（掌柜头像 + 纸白气泡）。
@MainActor
final class KeeperLineModel: Identifiable {
    let id = UUID()
    let say: KeeperSay
    init(_ say: KeeperSay) { self.say = say }
}

// MARK: - 卡共用的小类型

/// 草稿卡 / 确认小票的去向（稿图 76 的四种结果 + 87 的「等着」）。
enum KeeperCardState: Equatable, Sendable {
    /// 摆着，等你按。
    case pending
    /// 办成了。视图把这一轮收成一行回执卡（卡自己的 `outcome`）。
    case applied
    /// 你按了「算了」→ 虚线空框「没办」。
    case declined
    /// 没办成 → 橙道 + 一行原因；不自动重试。
    case failed
    /// 摆了 10 分钟没按 → 虚线空框「过期」。
    case expired

    var isPending: Bool { self == .pending }
}

/// 确认小票上的一行：标签 + 值；`emphasis` 是值里要荧光黄底加粗的那一段（「£32.00 → **£23.00**」里的后半）。
struct KeeperCardLine: Hashable, Sendable {
    var label: String
    var value: String
    var emphasis: String?

    init(_ label: String, _ value: String, emphasis: String? = nil) {
        self.label = label
        self.value = value
        self.emphasis = emphasis
    }
}

/// 点了之后去哪 / 做什么。卡底的钮、贴纸、去处条、回执行都用它；执行在 `KeeperChatActions.perform`。
enum KeeperLinkTarget: Hashable {
    /// 切到那个频道（nil = 留在当前频道）再 push 一页。⛔ 不走深链（深链会清栈、收弹层，规格 §4.1）。
    case route(STRoute, channel: STChannel?)
    /// 只切频道。
    case channel(STChannel)
    /// 开一张弹层。
    case sheet(STSheet)
    /// 去账本频道并展开那一天。
    case ledgerDay(dayKey: String)
    /// 当作你说的下一句发给掌柜（追问贴纸、例句）。
    case say(String)
    /// 连不上之后的「再试一次」：把那一句原样再发一遍。
    case retry(utterance: String)
    /// 摆出联网同意卡。
    case consent
}

/// 一颗带字的钮 / 一行链接。
struct KeeperCardLink: Hashable {
    var title: String
    var target: KeeperLinkTarget

    init(_ title: String, _ target: KeeperLinkTarget) {
        self.title = title
        self.target = target
    }
}

/// 一颗贴纸。`lime` = 会改东西的那张（荧光黄，稿图 15 的「额度改成 £150」）。默认点了就是把字当下一句话发出去。
struct KeeperChip: Hashable {
    var title: String
    var lime: Bool
    var target: KeeperLinkTarget

    init(_ title: String, lime: Bool = false, target: KeeperLinkTarget? = nil) {
        self.title = title
        self.lime = lime
        self.target = target ?? .say(title)
    }
}

// MARK: - 纸的三张卡（A1 画；C1 / C2 / C3 / A3 填）

/// 草稿卡：还没打出来的小票（稿图 73 / 78 / 85）。「付款」才写，写的就是 `draft`（`ReceiptWriter.pay`）。
@Observable @MainActor
final class KeeperDraftCardModel: Identifiable {
    let id = UUID()
    /// 预览 id（`p_81`）。钮按下去调 `KeeperChatActions`，再到 `AssistantPreviewStore.resolve`。
    let previewID: String
    /// 草稿。用户点了候选店会改它的 `shopID`；「以后都记到这家店」的开关是 `learnRule`。
    var draft: ReceiptDraft
    /// 「以后 星巴克 都记到咖啡铺」开着没有。nil = 这张卡不印这一行（没有商户、钱庄的草稿）。
    var learnRule: Bool?
    /// 缺店时的候选店（最多 3 家）；空 = 店已经定了。
    let candidateShopIDs: [UUID]
    /// 你当时那句话。
    let utterance: String
    var state: KeeperCardState = .pending
    /// 办完之后这一轮剩下的那一行（`state != .pending` 时由预览存储填好）。
    var outcome: KeeperStubModel?
    /// 工具循环同一步里一起摆、一起等的那几张共用一个（第六轮 R6C）；nil = 没和别的卡同一步。
    /// 只给视图分组用（一步 ≥ 2 张时卡下面只在最后一张底下印一句），⛔ 不进评测出口、不回给模型。
    var stepID: UUID?

    init(previewID: String, draft: ReceiptDraft, learnRule: Bool? = nil, candidateShopIDs: [UUID] = [], utterance: String = "") {
        self.previewID = previewID
        self.draft = draft
        self.learnRule = learnRule
        self.candidateShopIDs = candidateShopIDs
        self.utterance = utterance
    }
}

/// 确认小票（稿图 74 / 75 / 77 / 91 / 92）。上面的每个字都是 App 从预览里拼的（UI-SPEC §3.18 规矩 2），视图只管画。
@Observable @MainActor
final class KeeperConfirmCardModel: Identifiable {

    enum Tone: Equatable, Sendable {
        /// 平常的：页眉右边「No.P-82」，「好」荧光黄。
        case normal
        /// 删除类：页眉右边橙字「删除 · 能撤销」，「好 · 删掉」橙色。
        case destructive
        /// 撤销不了的（开关、主币种）：页眉右边橙字「撤销不了」，「好」仍是荧光黄。
        case irreversible
    }

    let id = UUID()
    let previewID: String
    /// 页眉上的号（「P-82」，由预览 id 来）。
    let number: String
    /// 标题一行（「改金额 · 星巴克」）。
    let title: String
    /// 标题下面那行灰字（「你说：『刚才那笔改成 23』」/「14:05 那条回执 · 掌柜做的」）；nil = 不印。
    let said: String?
    /// 印出是哪一张 / 批量的 3 行样例；空 = 不印。
    let rows: [STReceiptRowModel]
    /// 后果行。
    let lines: [KeeperCardLine]
    /// 橙色竖线的提示（有连带的、不符合直觉的事）；nil = 没有。
    let warn: String?
    let tone: Tone
    /// 「好」那颗钮上的字和图标（「好」check /「好 · 删掉」x /「好 · 搬 12 张」check /「好 · 撤回去」undo /「好 · 收摊」moon）。
    let okTitle: String
    let okIcon: String
    var state: KeeperCardState = .pending
    var outcome: KeeperStubModel?
    /// 工具循环同一步里一起摆、一起等的那几张共用一个（第六轮 R6C）；nil = 没和别的卡同一步。
    /// 只给视图分组用，⛔ 不进评测出口、不回给模型。
    var stepID: UUID?

    init(previewID: String, number: String, title: String, said: String? = nil, rows: [STReceiptRowModel] = [],
         lines: [KeeperCardLine] = [], warn: String? = nil, tone: Tone = .normal, okTitle: String, okIcon: String = "check") {
        self.previewID = previewID
        self.number = number
        self.title = title
        self.said = said
        self.rows = rows
        self.lines = lines
        self.warn = warn
        self.tone = tone
        self.okTitle = okTitle
        self.okIcon = okIcon
    }
}

/// 回执卡标题里夹的那颗方向标（稿图 94 / 95，N5）：「Nando's £24 → 吃饭铺〔我欠〕小李 £24」= before + 标 + after。
/// `title` 仍是整句的纯字（读屏、单测、撤销之后划线都照它）；视图有它就照三段画。
struct KeeperStubTitleTag: Hashable, Sendable {
    var dir: STDebtDirection
    var before: String
    var after: String

    /// 整句的纯字：「Nando's £24 → 吃饭铺 我欠 小李 £24」。
    func plain(_ lang: String) -> String { [before, dir.word(lang), after].filter { !$0.isEmpty }.joined(separator: " ") }
}

/// 回执卡：一轮办完之后剩下的一行（稿图 74–76 / 87 / 98 的 `stub`）。
/// 撤销之后（98）不换模型：那条回执在库里撤过了，视图就把这一行画成灰纸（`KeeperStubUndone.face`，每次画时去库里看）；
/// 底下添的那一条「已撤」也是一个 `KeeperStubModel`（`undid` 有值）。
@MainActor
final class KeeperStubModel: Identifiable {

    enum Style: Equatable, Sendable {
        /// 办成：纸白条 + 左边一道荧光黄 + 橙框小章（那条回执之后撤过了 = 灰纸，由视图按库画，不是这里的一档）。
        case done
        /// 没办 / 过期 / 等着：虚线空框。
        case off
        /// 没办成：左边橙道 + 橙底章。
        case fail
    }

    let id = UUID()
    /// 章上的字（已 记 / 已 改 / 已 删 / 已 收 / 已 还 / 没 办 / 没办成 / 过 期 / 等 着；英文 LOGGED / EDITED / DELETED / RECEIVED / PAID /
    /// NOT DONE / FAILED / EXPIRED / WAITING）。
    let stamp: String
    let title: String
    /// 标题下面那行小字。
    let sub: String?
    /// 右边的「+1 章」贴纸（有才贴）。
    let gain: String?
    /// 那条回执的 id：有就画「撤销」；撤过了整行变灰纸（视图自己去库里看）。nil = 不进回执的那几种（开关、主币种）、没办成的、「已撤」那一条。
    let recordID: UUID?
    let style: Style
    /// 点这一行去它改的那样东西。
    let link: KeeperLinkTarget?
    /// 「已撤」那一条（98 底下添的）：撤回去的是哪条回执。点它去那条回执改的那样东西（点的时候现查，`KeeperStubUndone.link`）；
    /// `link` 有值时先用 `link`。nil = 不是「已撤」。
    let undid: UUID?
    /// 标题里夹的方向标（牵涉欠条的回执，N5）；nil = 标题就是一句纯字。
    let titleTag: KeeperStubTitleTag?
    /// 小字里要加粗的那几段（照 `KeeperSay.bold`；第六轮 R6B：不是主币种的回执，时刻后面那截「JPY 日元」黑色加粗）。空 = 小字一整句灰字。
    let subBold: [String]

    init(stamp: String, title: String, sub: String? = nil, gain: String? = nil, recordID: UUID? = nil,
         style: Style = .done, link: KeeperLinkTarget? = nil, undid: UUID? = nil, titleTag: KeeperStubTitleTag? = nil,
         subBold: [String] = []) {
        self.stamp = stamp
        self.title = title
        self.titleTag = titleTag
        self.subBold = subBold
        self.sub = sub
        self.gain = gain
        self.recordID = recordID
        self.style = style
        self.link = link
        self.undid = undid
    }
}

// MARK: - 块的那几张（A2 画；B1 / B2 / B3 / A3 填）

/// 答案卡（稿图 15 / 79 / 80 / 84）：黑块（小标题、荧光黄大数、一句、口径小字）+ 贴一张小票（先印 3 行，就地展开到 20 行）
/// + 卡底（左：展开 / 收起；右：去完整页）+ 一排追问贴纸。
@Observable @MainActor
final class KeeperAnswerCardModel: Identifiable {
    /// 没展开时印几行。`nonisolated`：一个常数，卡底那颗钮的文案（不在主 actor 上的纯函数）也要读它。
    nonisolated static let collapsedRows = 3

    let id = UUID()
    /// 小标题（「COFFEE · 11 月到今天」）。
    let k: String
    /// 大数（一个币种一个数；多币种时别的币种写进 `text`）。
    let big: String?
    /// 大数旁边那一句。
    let text: KeeperSay
    /// 口径和直觉不一样时的一行小灰字（「搜索口径：命中的行带符号相加，退款会抵减」）；nil = 不印。
    let note: String?
    /// 命中的小票，新的在上，最多 20 张（屏上先印 3 张；行的写法照 `KeeperAnswerRows`，钱庄的行照钱庄页）。
    let receiptIDs: [UUID]
    /// 一共命中几张（比 `receiptIDs.count` 大就是「超过 20 张」）。
    let total: Int
    /// 卡底右边那颗（「看全部 41 张 ›」→ 搜索页带筛选 /「去咖啡铺 ›」/「去钱庄 · 借还 ›」）；nil = 没有。
    let more: KeeperCardLink?
    /// 卡后面那排追问贴纸。
    let chips: [KeeperChip]
    /// 行怎么画：小票（默认）/ 我欠别人的欠条（稿图 94，N5：`receiptIDs` 是欠条的 id，一张一行、印还剩多少、名字后面带种类标和「我欠」，
    /// 点一行开那张欠条的弹层 96）。
    let rowKind: KeeperAnswerRowKind
    /// 钱两个方向都有时黑块里分开印的几栏（第四轮 W12 · RULINGS H4-97 · 稿图 174，`AssistantAnswerSplit`）。有它时黑块不印 `big` / `text` /
    /// `note`，印几栏和它自己那行小字（`big`、`note` 这时由出卡的一方给 nil；`text` 照旧留着给按同一份事实对字的读者）。nil = 照旧。
    let split: KeeperAnswerSplit?
    /// 别的币种（第五轮 R5A · 稿图 187 / 188，`KeeperAnswerOthers`）：大数下面单起一行「另有 €40 · 1 张」（分栏的卡写在栏下，
    /// 这一行不印）；下面的小票主币种的行在前、每个别的币种前面一道小标题（`KeeperAnswerSections`）。nil = 只有一个币种（照旧）。
    /// ⚠️ `big` 与 `text` 里的张数由出卡的一方只算主币种（187 第 1 条）。
    let others: KeeperAnswerOthers?
    var expanded = false

    init(k: String, big: String?, text: KeeperSay, note: String? = nil, receiptIDs: [UUID] = [], total: Int? = nil,
         more: KeeperCardLink? = nil, chips: [KeeperChip] = [], rowKind: KeeperAnswerRowKind = .receipts,
         split: KeeperAnswerSplit? = nil, others: KeeperAnswerOthers? = nil) {
        self.k = k
        self.rowKind = rowKind
        self.split = split
        self.others = others
        self.big = big
        self.text = text
        self.note = note
        self.receiptIDs = Array(receiptIDs.prefix(AssistantLimits.readMaxRows))
        self.total = total ?? receiptIDs.count
        self.more = more
        self.chips = chips
    }
}

/// 答案卡的行是什么（N5）。
enum KeeperAnswerRowKind: Equatable, Sendable {
    case receipts
    /// 我欠别人的欠条（94）。
    case iOweIOUs
}

/// 一行小票卡（`show_receipt`）：点了才进小票页。
@MainActor
final class KeeperReceiptRowModel: Identifiable {
    let id = UUID()
    let receiptID: UUID
    init(receiptID: UUID) { self.receiptID = receiptID }
}

/// 月结单卡（81）。卡上的数就是 `show_statement` 返回给模型的那一份（`data`）。
@MainActor
final class KeeperStatementCardModel: Identifiable {
    let id = UUID()
    let data: KeeperStatementCardData
    let chips: [KeeperChip]
    init(data: KeeperStatementCardData, chips: [KeeperChip] = []) {
        self.data = data
        self.chips = chips
    }
}

/// 趋势卡（82）。
@MainActor
final class KeeperTrendCardModel: Identifiable {
    let id = UUID()
    let data: KeeperTrendCardData
    init(data: KeeperTrendCardData) { self.data = data }
}

/// 某一天的卡（83）。
@Observable @MainActor
final class KeeperDayCardModel: Identifiable {
    let id = UUID()
    let data: KeeperDayCardData
    let chips: [KeeperChip]
    var expanded = false
    init(data: KeeperDayCardData, chips: [KeeperChip] = []) {
        self.data = data
        self.chips = chips
    }
}

/// 街上那一条电力条（82：`get_budget(show: true)` 问电力时直接用它，不另画）。画的时候现读 `PowerEngine.status`。
@MainActor
final class KeeperPowerBlockModel: Identifiable {
    let id = UUID()
    let currency: String
    init(currency: String) { self.currency = currency }
}

/// 一排贴纸（追问、候选、「看完整说明 ›」、「再试一次」）。
/// 第四轮 W7（稿图 172，UI-SPEC §3.23，清单 B6）：模型 `ask_choice` 摆的那一排，问题过去之后（答过了 / 换了话题 / 那一轮没发成）
/// 灰掉、点不了、留在原地；答过了的那一颗留实线边 + 一个勾（`took`）。别的贴纸（再试一次、卡后面的、例句）不会变灰。
@Observable @MainActor
final class KeeperPicksModel: Identifiable {
    let id = UUID()
    let items: [KeeperChip]
    /// 这一排的问题已经过去了：灰掉、点不了。
    private(set) var isPast = false
    /// 答过了：点的是哪一颗（那一颗留实线边 + 勾）；nil = 没答（换了话题 / 那一轮没发成 / 过期）。
    private(set) var took: String?
    /// 点之前现问一次：这个问题还挂着吗（工具循环在 `ask_choice` 摆出这一排时接上；nil = 不是追问那一排，一直能点）。
    @ObservationIgnored var isAnswerable: (() -> Bool)?

    init(_ items: [KeeperChip]) { self.items = items }

    /// 问题过去了（换了话题 / 那一轮没发成 / 过期）：整排灰掉。已经答过的勾留着。
    func markPast() { isPast = true }

    /// 答过了：整排灰掉，点的那一颗（`title` 与贴纸上的字逐字相同）留勾。
    func markTook(_ title: String) {
        isPast = true
        took = title
    }

    /// 点了一颗（`KeeperPicksView` 调）：问题已经过去（灰了，或者还没来得及灰、但工具循环说它不挂着了）⇒ 这一下不发、整排灰掉，回 false；
    /// 追问那一排点了一颗 ⇒ 先整排灰掉（不能再点第二颗），答到了工具循环再给那一颗打勾；别的贴纸照常发出去。
    @discardableResult
    func tap(_ chip: KeeperChip, actions: KeeperChatActions) -> Bool {
        if isPast { return false }
        if let isAnswerable {
            guard isAnswerable() else {
                markPast()
                return false
            }
            markPast()
        }
        actions.perform(chip.target)
        return true
    }
}

/// 去处条（86 / 87）：跳了页面或开了弹层之后留在会话流里的一条，回来还在，点一下再去一次。
/// `@Observable`：带去页面办的那次交接了结之后，小字会换（FX-F · SD2），视图（`KeeperGoStripView` 在 body 里读 `sub`）跟着刷新。
@Observable @MainActor
final class KeeperGoStripModel: Identifiable {
    let id = UUID()
    /// 去了哪儿（「固定账单」「开新店 · 宠物」）。
    let title: String
    /// 一行小字（「已带你去过 · 点这儿再去一次」「填好了 · 还没开张 · 点这儿回到那一页」）。
    /// 带去页面办的那次交接了结（办成 / 到期作废 / 了结成没办）之后换成「已带你去过 · 点这儿再去一次」（`AssistantPageHandoff.run`）。
    var sub: String?
    /// 左边方块里的图标（STIcon 的名字；默认箭头）。
    let icon: String
    let target: KeeperLinkTarget

    init(title: String, sub: String? = nil, icon: String = "send", target: KeeperLinkTarget) {
        self.title = title
        self.sub = sub
        self.icon = icon
        self.target = target
    }
}

// MARK: - 同意 / 要联网（A3 画；F5 接）

/// 联网同意卡（88；字在 `AssistantConsentCopy`）。答完之后这一块留着，按 `decision` 画成答过的样子。
@Observable @MainActor
final class KeeperConsentCardModel: Identifiable {
    let id = UUID()
    /// 摆卡时手机上有没有 Apple 智能（决定「先不用」那一行怎么写）。
    let onDeviceReady: Bool
    /// 摆卡之前你说的那句（答完接着办它）；从设置或「让掌柜联网」进来的没有。
    let heldUtterance: String?
    /// 你的答复；nil = 还没答。
    var decision: AssistantConsent?
    /// 这张卡写的是哪一区（下一版 · 中国内地）：卡上发到哪、留多久、隐私政策那几处字跟它走，点「好，可以」时把这一区记成同意的那一区
    /// （`KeeperConversation.answerConsent`）。默认 = 显示用的那一区（`KeeperRegion.current`）；转发服务说的一区与同意对不上而重摆的卡（`landRegionChanged`）显式传服务器说的。
    let region: KeeperRegion
    /// 点「好，可以」之后要替他做的那件事（POST-1.0 1.8，`SubscribeConsentGate`）：没点过同意的人在订阅页 / 设置 › 订阅上点了「开始订阅」或兑码、
    /// 被先送来答同意卡时，卡上记着他原本要做哪一件；点「好，可以」之后订阅页一出来就替他按那颗钮。别处摆的卡一律 nil、行为不变。
    /// 是 `var`：会话流最后一轮已经摆着一张还没答的卡时，这次被送来的人不另摆第二张，把这次要做的事记到那张旧卡上（`SettingsConsentToggle.showCard`）。
    var then: StoreAction?
    /// 这是「再摆」的那张卡（下一版 · 截图记账，题 490 / 491 = A）：点过 1.0 的卡、订着、同意的那一区是美国的人，更新后第一次对掌柜说话时摆的
    /// （`KeeperConversation.submit` 里 `AssistantConsentStore.repromptDue`）。页眉右边换成「新加了一行 · 设置里能关」（`AssistantConsentCopy.tag(reprompt:_:)`，
    /// 经 `KeeperConsentCardText.tag`）；其余字和第一次摆的美国卡一样。第一次摆的 / 别处摆的（设置、订阅页前、换区重摆）一律 false。
    let reprompt: Bool

    init(onDeviceReady: Bool, heldUtterance: String? = nil, region: KeeperRegion = KeeperRegion.current, then: StoreAction? = nil,
         reprompt: Bool = false) {
        self.onDeviceReady = onDeviceReady
        self.heldUtterance = heldUtterance
        self.region = region
        self.then = then
        self.reprompt = reprompt
    }
}

/// 端侧 / 规则办不了的那一句下面的钮（「让掌柜联网」）。
@MainActor
final class KeeperNeedsCloudModel: Identifiable {
    let id = UUID()
    /// 办不了的那一句（同意之后原样再办一遍）。
    let utterance: String
    init(utterance: String) { self.utterance = utterance }
}

// MARK: - 钮按下去

/// 会话流里所有的钮都走这里。闭包由会话编排（F5）和预览存储（C1）在启动时接上；没接的时候什么都不做
/// （稿图屏、卡片的单测就是这个状态）。卡片视图（A1 / A2 / A3）只调这几个方法，⛔ 不自己碰路由、不自己写库。
@MainActor
final class KeeperChatActions {

    static let shared = KeeperChatActions()

    /// 草稿卡「付款 / 记上」、确认小票「好」。
    var approve: (_ previewID: String) -> Void = { _ in }
    /// 「算了」。
    var decline: (_ previewID: String) -> Void = { _ in }
    /// 草稿卡「改一下」：去预填好的进店页（07 / 18），在那一页按付款同样算数。
    var edit: (_ previewID: String) -> Void = { _ in }
    /// 回执卡上的「撤销」（直接撤，同 52 屏那一行；不经模型）。
    var undo: (_ recordID: UUID) -> Void = { _ in }
    /// 贴纸、卡底的钮、去处条、回执行。
    var perform: (_ target: KeeperLinkTarget) -> Void = { _ in }
    /// 同意卡的两颗钮。
    var answerConsent: (_ card: KeeperConsentCardModel, _ granted: Bool) -> Void = { _, _ in }
    /// 「让掌柜联网」那颗钮，带着点的是哪一颗（第四轮 W7 · 审查清单 B12：会话流里可能有好几颗，各押着各的那一句）。
    /// 会话编排接上；没接（老路、稿图屏）⇒ `tapTurnOnCloud` 照旧发 `.consent`。
    var turnOnCloud: ((_ block: KeeperNeedsCloudModel) -> Void)?

    init() {}

    /// 点了某一颗「让掌柜联网」（`KeeperNeedsCloudView` 调）。
    func tapTurnOnCloud(_ block: KeeperNeedsCloudModel) {
        if let turnOnCloud { turnOnCloud(block) } else { perform(.consent) }
    }
}

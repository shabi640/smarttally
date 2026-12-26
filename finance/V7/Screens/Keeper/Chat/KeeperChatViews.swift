//
//  KeeperChatViews.swift
//  finance · v7 AI 接口批 · 会话流的一轮与块的分派（单元 A3；契约 docs/v7/ai/AI-CONTRACTS.md §2.5、§3）
//
//  一轮的样子（UI-SPEC §3.18）：你的一句（纸白条，YOU · 时间）→ 掌柜的一句（黑头像 + 气泡，可以没有）→ 这一轮的卡 →（在想）。
//  稿图里会话流用的是紧凑的那两种（kit.js `you` / `say` = kit.css `.q.cmp` / `.sk.cmp`，比 15 旧稿的 `.q` / `.sk` 小一号）：
//  设计层只有大的那两种（`STQuestionCard` / `STKeeperBubble`，别的屏还在用），紧凑的在这里照 kit.css 写（契约 §1.1：卡要的新组件在本目录自己写）。
//  块 → 视图**只在这里分派一次**，每一档擦成 `AnyView`：十几档的 switch 直接写进 `@ViewBuilder` 会把类型嵌到十几层深
//  （真机 1 MB 的栈撑不住；量法：`python3 scripts/measure-type-depth.py <.o>`，改前改后同一配置全新构建各量一次）。
//  本单元画的块：在想（`isThinking`）、同意卡（88）、「让掌柜联网」（`needsCloud`）。别的块归 A1 / A2。
//  ⛔ 视图只读模型、只调 `KeeperChatActions.shared`，不碰路由、不写库。
//  第六轮 R6C（UI-SPEC §3.18 / §3.25 · 稿图 200 / 201）：一步摆出几张要按的卡（草稿卡、确认小票都算）时，每张自己那行小字不印，
//  只在这一步**最后一张**底下印一句「几张卡各按各的…」（`KeeperStepNote`）；这一步的卡全了结了才收，只剩一张没按它照样留着、位置不动。
//  「同一步」靠卡上的 `stepID`（工具循环一批一起摆、一起等的那几张共用一个，`AssistantToolLoop.execute` 里打）分组（`KeeperChatSteps`），
//  ⛔ 不按「挨着的几张卡」凑：前一步了结的卡会和下一步新摆的卡挨着，它们不是一组。分组 + 句子都包在 `KeeperChatStepBlock` 里，
//  不在 `KeeperChatTurnView.body` 里叠 `if` / 修饰符（类型深度）。
//  第六轮 R6W5（RULINGS H5-121 · UI-SPEC §3.25）：这一组的草稿卡里有不是主币种的（摆着的、已经了结的都算；确认小票不算），那一句后面接上
//  「币种不对就点「算了」，再说一次、带上币种。」（中文直接接、英文隔一个空格）—— 每张卡自己那行小字这时不印，半句也就由这一句带着。
//

import SwiftUI

// MARK: - 一轮

/// 会话流里的一轮。body 是多视图，直接摊进页面的 `STFlow`（外边距靠 STFlow 折叠）。
/// 排法：你的一句 → 排在话前面的卡（`KeeperChatTurnOrder.lead`）→ 掌柜的一句 → 其余的卡 → 在想。
/// 先后算成两段数组再画（UX1 · D2），不在 body 里按块的种类叠 `if`（类型深度：一个条件分支约 +5 层）。
struct KeeperChatTurnView: View {
    let turn: KeeperChatTurn

    var body: some View {
        let order = KeeperChatTurnOrder(turn.blocks)
        if !turn.said.isEmpty {
            KeeperYouLine(at: turn.at, text: turn.said)
        }
        ForEach(order.lead) { block in
            KeeperChatBlockView.make(block)
        }
        if let say = turn.say {
            KeeperSayBubble(say: say)
        }
        let steps = KeeperChatSteps(order.rest, home: StreetSettings.homeCurrency)
        ForEach(order.rest) { block in
            KeeperChatStepBlock(block: block, inStep: steps.members.contains(block.id), noteAfter: steps.noteAfter.contains(block.id),
                                noteWithCurrency: steps.noteWithCurrency.contains(block.id))
        }
        if turn.isThinking {
            KeeperThinkingView()
        }
    }
}

/// 一轮里哪几块排在掌柜那句话前面（UX1 · D2）。
/// 第一次用掌柜时，同意卡是这一轮的第一块：那句话押着、答完才办（契约 §2.7），掌柜的回法是答完之后才有的 ⇒
/// 同意卡排在你那句之后、掌柜那句之前（原来固定「话在卡上面」，读着像掌柜先答了再问要不要联网，SMOKE-NOTES D2）。
/// 紧跟着的、答了「好」的同意卡也排进前段：「让掌柜联网」把那颗钮换成第二张同意卡（`offerConsent`），答「好」之后
/// 那句话在同一轮上重办、掌柜那句换成新的回法 ⇒「先不用 → 好，可以 → 回法」。第二张还没答、或答了「先不用」
/// （那句「要联网」照旧留着，`answerConsent` 不重办）时，它是那句话之后才摆的，留在后段。
/// 别的块一律后段（话在卡上面，UI-SPEC §3.18「一轮的样子」）。稿图 88 那一轮同意卡单独一轮、没有话，排法不变。
struct KeeperChatTurnOrder {
    let lead: [KeeperChatBlock]
    let rest: [KeeperChatBlock]

    @MainActor init(_ blocks: [KeeperChatBlock]) {
        var count = 0
        for (index, block) in blocks.enumerated() {
            guard case .consent(let card) = block, index == 0 || card.decision == .granted else { break }
            count = index + 1
        }
        lead = Array(blocks.prefix(count))
        rest = Array(blocks.dropFirst(count))
    }
}

/// 一轮里「同一步一起摆出来的几张卡」的分组（第六轮 R6C）。纯的：只看 `.draft` / `.confirm` 两种块、`stepID` 不为 nil 的；
/// 同一个 `stepID` ≥ 2 张才算一组（一张的照旧：自己那行小字照印、没有那一句）。块之间夹着别的块不影响分组。
struct KeeperChatSteps {
    /// 在组里的那些卡（`block.id`）：它们自己那行小字不印。
    let members: Set<UUID>
    /// 句子印在哪几块的底下：每一组最后一张，且只在这一组里**还有任何一张没了结**（`state` 还是 pending）时才有 ——
    /// 全了结（按了 / 算了 / 过期 / 被顶掉）就收；只剩一张没按它照样留着（最后一张已收成回执那一行也还在它下面）。
    let noteAfter: Set<UUID>
    /// `noteAfter` 里、这一组有不是主币种的草稿卡的那几块（第六轮 R6W5）：那一句后面接「币种不对就点「算了」…」那半句。
    /// 摆着的、已经了结的都算（照字面「里面有别的币种的卡」）；确认小票不算币种；`home` 是 nil = 不判（现有调用、单测不传），恒为空。
    let noteWithCurrency: Set<UUID>

    /// `home` = 设置里的主币种（`StreetSettings.homeCurrency`）：判一张草稿是不是别的币种用 R6B 现成的 `KeeperDraftCardCopy.currencyTag`
    /// （只看是不是 nil，语言随便给一个）；nil = 不判。
    @MainActor init(_ blocks: [KeeperChatBlock], home: String? = nil) {
        var order: [UUID] = []
        var groups: [UUID: [(id: UUID, pending: Bool, foreign: Bool)]] = [:]
        for block in blocks {
            guard let card = Self.card(block, home: home) else { continue }
            if groups[card.step] == nil { order.append(card.step) }
            groups[card.step, default: []].append((block.id, card.pending, card.foreign))
        }
        var members = Set<UUID>()
        var noteAfter = Set<UUID>()
        var noteWithCurrency = Set<UUID>()
        for step in order {
            guard let cards = groups[step], cards.count >= 2 else { continue }
            members.formUnion(cards.map { $0.id })
            guard cards.contains(where: { $0.pending }), let last = cards.last else { continue }
            noteAfter.insert(last.id)
            if cards.contains(where: { $0.foreign }) { noteWithCurrency.insert(last.id) }
        }
        self.members = members
        self.noteAfter = noteAfter
        self.noteWithCurrency = noteWithCurrency
    }

    /// 这一块是不是带着「同一步」记号的草稿卡 / 确认小票；是 ⇒ (记号, 还摆着没有, 是不是别的币种的草稿卡)。
    @MainActor private static func card(_ block: KeeperChatBlock, home: String?) -> (step: UUID, pending: Bool, foreign: Bool)? {
        switch block {
        case .draft(let card):
            let foreign = KeeperDraftCardCopy.currencyTag(draft: card.draft, home: home, lang: "zh-Hans") != nil
            return card.stepID.map { ($0, card.state.isPending, foreign) }
        case .confirm(let card): return card.stepID.map { ($0, card.state.isPending, false) }
        default: return nil
        }
    }
}

/// 在同一步的几张卡里（`KeeperChatSteps.members`）：卡自己那行小字不印（`KeeperDraftCardBody` 读它）。默认 false。
extension EnvironmentValues {
    @Entry var keeperCardInStep: Bool = false
}

/// 一轮里的一块 + 它底下可能有的那一句（`KeeperChatTurnView` 的后段每块套一层）。body 是多视图，摊进 `STFlow`。
struct KeeperChatStepBlock: View {
    let block: KeeperChatBlock
    let inStep: Bool
    let noteAfter: Bool
    /// 这一句后面要不要接「币种不对…」那半句（R6W5；只在 `noteAfter` 时有意义）。
    let noteWithCurrency: Bool

    var body: some View {
        KeeperChatBlockView.make(block)
            .environment(\.keeperCardInStep, inStep)
        if noteAfter {
            KeeperStepNote(withCurrency: noteWithCurrency)
        }
    }
}

/// 一步几张卡共用的那一句（稿图 `.note`，同草稿卡下那行小字）：mono 10 / 1.6、字距 .04em、`ink3`、靠左、和上一块隔 12（kit.css `.note { margin-top: 12px }`）。
struct KeeperStepNote: View {
    /// 这一组里有别的币种的草稿卡：后面接「币种不对就点「算了」…」那半句（R6W5）。
    let withCurrency: Bool

    var body: some View {
        Text(verbatim: KeeperChatCopy.stepNote(AppLanguage.current, withCurrency: withCurrency))
            .stType(.mono(10, lh: 1.6, em: 0.04))
            .foregroundStyle(ST.Color.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .stDefaultMargin(top: 12)
    }
}

@MainActor
enum KeeperChatBlockView {
    /// 一块对应的视图。⚠️ 加一档块就在这里加一行；别的地方不许再 switch 一遍。
    static func make(_ block: KeeperChatBlock) -> AnyView {
        switch block {
        case .draft(let model): return AnyView(KeeperDraftCardView(model: model))
        case .confirm(let model): return AnyView(KeeperConfirmCardView(model: model))
        case .stub(let model): return AnyView(KeeperStubView(model: model))
        case .answer(let model): return AnyView(KeeperAnswerCardView(model: model))
        case .receiptRow(let model): return AnyView(KeeperReceiptRowCardView(model: model))
        case .statement(let model): return AnyView(KeeperStatementCardView(model: model))
        case .trend(let model): return AnyView(KeeperTrendCardView(model: model))
        case .day(let model): return AnyView(KeeperDayCardView(model: model))
        case .power(let model): return AnyView(KeeperPowerBlockView(model: model))
        case .picks(let model): return AnyView(KeeperPicksView(model: model))
        case .gostrip(let model): return AnyView(KeeperGoStripView(model: model))
        case .consent(let model): return AnyView(KeeperConsentCardView(model: model))
        case .needsCloud(let model): return AnyView(KeeperNeedsCloudView(model: model))
        case .line(let model): return AnyView(KeeperSayBubble(say: model.say))      // 第四轮 W7b：卡后面的那一句（169 / 170）
        }
    }
}

// MARK: - 你的一句 / 掌柜的一句（紧凑版）

/// 你的一句（kit.js `you` = `.q.cmp`）。kit.css 末尾那几条覆盖之后的值：margin-top 9；padding 6 12 8；字 700 14px/1.4
/// （英文 13px：kit.css `html[lang="en"] .q.cmp { font-size: 13px }`）；
/// 小字 mono 9px/1、字距 .24em、#666、下边 4；边 3px 黑。padding 是 border-box，这里把 3 的边加进内边距（同 `STQuestionCard`）。
struct KeeperYouLine: View {
    let at: Date
    let text: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: KeeperFormat.youLine(at))
                .stType(.mono(9, lh: 1, em: 0.24))
                .foregroundStyle(ST.Color.hex(0x666666))
                .padding(.bottom, 4)
            KeeperYouLineText(text: text, style: .sans(.bold, en ? 13 : 14, lh: 1.4))
                .foregroundStyle(ST.Color.black)
        }
        .padding(.top, 6 + 3)
        .padding(.bottom, 8 + 3)
        .padding(.horizontal, 12 + 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stDefaultMargin(top: 9)
    }
}

/// 你的那句话：一行放不下、系统折出来的样子末行留了孤字（一个汉字 / ≤ 6 个字母的词 / 一个金额）时，
/// 把前面那个词带下去（W2，设计 D1 Q10「用户自己那一句也算」，`STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句）。
/// 所有宽都接（小屏这一轮，505：`wideJudged: true`，402 及更宽系统折得合规 / 判不准 / 按规矩排要多占一行就留原视图，一行放得下时和原来逐点一样）。
struct KeeperYouLineText: View {
    let text: String
    let style: STType

    var body: some View {
        STFoldText(text, style: style, avoidOrphan: true, wideJudged: true, original: STRich.plain(text).stType(style))
    }
}

/// 掌柜的一句（kit.js `say` = `.sk.cmp`）：头像 32×32（「掌」14px）；气泡 padding 7 10 8 + 2px 边、字 500 12.5px/1.5
/// （英文 12px：kit.css `html[lang="en"] .sk.cmp .bx { font-size: 12px }`）；
/// 左边的小三角离气泡顶 9（`.sk.cmp .bx::before { top: 9px }`）；margin-top 7。颜色同 `STKeeperBubble`：夜街黑底白字、加粗荧光黄，
/// 白天白底黑字、加粗 --lime-text（`[data-theme="light"] .sk .bx`）。
struct KeeperSayBubble: View {
    let say: KeeperSay

    @Environment(\.colorScheme) private var scheme
    @Environment(\.stEnglish) private var en

    var body: some View {
        let light = scheme == .light
        let size: CGFloat = en ? 12 : 12.5
        HStack(alignment: .top, spacing: 10) {
            STKeeperAvatar(side: 32, size: 14)
            KeeperSayText(say: say, size: size, boldColor: light ? ST.Color.limeText : ST.Color.lime)
                .foregroundStyle(light ? ST.Color.black : ST.Color.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 7 + 2)
                .padding(.bottom, 8 + 2)
                .padding(.horizontal, 10 + 2)
                .background(light ? ST.Color.pureWhite : ST.Color.black)
                .stBorder(2, ST.Color.black)
                .overlay(alignment: .topLeading) {
                    STLeftTriangle().fill(ST.Color.black).frame(width: 7, height: 14).offset(x: -7, y: 9 + 2)
                }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 7)
    }
}

/// 掌柜那句话的字：原来的 `STRich.text`（加粗段 sans 900 + 亮色）；一行放不下时末行不留孤字（W2，`STFoldText` + `STFoldRich`：
/// 一块一块摆时每块带着自己那段的字重 / 颜色；折得合规还是原来那个 `Text`；读屏标签 = 原句）。所有宽都接（`wideJudged: true`，同上一个件）。
struct KeeperSayText: View {
    let say: KeeperSay
    let size: CGFloat
    let boldColor: Color

    private var style: STType { .sans(.medium, size, lh: 1.5) }
    private var boldFont: Font { STType.sans(.black, size, lh: 1.5).font }

    private func original() -> some View {
        STRich.text(STRich.runs(say.text, bold: say.bold), boldFont: boldFont, boldColor: boldColor).stType(style)
    }

    var body: some View {
        STFoldText(say.text, style: style, avoidOrphan: true,
                   rich: say.bold.isEmpty ? nil : STFoldRich(say.text, bold: say.bold, color: boldColor, font: boldFont),
                   wideJudged: true, original: original())
    }
}

// MARK: - 在想（88 第一轮）

/// 掌柜在想（kit.js `thinking` / kit.css `.thinking`）：头像 32 + 三颗 10×10 小方块（间距 4；亮的荧光黄 / 白天黑，暗的 --line /
/// 白天 #D6D4CC）+ 一行等宽小字（10px/1.4、字距 .06em、--ink-2）；margin-top 10，三样之间 10。
/// 稿图是静止的一帧（前两颗亮、第三颗暗）；App 里那颗暗的每 0.45 秒往前挪一格表示还在办（稿图没写动效，A3 定的数）；
/// 减弱动态效果、稿图实拍（夹具）时停在稿图那一帧。
struct KeeperThinkingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.stEnglish) private var en

    var body: some View {
        HStack(spacing: 10) {
            STKeeperAvatar(side: 32, size: 14)
            if reduceMotion || V7LaunchOptions.isMockupFixture {
                KeeperThinkingDots(off: 2)
            } else {
                TimelineView(.animation(minimumInterval: 0.45)) { ctx in
                    KeeperThinkingDots(off: Self.offDot(at: ctx.date))
                }
            }
            Text(verbatim: KeeperChatCopy.thinking(en ? "en" : "zh-Hans"))
                .stType(.mono(10, lh: 1.4, em: 0.06))
                .foregroundStyle(ST.Color.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stDefaultMargin(top: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: KeeperChatCopy.thinking(en ? "en" : "zh-Hans")))
    }

    /// 第几颗暗着：从稿图那一帧（第三颗）起，每 0.45 秒往前挪一格。
    static func offDot(at date: Date) -> Int {
        let step = Int((date.timeIntervalSinceReferenceDate / 0.45).rounded(.down))
        return (2 + step % 3) % 3
    }
}

struct KeeperThinkingDots: View {
    let off: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Rectangle()
                    .fill(i == off ? (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line) : (light ? ST.Color.black : ST.Color.lime))
                    .frame(width: 10, height: 10)
            }
        }
    }
}

// MARK: - 同意卡（88 第三块）

/// 同意卡上的一行（R7A，UI-SPEC §3.27 第 6 件）。四种排法：左右排（名字在左、值靠右，同别的卡的 kv）、上下排（名字一行、下面一段 / 几小行靠左）、
/// 链接行（右边是一句话，里面一截是能点的链接）、行名打头接着排（`run`：名字在前，值紧跟在后面同一段里排，折行从卡的左边起、靠左）。
/// 原来靠「行名等不等于『会发出去』」认上下排，现在行自己带着排法。
/// 2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：值超过一行的四行（发到哪 / 留多久 / AI 会出错 / 先不用）原来有左右排和上下排两种，都费地方，改成 `run`；
/// 一行放得下的（不会发 / 联网要订阅）仍是左右排，「会发出去」（五小行）仍是上下排，隐私政策仍是链接行。
struct KeeperConsentRow: Equatable {
    enum Kind: Equatable { case sideBySide, stacked, link, run }
    var label: String
    /// 值。左右排、行名打头接着排只有一段；上下排每一小行一段（「会发出去」五小行）；链接行是两段：前面那截正文字（`lead`）、后面那截链接字（`link`）
    /// （R8A：「同意之前请看：」+「到了美国怎么保护」）。
    var lines: [String]
    var kind: Kind
    /// 这一行属于哪一区的卡（下一版 · 中国内地）。只有链接行用它：点了开哪一区的隐私政策那一节（`AssistantConsentCopy.privacyURL(_:_:)`）。
    /// 区只决定取哪个网址，视图里不判断（类型深度纪律）。别的行不用，默认 us。
    var region: KeeperRegion = .us

    /// 几小行连成一段（单测对照 `AssistantConsentCopy` 用）。
    var value: String { lines.joined(separator: "\n") }

    /// 链接行的两截（不是链接行 / 缺一截时对应的那截是空串）。
    var linkParts: (lead: String, link: String) {
        (lines.first ?? "", lines.dropFirst().first ?? "")
    }
}

/// 同意卡这一张的几处专用字样与间距（kit.css `.rc.confirm.consent`）：各行右边的值都是话、不是数，用不等宽的正文字，
/// 11px / 行距 1.5（英文 1.38）、字距 0；标题下面那行灰字也用正文字（10px / 1.5）；每行上下各 3。
/// 原因（UI-SPEC §3.27）：等宽的字英文要多占三成的行，整张卡会比掌柜条上面那一截还高。只管这一张卡，别的卡的 kv 不走这里。
/// 2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：英文各行值的行距 1.42 → 1.38（左右排、上下排、链接行、行名打头接着排都算；中文 1.5 不动）；
/// 卡底的空 16 → 12、两颗钮上面的空 10 → 8（只这一张卡；别的确认小票仍是 16 / 10，见 `KeeperConfirmPaperStyle` 与 `KeeperCardButtons` 的默认值）。
enum KeeperConsentType {
    /// 值的行距倍数：中文 1.5，英文 1.38（kit.css `html[lang="en"] .rc.confirm.consent .kv span`）。
    static func valueLineHeight(english: Bool) -> CGFloat { english ? 1.38 : 1.5 }
    static func value(english: Bool) -> STType { .sans(.regular, 11, lh: valueLineHeight(english: english)) }
    /// 行名打头接着排那四行的行名（kit.css `.kv.run b`：sans 700 12，行高 16.5pt、英文 15.18pt —— 正好是同一行里值的行高 11 × 1.5 / 1.38，
    /// 所以一段里每一行一样高）。行名自己是一个 `Text`（`KeeperConsentRunLabel`），叠在值那一段的左上角、不参与排版；值那一段整段用 `value(english:)`。
    static func runLabel(english: Bool) -> STType { .sans(.bold, 12, lh: english ? 15.18 / 12 : 16.5 / 12) }
    /// 行名和值之间留的空（`.kv.run b { margin-right: 8px }`）。
    static let runGap: CGFloat = 8
    /// 同意卡的卡底留白（`.rc.confirm.consent { padding-bottom: 12px }`；别的确认小票 16）。
    static let paperBottom: CGFloat = 12
    /// 同意卡两颗钮上面的空（`.rc.confirm.consent .cbtns { margin-top: 8px }`；别的卡 10）。
    static let buttonsTop: CGFloat = 8
    static let said = STType.sans(.regular, 10, lh: 1.5)
    static let rowPadding: CGFloat = 3
    /// 左右排的行里值那格往下多撑多少：0。稿图 88（中文夜，11-17 的排法）量过：值是两行的那两行（「AI 会出错」「先不用」），稿图每行高 42，值多撑 1 实拍是 43；
    /// `KeeperCardKV.valueDrop` 的 1 是对着等宽字量的。上下排的行照旧用 `KeeperCardKV.valueDrop`：「留多久」那一行（11-17 的排法，上下排）稿图 78、实拍带 1 是 78。
    /// 2026-11-18 第八轮起这些两行的值都改成行名打头接着排（`KeeperConsentRunRow`，不带这一格），仍在用这两条数的是「不会发」「联网要订阅」和「会发出去」。
    static let valueDrop: CGFloat = 0
}

/// 同意卡上的字：一律取 `AssistantConsentCopy`（定稿归 F1，本单元只取不改）。
/// RULINGS E1：标题与「先不用」那一行都按摆卡时手机有没有 Apple 智能（`model.onDeviceReady`）分两句（F1 定稿）。
@MainActor
enum KeeperConsentCardText {
    static func title(_ model: KeeperConsentCardModel, lang: String) -> String {
        AssistantConsentCopy.title(onDeviceReady: model.onDeviceReady, lang)
    }

    /// 七行（不含价钱）：会发出去（上下排五小行）/ 不会发（左右排）/ 发到哪（行名打头接着排）/ 留多久（同）/ AI 会出错（同）/ 隐私政策（链接）/ 先不用（行名打头接着排）。
    /// 价钱那一行（联网要订阅，左右排）由 `KeeperConsentPriceLine` 插在「隐私政策」和「先不用」之间。
    /// R8A（UI-SPEC §3.28 第 3、4 件）：多了「发到哪」（在「不会发」和「留多久」中间）；「隐私政策」那一行右边是 lead + link 两截。
    /// 2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：「发到哪」「留多久」「AI 会出错」「先不用」改成行名打头接着排（`run`）；字一个没动。
    static func lines(_ model: KeeperConsentCardModel, lang: String) -> [KeeperConsentRow] {
        // 下一版 · 截图记账：「会发出去」的第 6 小行和「不会发」的「截图本身」只在美国那张卡上（跟卡的区走）；内地那张卡一字不动。
        let sent = AssistantConsentCopy.sent(model.region, lang)
        let notSent = AssistantConsentCopy.notSent(model.region, lang)
        // 发到哪 / 留多久 / 隐私政策三处跟这张卡写的那一区走（下一版 · 中国内地；`.us` = 原来那几句，一字不变）。
        let sentTo = AssistantConsentCopy.sentTo(model.region, lang)
        let kept = AssistantConsentCopy.keptFor(model.region, lang)
        let wrong = AssistantConsentCopy.canBeWrong(lang)
        let privacy = AssistantConsentCopy.privacyPolicy(model.region, lang)
        let decline = AssistantConsentCopy.declineMeans(onDeviceReady: model.onDeviceReady, lang)
        return [
            KeeperConsentRow(label: sent.label, lines: AssistantConsentCopy.sentLines(model.region, lang), kind: .stacked),
            KeeperConsentRow(label: notSent.label, lines: [notSent.value], kind: .sideBySide),
            KeeperConsentRow(label: sentTo.label, lines: [sentTo.value], kind: .run),
            KeeperConsentRow(label: kept.label, lines: [kept.value], kind: .run),
            KeeperConsentRow(label: wrong.label, lines: [wrong.value], kind: .run),
            KeeperConsentRow(label: privacy.label, lines: [privacy.lead, privacy.link], kind: .link, region: model.region),
            KeeperConsentRow(label: decline.label, lines: [decline.value], kind: .run),
        ]
    }

    /// 页眉右边的字：再摆的那张卡「新加了一行 · 设置里能关」，第一次摆的照旧「只问这一次 · 设置里能关」（题 491 = A）。
    /// 分支在 `AssistantConsentCopy.tag(reprompt:_:)` 里，卡的 body 只调这一个函数（类型深度纪律）。
    static func tag(_ model: KeeperConsentCardModel, lang: String) -> String {
        AssistantConsentCopy.tag(reprompt: model.reprompt, lang)
    }

    /// 答过之后钮那一行换成的小字（稿图没画答过的样子，A3 定：一行灰字说你选了哪个、在哪能改）。
    static func answered(_ decision: AssistantConsent, lang: String) -> String {
        switch decision {
        case .granted:
            return L("你选了「\(AssistantConsentCopy.accept(lang))」· 设置里能关",
                     "You chose \"\(AssistantConsentCopy.accept(lang))\" · off in Settings", lang)
        case .declined, .undecided:
            return L("你选了「\(AssistantConsentCopy.decline(lang))」· 设置里能改",
                     "You chose \"\(AssistantConsentCopy.decline(lang))\" · change it in Settings", lang)
        }
    }
}

/// 联网同意卡（稿图 88：确认小票的版式 —— kit.js `confirmCard({ tag, title, said, lines, btns })` / kit.css `.rc.confirm`）。
/// 和确认小票（A1 `KeeperConfirmCardPaper`）同一张纸、同一套小件：页眉 `KeeperPaperHead`（右边 #666「只问这一次 · 设置里能关」；再摆的那张换成「新加了一行 · 设置里能关」，见 `KeeperConsentCardText.tag`）、
/// 标题 + 灰字 `KeeperConfirmCardTitle`（900 15px/1.3，英文 14px；灰字这张卡用正文字）、一行一行 `KeeperConsentCardRow`
/// （左右排的是 `KeeperCardKV`：键不折行、和值隔 12、值靠右 —— kit.css 末尾「单子的行」那三条）、两颗钮 `KeeperCardButtons`
/// （`.cbtns.n2` = 1fr : 1.5fr、上 10、高 42）。答过之后钮那一行换成一行灰字。
/// V1（11-11）：原来套设计层的 `STReceipt(lines:)`，它的 kv（`STReceiptKV`）没有那三条 ⇒ 英文实拍「Never / sent」「Not / now」键被挤折行、
/// 「Sent」和值贴着、值靠左，标题也没换英文的 14px（稿图 88 英文四处都不是这样）；换成确认小票那一套。
/// R7A（2026-11-17 上架审核，UI-SPEC §3.27 第 6、8 件）：标题下那行去掉「读完就回来」；「会发出去」四小行；多三行「留多久」「AI 会出错」
/// 「隐私政策」（整行能点，开隐私政策网页）；价钱那一行挪到「隐私政策」后面；这张卡各行的值与灰字改用正文字（`KeeperConsentType`）。
/// R8A（第七轮 §3.28 第 3、4 件）：标题下那行写明「发到美国」、多一行「发到哪」、「隐私政策」那一行右边改成「同意之前请看：到了美国怎么保护 ›」
/// （点了开隐私政策网页第 11 节）。
/// 2026-11-18 第八轮，设计 UI-SPEC §3.29 第 8 件，总控准（三件事加的字把英文卡撑出一屏）：值超过一行的四行改成行名打头接着排（`KeeperConsentRunRow`）、
/// 卡底留白 16 → 12、钮上面的空 10 → 8、英文值行距 1.38；上面几段说的「左右排」「上下排」「四小行」是改之前的样子。
/// 钮 → `KeeperChatActions.shared.answerConsent(model, granted)`（F5 接：存答复、接着办押着的那句）。
struct KeeperConsentCardView: View {
    let model: KeeperConsentCardModel

    @Environment(\.stEnglish) private var en

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        VStack(alignment: .leading, spacing: 0) {
            KeeperPaperHead(left: KeeperChatCopy.confirmHead(lang), right: KeeperConsentCardText.tag(model, lang: lang), splitsAtAnyWidth: true)
            KeeperConfirmCardTitle(title: KeeperConsentCardText.title(model, lang: lang), said: AssistantConsentCopy.said(model.region, lang),
                                   saidType: KeeperConsentType.said)
            ForEach(Array(KeeperConsentPriceLine.lines(model, lang: lang).enumerated()), id: \.offset) { _, row in
                KeeperConsentCardRow(row: row)
            }
            KeeperConsentFoot(model: model, lang: lang)
        }
        .modifier(Self.paperStyle)
        .modifier(KeeperConsentFitAnchor(cardID: model.id))      // 小屏 N1：量卡高 + 卡顶放一个不画出来的锚（只给 `KeeperHome` 的 ⓪ 用）；必须在 stDefaultMargin 里面（onGeometryChange 套在外面会把外边距挡掉）
        .stDefaultMargin(top: 8)
    }

    /// 同意卡这张纸：同确认小票的纸，只是卡底留白 12（别的卡 16；`KeeperConsentType.paperBottom`）。
    static let paperStyle = KeeperConfirmPaperStyle(bottom: KeeperConsentType.paperBottom)
}

/// 同意卡上两样不画出来的东西（小屏 N1，设计答复 145；`KeeperHome` 页面刚建出来那一次读）：
/// ① 量这张卡的高，报给 `KeeperConsentFitProbe`（⓪ 拿它跟可见区的高比，放得下滚到底、放不下对齐卡顶）；
/// ② 卡顶放一个 `KeeperConsentFit.anchorHeight` 高的透明锚（`.background` 里、不占版面、不画任何东西），`scrollTo` 用它把卡顶停在可见区上沿下面 8
/// （为什么不直接拿整张卡当目标见 `KeeperConsentFit`）。版面、像素都不变。
struct KeeperConsentFitAnchor: ViewModifier {
    let cardID: UUID

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                // 高只在变了的时候写（⓪ 判放不放得下读它）；位置每一帧都写（钉着的两颗钮读它，`KeeperConsentDockView`）。
                KeeperConsentFitProbe.shared.record(cardID: cardID, frame: frame)      // 按卡的 id 分开存：屏幕上有两张同意卡时各写各的
            }
            .background(alignment: .top) {
                Color.clear
                    .frame(height: KeeperConsentFit.anchorHeight)
                    .id(KeeperConsentFit.anchorID(cardID))
            }
    }
}

/// 同意卡上的一行。四种排法的分支放在这个小视图里（不在卡的 body 里），卡本身的视图类型不多一层条件（类型深度纪律）。
/// 左右排用确认小票那套 `KeeperCardKV`（只换值的字和上下内边距）；上下排 `KeeperCardKVStack`；链接行 `KeeperConsentLinkRow`；
/// 行名打头接着排 `KeeperConsentRunRow`（第八轮新加）。
struct KeeperConsentCardRow: View {
    let row: KeeperConsentRow

    @Environment(\.stEnglish) private var en

    var body: some View {
        switch row.kind {
        case .sideBySide:
            KeeperCardKV(label: row.label, value: row.value, valueType: KeeperConsentType.value(english: en),
                         rowPadding: KeeperConsentType.rowPadding, bottomDrop: KeeperConsentType.valueDrop)
        case .stacked:
            KeeperCardKVStack(label: row.label, lines: row.lines)
        case .link:
            KeeperConsentLinkRow(label: row.label, lead: row.linkParts.lead, link: row.linkParts.link, region: row.region)
        case .run:
            KeeperConsentRunRow(label: row.label, value: row.value)
        }
    }
}

/// 「行名打头，字接着排，靠左」那一行（kit.css `.rc.confirm.consent .kv.run`，UI-SPEC §3.29 第 8 件）：
/// 行名（sans 700 12，不折行）在一段字的最前面，后面空 8，值（sans 400 11，行距 1.5、英文 1.38）紧跟着同一段往下排，折行从卡的左边起（不缩进到行名后面）；
/// 每行上下各 3、行底 1px #999 点线，同别的行。
/// 怎么排：值那一段 `Text` **整段一种字样**（11 / 行距 1.5 或 1.38，每一行的行盒都是 16.5 / 15.18）；段首放一截透明的占位（一个不换行空格 + 补的字距，
/// 宽 = 行名在粗 12 下的宽 + 8），行名是另一个 `Text`（粗 12）叠在左上角、和值的第一行按首行基线对齐（`KeeperConsentRunLabel`）。
/// 为什么不把行名和值拼进同一个 `Text`：行名比值大一号，同一行里有 12pt 的字，第一行的行盒会被撑高（实拍第一行比稿图低 4–6px）；
/// CSS 里那一行的行高是定死的 16.5 / 15.18，不会被撑高。
/// 读屏：整行一条，「行名，值」。
struct KeeperConsentRunRow: View {
    let label: String
    let value: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        KeeperConsentRunText.text(label: label, value: value, english: en)
            .stType(KeeperConsentType.value(english: en))
            .foregroundStyle(ST.Color.black)
            .multilineTextAlignment(.leading)
            .overlay(alignment: KeeperConsentRunText.alignment) {
                KeeperConsentRunLabel(label: label)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(en ? "\(label), \(value)" : "\(label)，\(value)")
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, KeeperConsentType.rowPadding)
            .padding(.bottom, 1)
            .overlay(alignment: .bottom) {
                STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 行名打头那一行的行名：粗 12、不折行，叠在值那一段的左上角（`KeeperConsentRunRow` 的 overlay，按首行基线对齐）。
/// 叠层不参与排版：行高、行宽都由值那一段定。
struct KeeperConsentRunLabel: View {
    let label: String

    @Environment(\.stEnglish) private var en

    var body: some View {
        Text(verbatim: label)
            .stType(KeeperConsentType.runLabel(english: en))
            .foregroundStyle(ST.Color.black)
            .lineLimit(1)
            .fixedSize()
    }
}

/// 值那一段字怎么拼：一截透明占位（一个不换行空格，字距补到总宽 = 行名宽 + 8）+ 值 + 段尾防孤字的隐形尾巴（`STRich.greedyTail`）。
/// 用不换行空格：CSS 里 `<b>` 和 `<span>` 之间没有空白、没有断行机会，值的第一个词跟着行名走；普通空格会多出一个能在行名后面断开的口子。
/// 占位的宽要精确：量行名在粗 12 下的宽（`STMeasure.width`）加 8，再量这个空格在值字体里的宽，差多少补多少字距（补在这一个字上）。
/// 占位字用透明色；整行的读屏在 `KeeperConsentRunRow` 上设了，这里不用管。
enum KeeperConsentRunText {
    static let gapCharacter = "\u{00A0}"

    /// 行名在粗 12 下的宽 + 8：值的第一行要给行名让出的宽。
    static func leadWidth(label: String, english: Bool) -> CGFloat {
        STMeasure.width(label, KeeperConsentType.runLabel(english: english)) + KeeperConsentType.runGap
    }

    /// 补在占位空格上的字距：让出的宽 − 空格本身的宽（不会小于 0）。
    static func gapTracking(label: String, english: Bool) -> CGFloat {
        max(0, leadWidth(label: label, english: english) - STMeasure.width(gapCharacter, KeeperConsentType.value(english: english)))
    }

    /// 叠层的对齐：行名那个 `Text` 和值那一段按首行基线对齐，左边齐。
    static let alignment = Alignment(horizontal: .leading, vertical: .firstTextBaseline)

    /// 画的时候把「数字 + 空格 + 单位」里的空格换成不断开的空格（U+00A0，同 112 英标题的做法）：「最长留 2 / 年」「30 / days」不在数字和单位之间断。
    /// 只用在画上：原文案串、读屏标签（`KeeperConsentRunRow` 上设的）、拿原文案做比对的地方都不变。单位只认天 / 年 / 月 / 周 / 小时 / 分钟 / 次 / 条 / 张和英文的 day / week / month / year / hour / minute。
    static func glueNumberUnits(_ s: String) -> String {
        let pattern = "(?<=\\d) (?=(?:(?:days?|weeks?|months?|years?|hours?|minutes?)\\b|个月|小时|分钟|[天周月年次条张]))"
        guard let re = try? NSRegularExpression(pattern: pattern) else { return s }
        return re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "\u{00A0}")
    }

    static func attributed(label: String, value: String, english: Bool) -> AttributedString {
        var gap = AttributedString(gapCharacter)
        gap.foregroundColor = .clear
        gap.tracking = gapTracking(label: label, english: english)
        var all = gap
        all += AttributedString(glueNumberUnits(value))
        all += STRich.greedyTail
        return all
    }

    static func text(label: String, value: String, english: Bool) -> Text {
        Text(attributed(label: label, value: value, english: english))
    }
}

/// 上下排的 kv（kit.css `.rc .kv.stack { display: block }`、`span { display: block; text-align: left; margin-top: 1px }`，UI-SPEC §3.23）：
/// 名字（sans 700 12/1.6）一行，下面整段内容靠左、上隔 1（正文字，同这张卡别的行）；行底照旧一道点线（同 `KeeperCardKV`）。
/// 内容可以分小行（「会发出去」四小行：一小行一个换行、不加粗）：每小行各自一个 `Text`，不拿 `\n` 把它们塞进同一个 `Text`
/// （`STRich.plain` 的防孤字尾巴只接在整段最后，塞进去前几小行的末行会被挤）。
struct KeeperCardKVStack: View {
    let label: String
    let lines: [String]

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: label)
                .stType(.sans(.bold, 12, lh: 1.6))
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    KeeperCardKVLineText(line: line, style: KeeperConsentType.value(english: en))
                        .foregroundStyle(ST.Color.black)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.bottom, KeeperCardKV.valueDrop)
        }
        .padding(.vertical, KeeperConsentType.rowPadding)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) {
            STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 上下排那一小行的字：原来的 `STRich.plain`；一行放不下时末行不留孤字（所有宽都接，`wideJudged: true`）（W2：一个汉字 / ≤ 6 个字母的词 / 一个金额，把前面那个词带下去；中文只数紧挨着的汉字，
/// 「…给掌柜 AI 定店」只带「定」，排成「…给掌柜 AI」/「定店」，不拆「掌柜 AI」这个名字，设计 compact-switch D / 3；英文第 1 小行「…this chat's earlier」/「turns」同理）。
/// `STFoldText`：折得合规还是原来那个 `Text`；读屏标签 = 原句；`hyphen: .whenSplit`：这几行里有带连字符的词时，系统折得合规就留原视图。
struct KeeperCardKVLineText: View {
    let line: String
    let style: STType

    var body: some View {
        STFoldText(line, style: style, avoidOrphan: true, hyphen: .whenSplit, wideJudged: true, original: STRich.plain(line).stType(style))
    }
}

/// 「隐私政策」那一行（左边行名同别的行，右边一句话「同意之前请看：到了美国怎么保护 ›」）：整行是一个 `Button`，点了开隐私政策网页第 11 节
/// 「发到美国的数据」（`AssistantConsentCopy.privacyURL(_:)`：按卡的语言挑锚点，主机和路径和订阅页、关于页那两条同一处 `AboutInfo.privacyURL`；
/// 视图里不写网址）。卡答过之后这一行照样能点（它只是开网页）。
/// ⛔ 测试和夹具里别点它、也别用网络验这个网址（网页还没上线；`AIChatSmokeUITests` 只断言它在）。
/// 读屏标签 = 行名 + 右边整句（lead + link，箭头只是装饰不读）。
struct KeeperConsentLinkRow: View {
    let label: String
    let lead: String
    let link: String
    /// 这张卡写的是哪一区（下一版 · 中国内地）：点了开哪一区的隐私政策那一节。由行带进来（`KeeperConsentRow.region`），视图里不判断。
    let region: KeeperRegion

    @Environment(\.openURL) private var openURL
    @Environment(\.stEnglish) private var en

    var body: some View {
        Button {
            openURL(AssistantConsentCopy.privacyURL(region, en ? "en" : "zh-Hans"))
        } label: {
            KeeperConsentLinkLine(label: label, lead: lead, link: link)
                .contentShape(Rectangle())
                .stTouchTarget()
        }
        .buttonStyle(STPressStyle())
        .accessibilityIdentifier("keeper.consent.privacy")
        .accessibilityLabel(Text(verbatim: en ? "\(label), \(lead)\(link)" : "\(label)，\(lead)\(link)"))
        .accessibilityAddTraits(.isLink)
    }
}

/// 链接行画出来的样子：同 `KeeperCardKV` 的一行（键 sans 700 12 / 1.6、不折行、和值隔 12；上下各 3、下留 1、底一道 1px #999 点线），
/// 值那格是一句话（`KeeperConsentLinkValue`）：前面「同意之前请看：」（sans 400 11，不画线）+ 链接字「到了美国怎么保护」
/// （sans 700 11，下面一道 2pt 黑线：`text-decoration-thickness: 2px; text-underline-offset: 2px`）+ 一个空格和「›」（sans 400 11，不加粗、不画线）。
/// 下划线的画法同订阅页底下那几条链接（`PaywallLinks.underlineY`：SwiftUI 的 `.underline` 调不了粗细），偏移改成 2。
struct KeeperConsentLinkLine: View {
    let label: String
    let lead: String
    let link: String

    var body: some View {
        let kt = STType.sans(.bold, 12, lh: 1.6)
        STFlexRow(gap: 12, baseline: true) {
            Text(verbatim: label)
                .stType(kt)
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .fixedSize()
                .stMinContentWidth(STMeasure.width(label, kt))
            KeeperConsentLinkValue(lead: lead, link: link)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.bottom, KeeperConsentType.valueDrop)
                .stMinContentWidth(KeeperConsentLinkValue.width(lead: lead, link: link))
        }
        .padding(.vertical, KeeperConsentType.rowPadding)
        .padding(.bottom, 1)
        .overlay(alignment: .bottom) {
            STDashLine(color: ST.Color.hex(0x999999), width: 1, dotted: true)
        }
        .frame(maxWidth: .infinity)
    }
}

/// 链接那一格：「同意之前请看：」正文字 + 「到了美国怎么保护」加粗 + 2pt 黑线 + ` ›`。行距同这张卡别的值（1.5，英文 1.38）。
/// 三截字是 `HStack` 里三个 `Text`（不加条件分支：类型深度纪律）；下划线只挂在链接字那一截上（kit.css `.rc.confirm.consent .kv.go span u` 只管 `<u>`）。
struct KeeperConsentLinkValue: View {
    let lead: String
    let link: String

    @Environment(\.stEnglish) private var en

    /// 黑线粗 / 离基线的距离（kit.css 第 1463 行）。
    static let thickness: CGFloat = 2
    static let offset: CGFloat = 2

    static func leadType(english: Bool) -> STType { .sans(.regular, 11, lh: KeeperConsentType.valueLineHeight(english: english)) }
    static func linkType(english: Bool) -> STType { .sans(.bold, 11, lh: KeeperConsentType.valueLineHeight(english: english)) }
    static func arrowType(english: Bool) -> STType { .sans(.regular, 11, lh: KeeperConsentType.valueLineHeight(english: english)) }

    static func width(lead: String, link: String) -> CGFloat {
        STMeasure.width(lead, leadType(english: false)) + STMeasure.width(link, linkType(english: false))
            + STMeasure.width(" \(AssistantConsentCopy.privacyArrow)", arrowType(english: false))
    }

    var body: some View {
        let linkType = Self.linkType(english: en)
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: lead)
                .stType(Self.leadType(english: en))
                .foregroundStyle(ST.Color.black)
                .fixedSize()
            Text(verbatim: link)
                .stType(linkType)
                .foregroundStyle(ST.Color.black)
                .fixedSize()
                .overlay(alignment: .bottomLeading) {
                    ST.Color.black.frame(height: Self.thickness).offset(y: Self.underlineY(linkType))
                }
            Text(verbatim: " \(AssistantConsentCopy.privacyArrow)")
                .stType(Self.arrowType(english: en))
                .foregroundStyle(ST.Color.black)
                .fixedSize()
        }
    }

    /// 下划线顶离行盒底的距离（同 `PaywallLinks.underlineY`：行盒里基线的位置 + 偏移 + 线粗 − 行盒高）。
    private static func underlineY(_ t: STType) -> CGFloat {
        let f = t.ctFont
        let a = CTFontGetAscent(f), d = CTFontGetDescent(f)
        let baselineFromTop = t.lineBox / 2 + (a - d) / 2
        return baselineFromTop + offset + thickness - t.lineBox
    }
}

/// 同意卡上那一行价钱（第三轮 S2a · RULINGS F8-43）：**没订阅的人、还没答的卡**才有 —— 新稿 88 画成卡上的一行 kv
/// 「联网要订阅 | £2.99 / 月 · 首月免费」（S4 照新稿从卡底那行灰字挪进来）。
/// R7A（UI-SPEC §3.27 第 6 件）：位置从「会发出去 / 不会发」后面的第三行挪到「隐私政策」后面、「先不用」前面。
/// 价钱取订阅快照里 StoreKit 给的写法，没取到写「—」；已经订着的人这一行不画（「订着 · 还没点过同意」看到的是不带价钱那一行的卡）。
/// 直接读 `SubscriptionCenter.shared`（不从环境拿：这张卡也在没注入订阅的宿主里画，环境里没有会崩）。
@MainActor
enum KeeperConsentPriceLine {
    /// 卡上的几行：会发出去 / 不会发 / 发到哪 / 留多久 / AI 会出错 / 隐私政策 /（联网要订阅）/ 先不用。
    static func lines(_ model: KeeperConsentCardModel, lang: String,
                      snapshot: SubscriptionSnapshot? = nil) -> [KeeperConsentRow] {
        var lines = KeeperConsentCardText.lines(model, lang: lang)
        if model.decision == nil,
           let price = PaywallCopy.consentPriceLine(snapshot ?? SubscriptionCenter.shared.snapshot, lang: lang) {
            lines.insert(KeeperConsentRow(label: price.label, lines: [price.value], kind: .sideBySide), at: max(0, lines.count - 1))
        }
        return lines
    }
}

/// 同意卡的底：没答 = 两颗钮（「先不用」纸白 /「✓ 好，可以」荧光黄）；答过 = 一行灰字。
struct KeeperConsentFoot: View {
    let model: KeeperConsentCardModel
    let lang: String

    var body: some View {
        if let decision = model.decision {
            STRich.plain(KeeperConsentCardText.answered(decision, lang: lang))
                .stType(.mono(10, lh: 1.5))
                .foregroundStyle(ST.Color.hex(0x666666))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        } else {
            Self.buttonsRow(model: model, lang: lang)
        }
    }

    /// 两颗钮。同意卡上钮上面的空是 8（别的卡 10；`KeeperConsentType.buttonsTop`）。返回具体类型，免得 `body` 里多一层。
    static func buttonsRow(model: KeeperConsentCardModel, lang: String, top: CGFloat = KeeperConsentType.buttonsTop) -> KeeperCardButtons {
        KeeperCardButtons(items: [
            KeeperCardButtonSpec(AssistantConsentCopy.decline(lang), style: .paper) {
                KeeperChatActions.shared.answerConsent(model, false)
            },
            KeeperCardButtonSpec(AssistantConsentCopy.accept(lang), icon: "check", style: .lime) {
                KeeperChatActions.shared.answerConsent(model, true)
            },
        ], top: top, stacksWhenCramped: true)     // 题 544 A：大字号 / 窄屏上一颗钮的字放不下就上下叠；钉着的那一条用同一排（`KeeperConsentDockView`）
    }
}

// MARK: - 「让掌柜联网」

/// 端侧 / 规则办不了的那一句（`turn.say` =「这句要联网才答得了。」）下面那颗钮。
/// 稿图 110 / 129 / 130 共用的 `LAPSE_CHAT`（screens.html）在 `say('这句要联网才答得了。')` 下面画的是 `cbtns([['让掌柜联网', 'paper', …]])`：
/// kit.css `.cbtns`（grid、gap 8、margin-top 10）里单独一颗 `.bt.sm.paper` —— `.cbtns .bt` 高 42、左右 8、字 900 13px（英文 12px、字距 .02em），
/// `.cbtns .bt.paper` 底 #FFFFFF，3px 黑边、右上切角 12 照 `.bt`；`.cbtns.n1` 没写列 ⇒ 一列，钮占满整宽。
/// 所以就是卡上那排钮的一颗：`KeeperCardButtonGrid`（一列）+ `KeeperCardButton`（`.paper`），不另画。
/// 上外边距 10 挂成 STFlow 的外边距（`.stDefaultMargin`，和 kit.css 一样跟上一块的外边距折叠），不用 `KeeperCardButtons` 自带的 `.padding(.top, 10)`。
/// 钮高 42 不到 44：`.stTouchTarget()` 只把命中形状撑到 44、不动样子（原来那颗贴纸也挂着它）。
/// 点了 → `KeeperChatActions.shared.tapTurnOnCloud(model)`（带着是哪一颗：第四轮 W7 · 审查清单 B12，旧的那颗作用在它自己那一句上；
/// 接下来摆同意卡、出订阅页、直接打开（F10-74）还是已经联网了就重办那一句，由会话编排的 `offerConsent(for:)` 定；这颗钮只发这一下）。
/// 原来稿图没画这一颗，App 照追问贴纸（kit.css `.pk`，`KeeperPickLabel`）画成左对齐的小贴纸；稿图同步 0a10f38d（设计分支 383eaeea）
/// 在 110 / 129 / 130 画了，P1（11-13）照着换成上面这样。
struct KeeperNeedsCloudView: View {
    let model: KeeperNeedsCloudModel

    @Environment(\.stEnglish) private var en

    var body: some View {
        KeeperCardButtonGrid(fractions: [1]) {
            KeeperCardButton(item: KeeperCardButtonSpec(AssistantConsentCopy.turnOn(en ? "en" : "zh-Hans"), style: .paper) {
                KeeperChatActions.shared.tapTurnOnCloud(model)
            })
            .stTouchTarget()
        }
        .stDefaultMargin(top: 10)
    }
}

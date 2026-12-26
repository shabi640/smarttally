//
//  KeeperHome.swift
//  finance · v7 屏幕组 U6 —— CH·04 掌柜（频道根页）；AI 接口批 A3 起画的是会话流 `KeeperChat`（稿图 15、73–92、90）
//
//  screens.html `chat()` 外壳：chh（CH·04 掌柜 ·「问账、记账、改设置都在这儿」· 右上 ▤ → 52 回执、齿轮 → 16 设置）→ 会话流。竖栏、掌柜条由壳画。
//  会话流（`KeeperChat.shared`，契约 docs/v7/ai/AI-CONTRACTS.md §2.5）：一轮 = 你的一句 + 掌柜的一句 + 几块卡（`KeeperChatTurnView`），
//  块 → 视图只在 `KeeperChatBlockView.make` 分派一次。往里放东西的只有会话编排（经 `KeeperChatMapper`）、展示出口、预览存储、
//  老路的 `KeeperBridge`（F5 接线之前 / 新手引导里），以及稿图屏的 prepare —— 这一页只画、不写。
//  空的时候（App 刚打开 / 被系统结束过）= 90：纸白的招呼 + 六排例句（`KeeperChatEmptyView`），点一颗 = 当作你说的一句。
//  没有掌柜引擎时页顶多一张纸条（「掌柜不在」，掌柜条也灰着）；有引擎就不摆（规则先走，契约 §0.2）。
//  ⚠️ 原来的 `KeeperTranscript`（一轮 = 一个 `KeeperOutcome`、从引擎的 turns 补）与页顶的开场白、三条示例问法都退掉了（A3）。
//

import SwiftUI
import SwiftData

/// 掌柜频道页眉的稿图开关（只在夹具 / 实拍里用）：稿图 76 / 78 / 88 / 91 / 92 的 `chat(…, { sub: '' })` 没有副标题，
/// 那几屏的 prepare 设成 true（App 里一律印副标题；不是夹具时这一格不看）。
@MainActor
enum KeeperHomeChrome {
    static var hidesSubtitle = false

    static var showsSubtitle: Bool { !(hidesSubtitle && V7LaunchOptions.isMockupFixture) }
}

struct KeeperHome: View {
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context

    /// 库存了东西就 +1（只用来让 body 重算：回执卡上的「撤销」状态、命中的小票改了）。
    @State private var dataVersion = 0
    private let chat = KeeperChat.shared
    private static let bottomID = "keeper-bottom"
    /// 会话流最后一块底下多留的一截：块往右下画在框外的硬影（`stHardShadow`）最深 4pt（答案卡 / 某一天的卡 / 电力条 4，
    /// 贴纸 / 回执卡右边「+1 章」3 —— Chat/ 目录与 `STPowerBar` 里写的偏移量）。原来底下只留 foot 那 104，滚到底时最后一块的
    /// 下沿正好贴着 foot 顶边（SMOKE S3-03 实拍：「再试一次」的框底在 770pt = 874 − 104），框外的硬影被 foot 的页底色盖掉
    /// （只剩右边一道荧光黄，SMOKE-NOTES L3）。
    private static let shadowRoom: CGFloat = 4

    init() {}

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        // 设计层 `STKeyboard`（键盘通知）：`height` 键盘盖住屏幕底多高（没有键盘 = 0），`didShowCount` 键盘起完了几次。
        let keyboard = STKeyboard.shared
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                STFlow {
                    KeeperHomeHeader(lang: lang, onHistory: { router.push(.history) }, onSettings: { router.push(.settings) })
                    SubscriptionLapseNote()      // 第三轮 S2b：订阅到期后那张「续上」纸条（F8-36、45；只出一次、能叉掉）
                    if !bridge.showsAvailable {
                        STPaperNote(text: STStripPart(KeeperFormat.outNote(lang: lang)))
                    }
                    if chat.isEmpty {
                        KeeperChatEmptyView(onSend: send)
                    }
                    ForEach(chat.turns) { turn in
                        KeeperChatTurnView(turn: turn)
                    }
                    // 会话流的底：foot（掌柜条 + 条下那截，104）+ 硬影余量 + 键盘盖住的那一截，滚动锚就是这一格：滚到底 = 它的下沿
                    // 对齐屏幕底，最后一块停在掌柜条上面。（原来底下这截是 `.padding(.bottom, footHeight)`、锚是最后一块下面高 0 的一格，
                    // `scrollTo(anchor: .bottom)` 对齐的是最后一块的下沿、不含那 104。）
                    // 这一页的掌柜条比别的页高 `KeeperAILabel.barLift`（条下面要放「内容由 AI 生成」），所以这一格也加上它：最后一块离条的距离照旧。
                    // 键盘（UX1 · D1）：壳给频道根页加了 `.ignoresSafeArea(.keyboard, edges: .bottom)`（根页不跟键盘缩，条自己浮在
                    // 键盘上），会话流不会替键盘让位 —— 这里自己把键盘高度加进底部留白，只动掌柜频道这一页，别的三个频道照旧。
                    Color.clear.frame(height: ST.M.footHeight + KeeperAILabel.barLift + Self.shadowRoom + keyboard.height)
                        .id(Self.bottomID)
                }
                .stPagePadding(full: false)
            }
            .scrollIndicators(.hidden)
            // 上下两头的安全区都不让（含键盘那一块）：原来只写 `.container`，键盘起来时滚动区多出一截 34pt 的底部内边距、
            // 可见高从 874 缩成 840（UX1 冒烟里 `onScrollGeometryChange` 量的），滚到底时最后一块比该停的地方高出 34。
            .ignoresSafeArea(edges: .vertical)
            .background(ST.Color.page.ignoresSafeArea())
            .onChange(of: KeeperHomeScrollTrigger(chat: KeeperHomeScroll(chat), keyboardShown: keyboard.didShowCount), initial: true) { old, new in
                // ⓪ 页面刚建出来（`initial: true` 时只有这一次 `old == new`）：只有最后一轮摆着没答的同意卡时滚到底（原因见 `KeeperHomeScroll`），
                // 推到下一轮主线程、等新建的页面先排好版；别的情形什么都不做，照旧从页顶看。
                if old == new {
                    if new.chat.scrollsOnAppear {
                        DispatchQueue.main.async { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                    }
                    return
                }
                // ① 新的一轮进来、这一轮多了话 / 卡（说了一句、点了贴纸、答句到了）；稿图 prepare 塞进来的那一轮不滚（照稿从页顶看）。
                if new.chat.isAfter(old.chat) {
                    guard new.chat.lastScrollsIntoView else { return }
                    withAnimation(.easeOut(duration: 0.22)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                    return
                }
                // ② 键盘起完了（点回掌柜条接着打字，UX1 · D1）：掌柜上一轮回的东西停在浮在键盘上的条上面。等「起完」不等「要起」：
                // 键盘往上升的那段动画里发的滚动会被吞掉（见 `STKeyboard.didShowCount`）。只在这一页正摆在前面时滚
                //（别的频道 / 子页 / 弹层里起的键盘只让底部留白变长，不动滚动位置）。
                guard new.keyboardShown != old.keyboardShown, keyboard.height > 0, router.channel == .keeper,
                      router.path(for: .keeper).isEmpty, router.sheet == nil else { return }
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
        }
        .onKeeperDataChange { dataVersion &+= 1 }
    }

    /// 例句：当作输入发给掌柜（同掌柜条的 →；有会话编排时桥整句转过去）。
    private func send(_ text: String) {
        router.keeperText = text
        Task { await bridge.submit(text, router: router, context: context) }
    }
}

/// 页眉（`chh`）：CH·04 掌柜 + 副标题 + 右上回执、齿轮。
/// 订阅到期之后（到期 / 扣款没成过了宽限期 / 退款，快照里有 `lapse`）副标题换成「现在用手机自带的 · 没联网」（新稿 110 / 129 / 130，第三轮 S4）。
/// 订阅直接读 `SubscriptionCenter.shared`（同同意卡那一行价钱：这一块也在没注入订阅的宿主里画）。
struct KeeperHomeHeader: View {
    let lang: String
    var onHistory: () -> Void
    var onSettings: () -> Void

    var body: some View {
        let lapsed = SubscriptionCenter.shared.snapshot.lapse != nil
        STChannelHeader(no: "04", title: L("掌柜", "Keeper", lang),
                        sub: KeeperHomeChrome.showsSubtitle ? KeeperFormat.headerSub(lapsed: lapsed, lang: lang) : nil) {
            HStack(spacing: 6) {
                STSquareButton(icon: "list", label: L("回执", "History", lang), action: onHistory)
                STSquareButton(icon: "gear", label: L("设置", "Settings", lang), action: onSettings)
            }
        }
    }
}

/// 会话流什么时候滚到底：会话流长了（`KeeperHomeScroll`），或键盘又起完了一次（`STKeyboard.didShowCount`，UX1 · D1）。
/// 并成一个值、挂一个 `.onChange`（类型深度纪律：UX1 量过，键盘那条单独再挂一个 `.onChange` 时 `KeeperHome.o` 峰值 44 KB，并成一个 42 KB）。
struct KeeperHomeScrollTrigger: Equatable {
    var chat: KeeperHomeScroll
    var keyboardShown: Int
}

/// 会话流「长了没有」的指纹：几轮、最后一轮几块、有没有话、在不在想。只增不减的那几格变大了就滚到底。
///
/// 另有一格 `lastPendingConsent`（最后一轮里有一张还没答的同意卡），管的是「页面刚建出来那一刻也要滚一次」，不进 `isAfter`：
/// 壳只在第一次去某个频道时才建那个频道的页面（`StreetShell.visited`）。从街区频道起步、在掌柜条里说一句时，
/// `KeeperConversation.submit` 在同一步里切到掌柜频道、开新的一轮、摆上同意卡 —— `KeeperHome` 是在会话流里已经有了这一轮和这张卡之后
/// 才建出来的，而 `.onChange` 不管初始值，页面停在页顶、之后再没有变化来触发滚动。卡矮的时候整个会话流比屏幕矮、本来就不用滚，
/// 卡多了一行之后内容比屏幕高，两颗钮压在掌柜条后面（界面测试 `AIChatSmokeUITests/testS1RuleConfirmWritesEn` 的失败原文：
/// 钮的下沿 785.3pt、掌柜条顶 777pt）。所以建出来那一刻按同一个「滚到底」补一次，停的位置不变（最后一块的下沿停在掌柜条上面）。
/// 只限同意卡：别的卡都是在页面已经建出来以后才一块一块加进来的，`isAfter` 那一条就会滚；稿图屏 prepare 塞的那一轮
/// （`scrollsIntoView == false`）照旧从页顶看。
struct KeeperHomeScroll: Equatable {
    var turns: Int
    var lastBlocks: Int
    var lastSays: Bool
    var lastThinking: Bool
    var lastScrollsIntoView: Bool
    var lastPendingConsent: Bool

    @MainActor init(_ chat: KeeperChat) {
        let last = chat.turns.last
        turns = chat.turns.count
        lastBlocks = last?.blocks.count ?? 0
        lastSays = last?.say != nil
        lastThinking = last?.isThinking ?? false
        lastScrollsIntoView = last?.scrollsIntoView ?? true
        lastPendingConsent = last?.blocks.contains { block in
            if case .consent(let card) = block { return card.decision == nil }
            return false
        } ?? false
    }

    /// 页面刚建出来那一刻要不要滚到底：最后一轮摆着没答的同意卡、且这一轮本来就是要滚进来的（不是稿图屏塞的）。
    var scrollsOnAppear: Bool { lastScrollsIntoView && lastPendingConsent }

    /// 比 `old` 多出东西了（多一轮，或同一轮多了块 / 话 / 在想）。
    func isAfter(_ old: KeeperHomeScroll) -> Bool {
        if turns != old.turns { return turns > old.turns }
        return lastBlocks > old.lastBlocks || (lastSays && !old.lastSays) || (lastThinking && !old.lastThinking)
    }
}

/// 答案块下面那张小票的行（15 屏：「11.24 · 星巴克 · 下午和同事 · 32.00」，金额不带符号、退款绿「+」）。
/// 钱庄的行（K1）照钱庄页同一套规矩 —— 直接用 U8 `BankCopy` / `BankModels` 的判断，⛔ 不另写一套：
/// · 进账 = 42 屏那一行（`BankCopy.incomeRow`：「工资」〔自动〕「公司 · 每月 20 号」，绿「+」）；
/// · 存取 = 43 屏那一行（`BankCopy.vaultRow`：「存 · 日本机票」绿「+」；「取 · 应急」黑字「−150.00」，稿图 43
///   `amt: '−150.00', kind: 'out'`，与 U8 `BankVaultModel.make` 同一个判断）；
/// · 欠条 / 报销 = 20 屏的单子那样黑字、不带号，标签说方向（`BankCopy.kindTag`：AA / 借出 / 借入 / 报销）；
///   钱回到我这儿的还款（别人还我、报销到账）= 20 屏「收回来的」那一行：绿「+」、标它挂的那张欠条的种类、小字
///   `BankCopy.receivedRowSub`（`IOUEngine.repayment`）；我还出去的黑字不带号、小字没写备注就「还了」。
///   名字照小票本身（谁），金额是这一张小票自己的数（⛔ 不是 20 屏那种「还剩多少」：答案块下面列的是「哪几张票」，
///   按时段末答时也和那时候的账对得上）。还款行（稿图 174，第四轮 W12 跟进）多一颗方向标，欠条还没还清时小字接上「还剩 £300」
///   （那张欠条现在的逐张未还额）—— 金额那一列照旧是这一张的数。
enum KeeperAnswerRows {
    /// 屏上印几张（E7 `KeeperAnswer.receiptIDs` 的注释：最多 20 张，屏上印前三张）。
    static let shown = 3

    static func rows(ids: [UUID], limit: Int, context: ModelContext, lang: String) -> [STReceiptRowModel] {
        let wanted = Array(ids.prefix(limit))
        guard !wanted.isEmpty else { return [] }
        let fetched = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { wanted.contains($0.id) }))) ?? []
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return wanted.compactMap { byID[$0] }.map { row($0, lang: lang, context: context) }
    }

    /// `context` 只有钱庄的行要（存取找目标、自动进的工资找固定进账、还款找它挂的那张欠条）；没给就按小票本身判。
    /// `iouDirTag`：分栏的答案卡里欠条本身那几行也带方向标（第五轮 R5A，见 `iouRow`）。
    static func row(_ t: Transaction, lang: String, context: ModelContext? = nil, iouDirTag: Bool = false) -> STReceiptRowModel {
        switch t.kind {
        case .income?:                               return incomeRow(t, lang: lang, context: context)
        case .savingsDeposit?:                       return vaultRow(t, lang: lang, context: context)
        case .loanOut?, .loanRepay?, .reimbursable?: return iouRow(t, lang: lang, context: context, dirTag: iouDirTag)
        default:                                     return receiptRow(t, lang: lang, kind: t.amount < 0 ? .income : .normal)
        }
    }

    /// 店里的小票（谁 · 备注 · 不带号的数）。退款（负数）绿「+」由 `kind` 定。
    static func receiptRow(_ t: Transaction, lang: String, kind: STReceiptRowModel.Kind, tag: String? = nil) -> STReceiptRowModel {
        let merchant = t.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (t.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date),
                                 n: merchant.isEmpty ? ShopNaming.displayName(canonical: t.category, lang: lang) : merchant,
                                 s: note.isEmpty ? nil : note,
                                 amount: KeeperFormat.plain(t.amount, t.currencyCode),
                                 kind: kind, tag: tag)
    }

    /// 欠条 / 还款 / 报销：黑字不带号 + 种类标签；钱回到我这儿的（还款、报销回款行是负数）绿「+」。
    /// 还款那一行的小字说清它是还款：钱回来的 = 20 屏「收回来的」那句（`BankCopy.receivedRowSub`：「Nando's 晚饭 · 转账收到了」）；
    /// 我还出去的照小票备注，没写备注就「还了」—— 不然「11.15 小王〔借入〕200.00」和「11.02 小王〔借入〕500.00」读着像借了两回。
    /// V2A（稿图 84）：
    /// · 报销垫付那一张：名字是欠条的「谁」—— 公司 / Work（同钱庄页 20 屏 `IOUEngine.who`、`KeeperBankCopy.who`），
    ///   小字 = 垫付那家 + 备注 · 等打款（`KeeperIOUNote.claimSub`：「Uber 出差 · 等打款」）；
    /// · 借出 / 借入 / AA：备注里只是把标签再说一遍的那一段不印（`KeeperIOUNote.trimmed`：〔借出〕「借给小李的 · 说月底还」→「说月底还」，
    ///   名字取这一行的「谁」）。
    ///   钱庄页（20 / 37）照旧印整条备注 —— 它不走这里（`BankModels.openRow`）。
    static func iouRow(_ t: Transaction, lang: String, context: ModelContext?, dirTag: Bool = false) -> STReceiptRowModel {
        let isRepayment = t.kind == .loanRepay || (t.kind == .reimbursable && t.amount < 0)
        // 一笔还款挂在哪张欠条上（种类、谁、为了什么）；对不上欠条照 `IOUEngine.repaymentRows` 的兜底。
        let repayment = isRepayment ? context.flatMap { IOUEngine.repayment(t.id, context: $0) } : nil
        let moneyBack = isRepayment && t.amount < 0
        let kind: IOURow.Kind
        switch t.kind {
        case .loanRepay?:     kind = repayment?.kind ?? (moneyBack ? .lent : .borrowed)
        case .reimbursable?:  kind = .claim
        default:              kind = IOUEngine.kind(of: t)
        }
        var row = receiptRow(t, lang: lang, kind: moneyBack ? .income : .normal, tag: BankCopy.kindTag(kind, lang: lang))
        var saidRepaidOnly = false          // 我还出去、没写备注 ⇒ 小字只有「还了」
        if moneyBack, let repayment {
            row.s = BankCopy.receivedRowSub(repayment, lang: lang)
        } else if t.kind == .reimbursable, t.amount > 0 {
            row.n = L("公司", "Work", lang)
            row.s = KeeperIOUNote.claimSub(merchant: t.merchant, note: t.note, settled: t.settledAt != nil, lang: lang)
        } else {
            row.s = KeeperIOUNote.trimmed(row.s, kind: kind, who: t.merchant)
            if isRepayment, !moneyBack, row.s == nil { row.s = L("还了", "repaid", lang); saidRepaidOnly = true }
        }
        // 还款那一行（稿图 174，第四轮 W12 跟进）：名字后面多一颗方向标 —— 照它挂的那张欠条的方向（`IOURow.direction`）：
        // 我还出去的「我欠」黑底、别人还我的「欠我」荧光底（同 94 屏那颗 `STDirTag`）。那张欠条还没还清就把还剩多少接在小字后面
        // （逐张的未还额 `IOURow.remaining`，同钱庄页）：我还出去、没写备注的那一行照稿图写「还了 £200 · 还剩 £300」（「还了」= 那张欠条
        // 一共还了多少 `IOURow.repaid`）；别的接在原来那句后面「… · 还剩 £150」。还清了的照原来的句式，不加「还剩」（稿图没画那一种）。
        // 只加在还款行上：84「别人欠我」那张卡的欠条行稿图没有方向标（94「我欠别人」那张卡是 `KeeperIOUOweCard`，本来就有）。
        if t.kind == .loanRepay, let repayment {
            row.dir = repayment.direction == .iOwe ? .iOwe : .owedToMe
            let c = repayment.currency
            if BankKit.minor(repayment.remaining, c) > 0 {
                let left = BankMoney.compact(repayment.remaining, c)
                let leftText = L("还剩 \(left)", "\(left) left", lang)
                if saidRepaidOnly {
                    let repaid = BankMoney.compact(repayment.repaid, c)
                    row.s = L("还了 \(repaid) · 还剩 \(left)", "repaid \(repaid) · \(left) left", lang)
                } else {
                    row.s = [row.s, leftText].compactMap { $0 }.joined(separator: " · ")
                }
            }
        }
        // 欠条本身那几行（第五轮 R5A · UI-SPEC §3.24「下面贴的小票：两个方向都有时，每一行名字后面带一颗方向标」，稿图 190）：
        // 分栏的答案卡里也带方向标 —— 借出、AA 别人欠我的「欠我」，借入、别人付的 AA「我欠」（同 `IOUEngine` 的方向：金额正 = 别人欠我）。
        // 只有一个方向的卡（84「别人欠我」）照旧不带（标题已经写了方向）；报销那几行稿图没画，不带。
        if dirTag, t.kind == .loanOut { row.dir = t.amount > 0 ? .owedToMe : .iOwe }
        // 别的币种的欠条 / 还款 / 报销（W10 跟进：问「谁」时它们也上卡）：大数是主币种，不带符号的「40.00」读起来像 £40 ——
        // 这一行的数带上自己的币种符号（「€40.00」）；主币种的行照旧不带（稿图 84 / 94）。
        let code = IOUEngine.code(t.currencyCode)
        if code != IOUEngine.code(StreetSettings.homeCurrency) {
            row.amount = STMoney.symbol(code) + STMoney.bare(t.amount, code)
        }
        return row
    }

    /// 进账：42 屏那一行（`BankCopy.incomeRow` + 绿「+」；自动进的找那条固定进账的日子，同 `BankIncomeModel.make`）。
    static func incomeRow(_ t: Transaction, lang: String, context: ModelContext?) -> STReceiptRowModel {
        let auto = BankKit.isBillSource(t.source)
        var day: Int?
        if auto {
            let fixed = context.map { IncomeEngine.fixedIncome(context: $0) } ?? []
            let template = fixed.filter(\.isActive).first { BankIncomeModel.matches($0, t) }
                ?? fixed.first { BankIncomeModel.matches($0, t) }
            day = template.map(BankIncomeModel.anchorDay) ?? StreetClock.calendar.component(.day, from: t.date)
        }
        let copy = BankCopy.incomeRow(source: IncomeSource(rawValue: t.category), merchant: t.merchant, note: t.note,
                                      auto: auto, day: day, suggested: false, lang: lang)
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date), n: copy.n, s: copy.s,
                                 amount: BankMoney.bare(t.amount, t.currencyCode), kind: .income, tag: copy.tag)
    }

    /// 存取：43 屏那一行（`BankCopy.vaultRow`；存 = 绿「+」，取 = 黑字「−」，同 `BankVaultModel.make`）。
    static func vaultRow(_ t: Transaction, lang: String, context: ModelContext?) -> STReceiptRowModel {
        let goal = context.flatMap { ctx in t.vaultGoalID.flatMap { VaultEngine.goal(id: $0, context: ctx) } }
        let copy = BankCopy.vaultRow(goalName: goal?.name ?? t.merchant, amount: t.amount, note: t.note,
                                     autoSave: t.source == ReceiptSource.autoSave, autoSaveAmount: goal?.autoSaveAmount,
                                     currency: t.currencyCode, lang: lang)
        let out = t.amount < 0
        return STReceiptRowModel(id: t.id.uuidString, tm: KeeperFormat.monthDay(t.date), n: copy.n, s: copy.s,
                                 amount: (out ? "−" : "") + BankMoney.bare(t.amount, t.currencyCode),
                                 kind: out ? .out : .income, tag: copy.tag)
    }
}

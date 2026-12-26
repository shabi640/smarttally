//
//  ShopPayPage.swift
//  finance · v7 屏幕组 U2（进店与小票）—— 06 进店（手填）· 07 掌柜带路 · 18 AA（路由 `.shopPay(shopID:, draft:)`）
//
//  kit.js `shopPage({ cat, skText, amount, fields, go })`（screens.html 06-shop-in / 07-shop-ai / 18-aa）：
//  店招「SHOP · 进店 / 吃饭」+ 右上 × → 掌柜一句 → 纸白金额框（£ GBP · 大数）→ 字段 → 黑键盘 → 底部大钮。
//  · 店招可点 → 33 选一家店（`.pickShop(.shopPay)`，回来读 `router.consumeShopPick`）；没认出店时掌柜说「金额我填了，店你选」+ 一排店。
//  · SHOP 一行是**商家**（07 稿里印「星巴克」、英文词典「哪家店 → Which place?」），点了系统键盘就地输入；
//    TIME 点了就地展开改时间（40 同款）；NOTE 点了系统键盘就地输入；
//    带路（掌柜的草稿）时多一行 LEARN 开关「以后『星巴克』都记到咖啡铺」（默认开，付款后 `RulesEngine.set(userDefined: false)`）；
//    AA 时多两行 AA（几人 · 平分 / 自定 · 谁付的，点了就地展开）和 MINE（我的 £24 · 别人欠我 £72）。
//  · 别人付的（97 / 115，UI-SPEC §3.20）：多 PAID 一行；只知道我的那份（115）AA 那行空着（灰字「补上一共多少、几个人（可不写）」）。
//    这种页上 PAID 点了开「谁付的」（116），AA / MINE 点了开「一共多少、几个人」（117 / 118）—— 两层是本页弹层
//    （`OwedShareSheets.swift`），按了只改页上的草稿，「记上」才写。PAID 选「我」：没写一共的变回普通的一张，写了一共的变成 18。
//  · 贴纸行（税 / 保 / 线上 / 报销 / 退款）只在草稿本来就带着贴纸时出现（稿图 06 / 07 / 18 都没有这一行，空草稿不加行；
//    贴纸照样能在 14 → 64 上贴）。
//  · 付款：组 `ReceiptDraft` → `ReceiptWriter.pay`（写入姿势见那个文件）→ 退回上一页 → `router.show(.printed(receiptID))`。
//    写不进去：掌柜那一句换成「出票口卡纸了，再来一次」，页上的东西都留着。模型不可用不影响这页。
//  ⚠️ 没直接用设计层的 `STShopPayPage` 组合件：它不滚动（掌柜那句长一点、AA 展开、键盘起来时键盘会被大钮压住），
//    这里用同一套零件（STShopSign / STSquareButton / STKeeperBubble / STAmountBox / STFields / STNumPad / STDock）按它的顺序搭进 ScrollView。
//  Duo（D5）：店招 + ✕ 换成设计层的 `STShopHead`（贴着条时 ✕ 搬到条上）；店招后面的气泡距上读 `pane`（Duo 8，手机 12）；
//    页边距与底钮让位读 `\.stPane`（`stPagePadding` / `dockBottom`）。手机上没人设 `\.stPane`，读到的都是原来的数。
//

import SwiftUI
import SwiftData

@Observable @MainActor
final class ShopPayModel {

    enum Panel: Hashable { case time, aa }
    enum Target: Hashable { case total, mine }
    /// 本页弹层：116 谁付的 / 117 · 118 一共多少、几个人（别人付的那一面，`OwedShareSheets.swift`）。
    enum LocalSheet: Hashable { case whoPaid, split }

    /// 稿图屏（116 / 117 / 118）要这一页一进来就开的那一层：开哪层、「谁付的」先选中谁、「一共多少」那层填着什么。页取了就清。
    struct MockupSheet {
        var sheet: LocalSheet
        var preselect: String? = nil
        var total: Double? = nil
        var people: Int? = nil
        /// 126 / 127：切到了「我的那份自己填」，我的那份填着这个数；`focusTotal` = 键盘在「一共」那个框（127）。
        var mine: Double? = nil
        var focusTotal = false
    }
    static var pendingMockupSheet: MockupSheet?
    /// 别人付的那种刚在这一页「记上」的那一笔（113 的「撤销」→ 回到这一页，UI-SPEC §3.13）：小票 id、店、页上记下去的那份草稿。
    /// 只在内存里；打印覆盖层按小票 id 对上才用，用了就清。我付的 / 普通的一张不记（08 / 19 的「撤销」照旧）。
    static var lastOwedPayment: (receiptID: UUID, shopID: UUID?, draft: ReceiptDraft)?
    /// 稿图屏给「一共多少、几个人」那一层预填的数（117：96 · 4 人；118：100 · 4 人）。
    private var presetTotal: Double?
    private var presetPeople: Int?
    private var presetMine: Double?
    private var presetFocusTotal = false

    // —— 来路 ——
    let initialShopID: UUID?
    let draft: ReceiptDraft?
    /// 草稿是掌柜带来的（07 / 18）：字段上贴「掌柜填的」、多一行 LEARN。
    let fromKeeper: Bool
    /// 这一页是 AA 那几页（18 / 97 / 115、钱庄 ＋ → AA 进来的）：进页那一刻草稿里带着 AA（含只知道我的那份）。
    /// 判据只在进页那一刻定，之后在页上开关 AA 不改它（设计原话：按页的种类定、不按量出来的高定，免得点开一个面板行高跟着跳）。字段收紧 `compactFields` 跟着它（题 140 第 2 条）。
    let opensAsAA: Bool

    // —— 页上的东西 ——
    var shop: TransactionCategory?
    var currency: String
    var amount: AmountInput
    var merchant: String
    var merchantByKeeper: Bool
    var date: Date
    var dateByKeeper: Bool
    var note: String
    var stickers: Set<Sticker>
    var showsStickerRow: Bool
    var learn = true
    // AA
    var aaOn: Bool
    var aaByKeeper: Bool
    /// PAID 一行还是掌柜填的那个人（页上换过人就不贴「掌柜填的」了）。
    var payerByKeeper: Bool
    var people: Int
    var customMine: AmountInput?
    var payerIsMe = true
    var payerName = ""
    /// 只知道我的那份（F3-12 / 稿图 115，草稿 `aa.isShareOnly` 带进来）：金额 = 我的那份，PAID / MINE 两行 + 空着的 AA 一行。
    /// 在「一共多少、几个人」那一层按了「补上」→ 变成别人付的 AA（97 的样子，`applySplit`）。
    var shareOnly: Bool
    var namesText: String
    var target: Target = .total
    // 状态
    var panel: Panel?
    /// 开着的本页弹层；`sheetPreselect` = 「谁付的」一开始选中哪一行（稿图屏用）。
    var sheet: LocalSheet?
    var sheetPreselect: String?
    var keeperLine: STStripPart = ""
    var error: String?
    var busy = false

    init(shopID: UUID?, draft: ReceiptDraft?) {
        initialShopID = shopID ?? draft?.shopID
        self.draft = draft
        fromKeeper = draft?.source == ReceiptSource.keeper
        opensAsAA = draft?.aa != nil
        let code = (draft?.currencyCode).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
        let cur = (code?.isEmpty == false ? code : nil) ?? StreetSettings.homeCurrency
        currency = cur
        let aa = draft?.aa
        amount = AmountInput(currency: cur, prefill: aa?.total ?? draft?.amount)
        merchant = draft?.merchant ?? ""
        merchantByKeeper = draft?.merchant?.isEmpty == false
        date = draft?.date ?? StreetClock.now()
        dateByKeeper = draft != nil
        note = draft?.note ?? ""
        stickers = draft?.stickers ?? []
        showsStickerRow = !(draft?.stickers ?? []).subtracting([.aa]).isEmpty
        // N3：草稿带着付款人（别人付的）⇒ 页上「谁付的」切到别人、名字填好；只知道我的那份 ⇒ 不开 AA 那一行。
        let payer = aa?.payerName
        let ownOnly = aa?.isShareOnly == true
        shareOnly = ownOnly
        aaOn = aa != nil && !ownOnly
        aaByKeeper = aa != nil && draft != nil
        payerByKeeper = payer != nil
        payerIsMe = payer == nil
        payerName = payer ?? ""
        people = max(2, aa?.people ?? 2)
        namesText = AAMath.otherNames(aa?.names ?? []).joined(separator: " ")
        if let aa, !ownOnly,
           let even = AAMath.split(total: aa.total, people: max(2, aa.people), payerIsMe: payer == nil, currency: cur),
           abs(even.mine - aa.mine) >= 0.005 {
            customMine = AmountInput(currency: cur, prefill: aa.mine)
        }
    }

    var entry: ReceiptEntry { draft?.entry ?? .spend }

    /// 分摊（AA 开着、金额 > 0 才有）。
    var split: AAMath.Split? {
        guard aaOn, entry == .spend, let total = amount.value, total > 0 else { return nil }
        let mine = customMine.flatMap { $0.isPositive ? $0.value : nil }
        return AAMath.split(total: total, people: people, mine: mine, payerIsMe: payerIsMe, currency: currency)
    }

    /// 别人付的（AA 开着且切到了别人，或只知道我的那份）：页面照 97（多 PAID 一行、不印 NOTE、钮是「记上」）。
    var otherPaid: Bool {
        guard entry == .spend else { return false }
        return shareOnly || (aaOn && !payerIsMe)
    }

    /// 只知道我的那份时的「分摊」：我的那份 = 金额框里的数、没有别人那几份（钮上的字照别人付的 AA 拼）。
    var ownShare: AAMath.Split? {
        guard shareOnly, entry == .spend, let mine = amount.value, mine > 0 else { return nil }
        return AAMath.Split(mine: mine, others: [])
    }

    /// 大钮亮不亮：有金额；店里的小票要有店；AA 要分得开（别人付的要写是谁）。
    var canPay: Bool {
        guard amount.isPositive, !busy else { return false }
        if entry == .spend && shop == nil { return false }
        if aaOn && entry == .spend {
            guard split != nil else { return false }
        }
        if otherPaid && payerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return true
    }

    var showsLearn: Bool {
        fromKeeper && entry == .spend && !aaOn && !shareOnly && shop != nil
            && !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: 别人付的那一面的两层（116 / 117 / 118）

    /// 别人付的时，页上现在的「我的那份」（只知道我的那份 = 金额框里的数；AA = 分出来的那一份）。还没金额 = nil。
    var currentMine: Double? { shareOnly ? ownShare?.mine : split?.mine }

    /// 点 PAID：开「谁付的」。
    func openWhoPaid(preselect: String? = nil) {
        sheetPreselect = preselect
        panel = nil
        sheet = .whoPaid
    }

    /// 点 AA / MINE（别人付的）：开「一共多少、几个人」。要先有金额（那一层要拿「我的那份」去比）。
    func openSplit() {
        guard currentMine != nil else { error = ReceiptCopy.enterAmountFirst; return }
        panel = nil
        sheet = .split
    }

    /// 「谁付的」那一层的数（纯数据；`known` = 欠条里出现过的人，由页从库里取了传进来）。
    func whoPaidModel(known: [WhoPaidSheetModel.Person], powerOn: Bool) -> WhoPaidSheetModel {
        WhoPaidSheetModel(stage: .draft, payer: payerIsMe ? "" : payerName.trimmingCharacters(in: .whitespacesAndNewlines),
                          mine: currentMine ?? (payerIsMe ? split?.mine : nil) ?? 0, currency: currency,
                          people: aaOn ? people : nil, total: aaOn ? amount.value : nil,
                          shop: shop?.name, powerOn: powerOn, day: ReceiptFormat.dot(date), repaid: 0, known: known)
    }

    /// 「一共多少、几个人」那一层的数。只知道我的那份 = 补（一共空着、人数从 2 起）；已经写了一共（97）= 改。
    func splitModel(powerOn: Bool) -> OwedSplitSheetModel? {
        guard let mine = currentMine else { return nil }
        return OwedSplitSheetModel(stage: .draft, hadFacts: aaOn, payer: payerName.trimmingCharacters(in: .whitespacesAndNewlines),
                                   currency: currency, said: mine, oldTotal: aaOn ? amount.value : nil,
                                   oldPeople: aaOn ? people : nil, shop: shop?.name, powerOn: powerOn,
                                   day: ReceiptFormat.dot(date), repaid: 0,
                                   total: aaOn ? amount.value : presetTotal, people: presetPeople ?? (aaOn ? people : 2),   // 稿图屏 143：97 上人数点成了 3
                                   split: customMine != nil || presetMine != nil ? .custom : .even, customMine: customMine?.value ?? presetMine,
                                   startOnTotal: presetFocusTotal)
    }

    /// 「谁付的」按了右边那颗钮（UI-SPEC §3.20 那三条）：换成别人 = 欠条记到那个人名下；
    /// 选「我」：没写一共的变回一张普通的小票（PAID / MINE 两行收起来、钮变回「付款」），写了一共的变成 18（我付的 AA）。
    func applyPayer(_ choice: OwedSharePayer) {
        switch choice {
        case .other(let name):
            payerIsMe = false
            payerName = name
        case .me:
            payerIsMe = true
            payerName = ""
            shareOnly = false
        }
        payerByKeeper = false
        error = nil
        sheet = nil
    }

    /// 「一共多少、几个人」按了「补上 / 改成」：页面变成 97 的样子（金额框 = 一共，多出 AA 那一行）；
    /// 我的那份不是平分出来的那一份（自己填的 / 118 留我说的）= 自定。
    func applySplit(_ r: OwedSplitResult) {
        guard let total = r.total else {
            // 新稿 126：「我的那份自己填」、一共空着 = 和没补一样，只记我的那份（自己填的那个数）；页面还是 115 的样子。
            amount = AmountInput(currency: currency, prefill: r.mine)
            error = nil
            sheet = nil
            return
        }
        shareOnly = false
        aaOn = true
        aaByKeeper = false
        people = r.people
        amount = AmountInput(currency: currency, prefill: total)
        customMine = r.even ? nil : AmountInput(currency: currency, prefill: r.mine)
        target = .total
        error = nil
        sheet = nil
    }

    /// 金额框里印的（AA 自定我的那份时，键盘改的是「我的那份」）。
    var boxAmount: String? {
        target == .mine ? customMine?.display : amount.display
    }

    var boxCurrency: String {
        let base = ReceiptFormat.boxCurrency(currency)
        return target == .mine ? base + L(" · 我的那份", " · MY SHARE") : base
    }

    func press(_ key: STNumPad.Key) {
        error = nil
        if target == .mine, customMine != nil {
            customMine?.press(key)
        } else {
            amount.press(key)
        }
    }

    /// 字段里 AA 那一组（`ShopPaySplitRows` 照这个画；单测读）：
    /// · 18 我付的：AA「4 人 · 平分 · 我付的」/ MINE「我的 £24 · 别人欠我 £72」（与改之前逐字相同）；
    /// · 97 别人付的：AA「4 人 · 平分」/ PAID「小李付的 · 不是我」/ MINE「我的 £24 · 我欠小李 £24」；
    /// · 115 只知道我的那份：PAID 同上 / MINE「我欠小李 £24」/ AA 空着（灰字「补上一共多少、几个人（可不写）」）。
    /// 从草稿带进来、页上没改过的格贴「掌柜填的」（97：AA、PAID 贴；MINE 不贴）。
    /// `v == nil` = 空着：印 `placeholder`（MINE 还没金额「先输入金额」）。
    struct SplitRow: Equatable { let k: String; let v: String?; let byKeeper: Bool; var placeholder: String? = nil }

    func splitRows(lang: String = AppLanguage.current) -> [SplitRow] {
        guard entry == .spend, aaOn || shareOnly else { return [] }
        var rows: [SplitRow] = []
        if aaOn {
            rows.append(SplitRow(k: "AA", v: ReceiptCopy.aaRow(people: people, custom: customMine != nil, payerIsMe: payerIsMe,
                                                                payer: payerName, lang: lang), byKeeper: aaByKeeper && fromKeeper))
        }
        if otherPaid {
            rows.append(SplitRow(k: "PAID", v: ReceiptCopy.paidRow(payer: payerName, lang: lang), byKeeper: payerByKeeper && fromKeeper))
        }
        let mine: String?
        if shareOnly {
            mine = ownShare.map { ReceiptCopy.oweOnlyRow($0.mine, payer: payerName, currency: currency, lang: lang) }
        } else {
            mine = split.map { ReceiptCopy.mineRow($0, payerIsMe: payerIsMe, payer: payerName, currency: currency, lang: lang) }
        }
        rows.append(SplitRow(k: "MINE", v: mine, byKeeper: false, placeholder: L("先输入金额", "enter an amount first", lang)))
        if shareOnly {
            rows.append(SplitRow(k: "AA", v: nil, byKeeper: false, placeholder: ReceiptCopy.addSplitPlaceholder(lang)))
        }
        return rows
    }

    /// 底部大钮上的字（亮着时）；暗着 = nil。
    func payButtonTitle(lang: String = AppLanguage.current) -> String? {
        guard canPay, let value = amount.value else { return nil }
        return ReceiptCopy.payTitle(amount: value, currency: currency, shop: shop, entry: entry, split: split ?? ownShare,
                                    payerIsMe: payerIsMe, payer: payerName, lang: lang)
    }

    /// 底部大钮放不下时的短说法（`ReceiptCopy.payTitleShorter`）；暗着 = nil。
    func payButtonShorter(lang: String = AppLanguage.current) -> [String]? {
        guard canPay, let value = amount.value else { return nil }
        return ReceiptCopy.payTitleShorter(amount: value, currency: currency, shop: shop, entry: entry, split: split ?? ownShare,
                                           payerIsMe: payerIsMe, payer: payerName, lang: lang)
    }

    // MARK: 读库

    func load(context: ModelContext, bridge: KeeperBridge) {
        if shop == nil, let id = initialShopID { shop = ShopsEngine.shop(id: id, context: context) }
        if shop == nil, let name = draft?.shopName { shop = ShopNaming.resolve(name, context: context) }
        if shop?.isClosed == true { shop = nil }
        refreshLine(context: context, bridge: bridge)
        if let m = Self.pendingMockupSheet {
            Self.pendingMockupSheet = nil
            presetTotal = m.total
            presetPeople = m.people
            presetMine = m.mine
            presetFocusTotal = m.focusTotal
            if m.sheet == .whoPaid { openWhoPaid(preselect: m.preselect) } else { openSplit() }
        }
    }

    func setShop(_ id: UUID, context: ModelContext, bridge: KeeperBridge) {
        guard let s = ShopsEngine.shop(id: id, context: context) else { return }
        shop = s
        error = nil
        refreshLine(context: context, bridge: bridge)
    }

    /// 掌柜那一句：掌柜带来的草稿 → 掌柜条带来的那句（没有就按草稿拼）；快捷指令 / 截图交接的草稿 → 「快捷指令带来的这一笔」；
    /// 手填（含别的页面预填的草稿，例：20 钱庄的 ＋ 开一张空的 AA）→ 这家店本月的事实句。
    func refreshLine(context: ModelContext, bridge: KeeperBridge) {
        let handedOver = [ReceiptSource.keeper, ReceiptSource.shortcut, ReceiptSource.ocr]
        if let draft, handedOver.contains(draft.source) {
            if let line = bridge.keeperLine(for: draft) {
                keeperLine = STStripPart(line, bold: ReceiptCopy.boldParts(in: line, shop: shop))
            } else {
                let power = PowerEngine.status(context: context)
                let powerOn = power.map { ReceiptRules.code($0.currencyCode) == ReceiptRules.code(currency) } ?? false
                keeperLine = ReceiptCopy.draftLine(merchant: draft.merchant, amount: draft.aa?.total ?? draft.amount,
                                                   currency: currency, shop: shop, aa: draft.aa, powerOn: powerOn,
                                                   fromShortcut: draft.source != ReceiptSource.keeper)
            }
            return
        }
        if let shop {
            keeperLine = ReceiptCopy.shopInLine(shop: shop, currency: currency, context: context)
        } else {
            keeperLine = STStripPart(L("先选一家店，再按金额；付完我给你打小票。", "Pick a shop, then the amount. Pay and I'll print your receipt."))
        }
    }

    // MARK: 付款

    /// 页上的样子 → 草稿（交给 `ReceiptWriter.pay`）。
    func assembledDraft() -> ReceiptDraft {
        var d = draft ?? ReceiptDraft(currencyCode: currency, date: date, source: ReceiptSource.manual)
        d.shopID = shop?.id
        d.shopName = shop?.name
        let m = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        d.merchant = m.isEmpty ? nil : m
        d.amount = amount.value
        d.currencyCode = currency
        d.date = date
        d.note = note
        var s = stickers
        if aaOn || (shareOnly && entry == .spend) { s.insert(.aa) } else { s.remove(.aa) }
        d.stickers = s
        let payer: String? = payerIsMe ? nil : payerName.trimmingCharacters(in: .whitespacesAndNewlines)
        if aaOn, entry == .spend, let total = amount.value, let split {
            let names = namesText.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "，" || $0 == "、" }).map(String.init)
            d.aa = AASplitDraft(total: total, mine: split.mine, people: people, names: names, payer: payer)
        } else if shareOnly, entry == .spend, let mine = amount.value {
            d.aa = .shareOnly(mine: mine, payer: payer ?? "")
        } else {
            d.aa = nil
        }
        return d
    }

    func pay(context: ModelContext, router: AppRouter) {
        guard canPay else { return }
        busy = true
        defer { busy = false }
        do {
            let paid = assembledDraft()
            let payment = try ReceiptWriter.pay(paid, shop: shop, learn: showsLearn && learn,
                                                payerIsMe: payerIsMe, payerName: payerName, context: context)
            Self.lastOwedPayment = otherPaid ? (payment.receiptID, shop?.id, paid) : nil
            // AI 接口批（C1）：从聊天里草稿卡的「改一下」进来的，把页上存下去的最终值报回那张卡（`edited_applied`）；
            // 别的来路什么都不做。从这一页返回不报（不算「算了」，卡继续等）。
            AssistantServices.shared.previews.pagePaid(openedWith: draft, payment: payment, now: StreetClock.now())
            router.pop()
            router.show(.printed(receiptID: payment.receiptID))
        } catch {
            self.error = ReceiptCopy.paperJam
        }
    }
}

/// 底托里的内容（具名 struct = 类型边界，ShopPayPage 的类型深度）：平时只有付钱钮；数字键盘钉住时（题 608 A）键盘在钮上面 8，一起不动、不滑。
/// 键盘钉住时固定 44 / 6（`stNumPadForced`），上沿的渐隐 + 6 点页面色由底托（`STDockBase`）从键盘上方铺起，所以被截住的内容不会漏到键盘四周。
private struct ShopPayDockStack<Pay: View>: View {
    var docked: Bool
    var onKey: (STNumPad.Key) -> Void
    var pay: Pay

    var body: some View {
        // 钮一直是同一个（键盘进出时它不退场重来）；键盘进出不带过渡，动画由页面上整个底托那一层关掉。
        VStack(spacing: STNumPadFit.sheetPadTop) {
            if docked {
                STNumPad(onKey: onKey).environment(\.stNumPadForced, STNumPadFit.Layout(keyHeight: STNumPadFit.shortKey, rowGap: STNumPadFit.gap))
                    .transition(.identity)
            }
            pay
        }
    }
}

/// 进店页滚动区上挂的几样（具名 struct = 类型边界，ShopPayPage 的类型深度）：AA 那几页字段收紧（题 140 第 2 条，只套这一页的内容，底下的弹层不跟着变）；
/// 键盘起来时滚动区底边让出的高（`keyboardPadding`）；还能不能往下滑（底钮底托渐隐，G4）。
private struct ShopPayScrollExtras: ViewModifier {
    let opensAsAA: Bool
    /// 键盘起来时滚动区底边让出钮占的高（页面读 `STKeyboard.shared.height` 算好传进来：在页面 body 里读，键盘一动页面就重排；放进 modifier 里读，系统滚到正在打的那一行的时机会晚一拍，SE 实拍行的下半截被钮盖住）；没键盘 = 0。
    let keyboardPadding: CGFloat
    @Binding var scrollsDown: Bool
    /// 「页面不用往下滑」的那条线（底钮上沿往上 8）在内容坐标系里的 y（题 606 A：矮屏档键盘放不下时键高 44，判据见 `STNumPadFit`）；键盘起来时不更新，保持上一次的数，键高不随键盘跳。
    @Binding var line: STNumPadFit.Line?
    let dockBottom: CGFloat
    /// 只有矮屏排法（`pane.compactHeight`）才量；手机普通档（402、393）不量、不写状态。
    let measures: Bool
    /// 手机那一格：半路量到的线不认（`STNumPadFit.keptLine`）。
    let phone: Bool
    /// 数字键盘现在钉不钉（题 608 A）：页面里那一份（`STNumPad`）量到「差 > 20.5、手机那一格」时用偏好值报上来，这里只在真变了时写；普通档的键盘不报，一次都不写。
    @Binding var padPinned: Bool

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(STNumPadPinnedKey.self) { new in
                if padPinned != new { padPinned = new }
            }
            .transformEnvironment(\.stPane) { if opensAsAA { $0.compactFields = true } }
            .safeAreaPadding(.bottom, keyboardPadding)
            .stScrollsDown($scrollsDown)
            .onScrollGeometryChange(for: STNumPadFit.Line?.self) { geo in
                STNumPadFit.limitIfMeasuring(measures, containerHeight: geo.containerSize.height, insetBottom: geo.contentInsets.bottom, dockBottom: dockBottom)
                    .map { STNumPadFit.Line(y: $0, bottomInset: geo.contentInsets.bottom) }
            } action: { _, new in
                guard let new, STKeyboard.shared.height == 0 else { return }
                let kept = STNumPadFit.keptLine(old: line, new: new, phone: phone)
                if line != kept { line = kept }
            }
    }
}

struct ShopPayPage: View {
    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane

    @State private var model: ShopPayModel
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false
    /// 页面不用往下滑的那条线（内容坐标系），交给键盘块判键高（题 606 A）；量到之前 nil。
    @State private var padLine: STNumPadFit.Line?
    /// 数字键盘量到的结果是「钉住」（题 608 A：只有 SE 那一格、差 > 20.5 时才会是 true）。
    @State private var padPinned = false

    /// 店招后面那句掌柜话距上 8：kit.css 1228 `.duo .dpane .shophead + .sk { margin-top: 8px }` + 题 140（矮屏档 / 字段收紧档也收到 8，G3）。
    /// 手机 12 = kit.css 234 `.sk { margin-top: 12px }`（= `STKeeperBubble` 自带的 `stDefaultMargin(top: 12)`，所以手机上覆盖成 12 和不覆盖一样）。
    static let tightBubbleTop: CGFloat = 8

    /// 这会儿肯不肯把数字键盘钉进底托（题 608 A）：只有手机那一格（SE）、没有系统键盘、没开就地面板（改时间 / AA 展开）才肯；
    /// 系统键盘起来（点 NOTE 打字）、就地面板开着时键盘回到页面里原来的位置（键高仍是 44，不跳）。折叠屏各格、402 / 393 恒 false。
    private var docksPad: Bool {
        pane.kind == .phone && pane.compactHeight && STKeyboard.shared.height == 0 && model.panel == nil
    }

    /// 折叠屏的格、矮屏档（SE）、字段收紧档 ⇒ 8；其余手机 12。
    static func bubbleTop(pane: STPaneMetrics) -> CGFloat {
        pane.kind != .phone || pane.compactHeight || pane.compactFields ? tightBubbleTop : 12
    }

    /// AA 那几页（`model.opensAsAA`）字段收紧（题 140 第 2 条）：整页套这一份度量，页上自己读的（掌柜那句上边距）也用它。
    private var fieldsPane: STPaneMetrics {
        guard model.opensAsAA else { return pane }
        var m = pane
        m.compactFields = true
        return m
    }

    init(shopID: UUID?, draft: ReceiptDraft?) {
        _model = State(initialValue: ShopPayModel(shopID: shopID, draft: draft))
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView(.vertical) {
                STFlow {
                    header
                    STKeeperBubble(text: model.error.map { STStripPart($0) } ?? model.keeperLine)
                        .stMargin(top: Self.bubbleTop(pane: fieldsPane))
                    if model.shop == nil && model.entry == .spend { shopChips }
                    STAmountBox(currency: model.boxCurrency, amount: model.boxAmount)
                    STFields { fields }
                    if model.panel == .time { TimePickPanel(date: dateBinding, now: StreetClock.now()) }
                    if model.panel == .aa { aaPanel }
                    if model.showsStickerRow { stickerRow }
                    STNumPad { model.press($0) }     // 钉住时这里只占位（同高的空），真的键盘在底托里（下面 `ShopPayDockStack`）
                    STDockTail()     // 让最后一行键盘滚到底部大钮上面（.dock 离底，手机 30 / SE 16 / Duo 24，kit.css 225 / 1180；+ 钮 54 + 8 − 页面已让过的横条）
                }
                .stPagePadding(full: true)
                .stNumPadFitHost(limit: padLine?.y, docks: padPinned && docksPad)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(.container, edges: .top)
            // 键盘起来时底钮浮在键盘上面、盖着滚动区的最下面一截（钮 54 + 离底 + 缝 8）：不给滚动区让出这一截，系统只会把正在打的那一行滚到「键盘上沿」，
            // 行的下半被底钮盖住（SE 点 NOTE：整行压在钮底下；393 上也盖住下半）。键盘起来时滚动区底边让出钮占的高，系统就把那一行滚到钮上面；没键盘 = 0，一个像素不变。
            .modifier(ShopPayScrollExtras(opensAsAA: model.opensAsAA, keyboardPadding: STKeyboard.shared.height > 0 ? STDockBase.reserve(dockBottom: pane.dockBottom) : 0,
                                          scrollsDown: $scrollsDown, line: $padLine, dockBottom: pane.dockBottom, measures: pane.compactHeight, phone: pane.kind == .phone, padPinned: $padPinned))
            // .dock { bottom: 30px } 从屏幕底量（稿图坐标），不是从 home 条上面量；键盘起来时照样浮在键盘上（只忽略容器安全区）。
            // 键盘起来时不画底托：钮浮在键盘上面，系统把正在打的那一行滚到「钮上 8」的线上，行的下沿离钮顶只剩 2–3 点（SE 实拍），底托的 6 点页面色和 18 点渐隐都会盖住这一行的下沿；
            // 没键盘时照常（底托、能滑时的渐隐）。
            STDock(fades: scrollsDown, base: STKeyboard.shared.height == 0) {
                ShopPayDockStack(docked: padPinned && docksPad, onKey: { model.press($0) }, pay: payButton)
            }
                // 钉住 ↔ 回到页面里（系统键盘起 / 收、就地面板开 / 关）整个底托一帧换完、不带动画：跟着系统键盘的动画走的话，键盘会和页面里那份叠着淡、
                // 底托的页面色慢慢淡出（页面里那份键盘先是一块白）。这个值只在钉住那一支会变。
                .transaction(value: padPinned && docksPad) { $0.animation = nil }
                .ignoresSafeArea(.container, edges: .bottom)
            ShopPayOwedSheets(model: model)
        }
        .background(ST.Color.page.ignoresSafeArea())
        .onAppear { model.load(context: context, bridge: bridge) }
        .onChange(of: router.shopPick) { _, _ in
            if let id = router.consumeShopPick(for: .shopPay) { model.setShop(id, context: context, bridge: bridge) }
        }
    }

    // MARK: 店招 + ×

    /// `.shophead`（kit.css 229）：店招 + 右上 ✕，由设计层 `STShopHead` 画（手机上和原来手写的一样：同一个 HStack、10 间距、顶 60）。
    /// Duo 上贴着条的格里 ✕ 变透明占位、改往条上发一颗「关闭」（kit.css 1176 / 1183）。
    private var header: some View {
        STShopHead(closeLabel: L("关掉", "Close"), onClose: { router.pop() }) {
            Button { router.present(.pickShop(.shopPay)) } label: {
                STShopSign(icon: signIcon, name: signName, small: ReceiptCopy.shopInSmall)
            }
            .buttonStyle(STPressStyle())
            .disabled(model.entry != .spend)
        }
    }

    private var signIcon: String {
        guard model.entry == .spend else { return "swap" }
        return model.shop?.iconName ?? "unfiled"
    }

    private var signName: String {
        guard model.entry == .spend else { return ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName) }
        return model.shop.map { ReceiptCopy.shopName($0) } ?? L("选一家店", "Pick a shop")
    }

    /// 没认出店：一排店（07 屏的状态「店你选」）。
    private var shopChips: some View {
        let shops = ShopsEngine.openShops(context: context)
        return STFilters(items: shops.map { STFilterItem.chip(ReceiptCopy.shopName($0), id: $0.id.uuidString) }) { item in
            if let id = UUID(uuidString: item.id) { model.setShop(id, context: context, bridge: bridge) }
        }
    }

    // MARK: 字段

    @ViewBuilder private var fields: some View {
        // 钱庄那几种（掌柜的进账 / 借还草稿）这一格是人：WHO「谁」。
        ReceiptTextField(k: model.entry == .spend ? "SHOP" : "WHO", text: merchantBinding,
                         placeholder: model.entry == .spend ? (model.shareOnly ? ReceiptCopy.whichPlaceOptional : ReceiptCopy.whichPlace)
                                                            : L("谁", "Who?"),
                         tag: model.merchantByKeeper && model.fromKeeper ? ReceiptCopy.byKeeper : nil)
        Button { toggle(.time) } label: {
            STField(k: "TIME", v: ReceiptFormat.relative(model.date, now: StreetClock.now()),
                    tag: model.dateByKeeper && model.fromKeeper ? ReceiptCopy.byKeeper : nil)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        if (model.aaOn || model.shareOnly) && model.entry == .spend {
            ShopPaySplitRows(model: model, toggle: toggle)
        }
        // 97：别人付的那一版没有 NOTE 一行（稿图 97 / 简报列的五行）；写过的备注照样随小票落库。
        if !model.otherPaid {
            ReceiptTextField(k: "NOTE", text: $model.note, placeholder: ReceiptCopy.notePlaceholder)
        }
        if model.showsLearn, let shop = model.shop {
            STField(k: "LEARN", v: ReceiptCopy.learnRow(merchant: model.merchant.trimmingCharacters(in: .whitespaces), shop: shop),
                    sw: $model.learn)
        }
    }

    private var merchantBinding: Binding<String> {
        Binding(get: { model.merchant }, set: { new in
            if new != model.merchant { model.merchantByKeeper = false }
            model.merchant = new
        })
    }

    private var dateBinding: Binding<Date> {
        Binding(get: { model.date }, set: { model.date = $0; model.dateByKeeper = false })
    }

    private func toggle(_ panel: ShopPayModel.Panel) {
        model.panel = model.panel == panel ? nil : panel
    }

    // MARK: AA 就地展开

    private var aaPanel: some View {
        STFlow {
            STFilters(items: [.label(L("几个人", "People")), .chip("−", id: "minus"),
                              .label(L("\(model.people) 人", "\(model.people)")), .chip("+", id: "plus")]) { item in
                if item.id == "minus" { model.people = max(2, model.people - 1) }
                if item.id == "plus" { model.people = min(AASplit.maxPeople, model.people + 1) }
            }
            STFilters(items: [.label(L("怎么分", "Split")), .chip(L("平分", "equal"), id: "even"),
                              .chip(L("自定", "custom"), id: "custom")],
                      selected: [model.customMine == nil ? "even" : "custom"]) { item in
                if item.id == "even" { model.customMine = nil; model.target = .total }
                if item.id == "custom", model.customMine == nil {
                    model.customMine = AmountInput(currency: model.currency, prefill: model.split?.mine)
                    model.target = .mine
                }
            }
            STFilters(items: [.label(L("谁付的", "Paid by")), .chip(L("我付的", "me"), id: "me"),
                              .chip(L("别人付的", "someone else"), id: "other")],
                      selected: [model.payerIsMe ? "me" : "other"]) { item in
                // 「别人付的」：是谁在「谁付的」那一层上选（116）；选了人页面才变成 97 的样子。
                if item.id == "other" { model.openWhoPaid() }
            }
            STFields(tight: true) {
                ReceiptTextField(k: "NAMES", text: $model.namesText,
                                 placeholder: L("名字，空格分开，可不填", "names, space-separated, optional"), tight: true)
            }
        }
    }

    // MARK: 贴纸行（草稿带着贴纸时）

    private var stickerRow: some View {
        let kinds: [Sticker] = [.tax, .warranty, .online, .claim, .refund]
        return STFilters(items: [.label(L("贴纸", "Stickers"))] + kinds.map { STFilterItem.chip($0.label(), id: $0.rawValue) },
                         selected: Set(model.stickers.map(\.rawValue))) { item in
            guard let s = Sticker(rawValue: item.id) else { return }
            if model.stickers.contains(s) { model.stickers.remove(s) } else { model.stickers.insert(s) }
        }
    }

    // MARK: 大钮

    @ViewBuilder private var payButton: some View {
        if model.canPay, let value = model.amount.value {
            STButton(model.payButtonTitle() ?? ReceiptCopy.payTitle(amount: value, currency: model.currency, shop: model.shop,
                                                                    entry: model.entry, split: model.split, payerIsMe: model.payerIsMe,
                                                                    payer: model.payerName),
                     icon: "check", style: .lime, expand: true, fitting: model.payButtonShorter() ?? []) {
                model.pay(context: context, router: router)
            }
        } else {
            STButton(model.amount.isPositive && model.shop == nil && model.entry == .spend
                        ? ReceiptCopy.pickShopFirst : ReceiptCopy.enterAmountFirst,
                     style: .dim, expand: true)
        }
    }
}

// MARK: - AA / PAID / MINE 几行（18 我付的 · 97 别人付的 · 115 只知道我的那份）

/// 字段里 AA 那一组，拆出来返回具体类型（类型深度纪律：`fields` 里少堆分支）。字由 `ShopPayModel.splitRows` 出。
/// 点一行：我付的（18）照旧 —— AA 就地展开、MINE 切换键盘改哪个数；别人付的（97 / 115）—— PAID 开「谁付的」（116），
/// AA、MINE 开「一共多少、几个人」（117 / 118）。
private struct ShopPaySplitRows: View {
    @Bindable var model: ShopPayModel
    var toggle: (ShopPayModel.Panel) -> Void

    var body: some View {
        ForEach(Array(model.splitRows().enumerated()), id: \.offset) { _, row in
            Button { tap(row.k) } label: {
                STField(k: row.k, v: row.v, placeholder: row.placeholder, tag: row.byKeeper ? ReceiptCopy.byKeeper : nil)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
        }
    }

    private func tap(_ k: String) {
        if model.otherPaid {
            if k == "PAID" { model.openWhoPaid() } else { model.openSplit() }
            return
        }
        switch k {
        case "AA": toggle(.aa)
        default:
            guard model.customMine != nil else { return }
            model.target = model.target == .mine ? .total : .mine
        }
    }
}

/// 进店页上那两层本页弹层（116 谁付的 / 117 · 118 一共多少、几个人）。按了只改页上的草稿。
private struct ShopPayOwedSheets: View {
    @Bindable var model: ShopPayModel
    @Environment(\.modelContext) private var context
    /// 关的时候 `model.sheet` 已经是 nil，滑下去那一下还得画它。
    @State private var last: ShopPayModel.LocalSheet?

    var body: some View {
        // 不套 `.ignoresSafeArea()`：宿主顶在安全区顶（状态栏下沿），矮屏放不下时弹层最高长到这个高度、标题不压状态栏；
        // 暗幕自带 `.ignoresSafeArea()`、宿主的框自带 `.ignoresSafeArea(edges: .bottom)`，放得下时位置不变、暗幕照样盖满全屏。
        STSheetHost(isPresented: Binding(get: { model.sheet != nil }, set: { if !$0 { model.sheet = nil } })) {
            if let s = model.sheet ?? last { content(s) }
        }
        // 只横向、只 container（折叠屏上的一句，写法同 `NewShopPage` 的两个宿主）：Duo 上导航栈里的页拿到的是窗口的真安全区（竖条那一边 84，D4 实测），
        // 宿主不横向忽略的话框已经被让掉 84、面板（`STSheetRailInset`）再让 84 就多让一份，暗幕也盖不到条那一列；手机竖屏横向安全区是 0，这一句不起作用。
        .ignoresSafeArea(.container, edges: .horizontal)
        .onChange(of: model.sheet) { _, s in if let s { last = s } }
    }

    @ViewBuilder private func content(_ s: ShopPayModel.LocalSheet) -> some View {
        let powerOn = KeeperDraftCardCopy.powerOn(currency: model.currency, context: context)
        switch s {
        case .whoPaid:
            WhoPaidSheet(model: model.whoPaidModel(known: WhoPaidSheetModel.knownPeople(context: context, lang: AppLanguage.current),
                                                   powerOn: powerOn),
                         preselect: model.sheetPreselect,
                         onCancel: { model.sheet = nil },
                         onConfirm: { model.applyPayer($0); return nil })
        case .split:
            if let m = model.splitModel(powerOn: powerOn) {
                OwedSplitSheet(model: m, onCancel: { model.sheet = nil }, onConfirm: { model.applySplit($0); return nil })
            }
        }
    }
}

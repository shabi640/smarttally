//
//  AssistantWriteToolsPagesPrefill.swift
//  finance · v7 AI 接口批 · 用现有页面办的五个写入：预填槽的「交接条」与八张页面各自取走的那一口（单元 C3；契约 §2.10）
//
//  值放在总控的 `AssistantPrefill`（契约 §2.10 那张表的槽）；这里多记一张「交接条」：给哪一页、哪一样东西、开哪一档。
//  为什么要多这一张（契约里的槽只装值，不够用的三处，写进 C3-NOTES ⑥，先用这张本地条顶上）：
//  · **认对象**：`AssistantPrefill` 的槽不带对象 id。SwiftUI 重画导航栈时会把栈里已有的页再 init 一遍（例：栈里已经有一张 28，
//    又压进另一张 28），不认 id 就会被旧的那一页取走。条上写着 id，只有那一页取得到。
//  · **开哪一档**：37 一张欠条要直接摆「收了一部分 / 改金额 / 删掉」那一档，48 要直接摆「不报了」，68 要直接摆「删掉」的确认，
//    28 改一条要直接弹出 NAME / AMOUNT / NOTE 那张小弹层 —— 槽里只有金额，分不出档。
//  · **过期**：条记着放的时刻，`lifetime` 秒内没人取就作废（取的时候一并清掉），⛔ 不留着缠上用户下一次自己打开那一页。
//    跳页面是同步的（放槽 → `router.push` / `present` → 那一页下一帧就 init / onAppear），正常路上一帧之内就取走了。
//
//  取的规矩（每一页只调这里的一个函数，一处）：对得上才取，取走即清（条和值一起清）；对不上不动（留给对的那一页）；过期的清掉。
//  FX-B（复审 R1-5）：每张条带一个交接记号（`stamp`），被页面取走时记下「哪一次交接、几点取的」（`takenAt`）——
//  新建类的交接（新账单、新店、新目标、新保修件）只认取走之后的回执，条没人取 ⇒ 那一页没开过 ⇒ 之后用户自己建的同类东西与它无关。
//  ⚠️ 这里的值只是「页面上先填好的字」，不是写入：用户在那一页按了保存 / 确认才写（规格 §6.2）。
//

import Foundation

@MainActor
enum AssistantPagePrefill {

    /// 一张交接条：给哪一页、哪一样东西、开哪一档。
    enum Slot: Equatable {
        /// 24 开新店（值在 `AssistantPrefill.newShop`）。
        case newShop
        /// 32 改名（值在 `AssistantPrefill.renameShop`）。
        case rename(shopID: UUID)
        /// 30 合并：「并进这家」先选好（值在 `AssistantPrefill.mergeInto`；第四轮 W3 · 清单 A4）。
        case merge(sourceShopID: UUID)
        /// 28 加一条（值在 `AssistantPrefill.bill`；店的规范名放在这里，页上的草稿存的是名字）。
        case newBill(shopName: String?)
        /// 28 改一条：一进来就弹出那一张小弹层，里面预填好新值（只有 NAME / AMOUNT / NOTE 三张能预填；其余几样只开页）。
        case editBill(billID: UUID, edit: BillEdit?)
        /// 37 一张欠条：开哪一档（金额在 `AssistantPrefill.iouAmount`）。
        case iou(id: UUID, mode: IOUSheetMode)
        /// 48 报销到账：实收（`AssistantPrefill.claimAmount`）或直接摆「不报了」的确认。
        case claim(id: UUID, drop: Bool)
        /// 44 存 / 取（金额在 `AssistantPrefill.vaultAmount`）。
        case vault(goalID: UUID, withdraw: Bool)
        /// 46 新目标（值在 `AssistantPrefill.goal`）。
        case newGoal
        /// 45 记一笔进账（值在 `AssistantPrefill.incomeAdd`；第四轮 W11 · `propose_receipt.repeat_monthly`）。
        case incomeAdd
        /// 68 一件保修（nil = 新登记一件；值在 `AssistantPrefill.warranty`）；`delete` = 直接摆「删掉」的确认。
        case warranty(itemID: UUID?, delete: Bool)
    }

    /// 28 改一条：弹哪一张、里面填什么（只有一样）。
    struct BillEdit: Equatable {
        var sheet: BillLocalSheet
        var name: String?
        var amount: Double?
        var note: String?
    }

    /// 放下之后多久没人取就作废（秒；本单元定：跳页面是同步的，正常一帧之内取走，留这么长只为慢机器上的转场）。
    static let lifetime: TimeInterval = 60

    private(set) static var slot: Slot?
    private static var placedAt: Date?
    /// 这张条是哪一次交接放的（`AssistantPageHandoff.run` 放完条之后 `stamp` 上的记号；FX-B · R1-5）。
    private static var owner: UUID?
    /// 交接记号 → 那张条被目标页面取走的那一刻。只有取走过的、而且是取走之后记下的回执，才算那一次交接办成的（R1-5）。
    /// 记号每次交接新发一个（不用预览 id：每只预览存储的号都从 `p_81` 起，单测里会撞）。
    private static var takenAt: [UUID: Date] = [:]

    /// 放一张条（之前那张连同 C3 的值槽先清掉）。值由调用方紧接着放进 `AssistantPrefill`。`at` 只给单测（测过期）。
    static func put(_ slot: Slot, at: Date? = nil) {
        clear()
        self.slot = slot
        placedAt = at ?? StreetClock.now()
    }

    /// 给眼下这张条盖上交接记号（`AssistantPageHandoff.run` 在 `prefill` 之后调）。没有条（那一次没放）= nil。
    /// `reusing`：再点去处条、同一份预填重新放上时沿用那一次交接的记号（`AssistantPageHandoff.rearm`），新建类的监听认的还是它。
    static func stamp(reusing token: UUID? = nil) -> UUID? {
        guard slot != nil else { return nil }
        let token = token ?? UUID()
        owner = token
        return token
    }

    /// 带这个记号的条被目标页面取走的那一刻；没取走过 = nil（R1-5：没人取 ⇒ 那一页没开过 ⇒ 之后的回执不可能是这次办成的）。
    static func takenAt(_ token: UUID) -> Date? { takenAt[token] }

    /// 清掉条和 C3 名下的值槽（契约 §2.10 表里 C3 写的那几格）。
    static func clear() {
        slot = nil
        placedAt = nil
        owner = nil
        AssistantPrefill.newShop = nil
        AssistantPrefill.renameShop = nil
        AssistantPrefill.mergeInto = nil
        AssistantPrefill.bill = nil
        AssistantPrefill.iouAmount = nil
        AssistantPrefill.claimAmount = nil
        AssistantPrefill.vaultAmount = nil
        AssistantPrefill.incomeAdd = nil
        AssistantPrefill.goal = nil
        AssistantPrefill.warranty = nil
    }

    /// 条还在、没过期、`accept` 认它 → true（调用方取值后 `taken()`）。过期的顺手清掉；对不上的不动。
    private static func matches(_ accept: (Slot) -> Bool) -> Bool {
        guard let current = slot else { return false }
        if let at = placedAt, StreetClock.now().timeIntervalSince(at) > lifetime {
            clear()
            return false
        }
        return accept(current)
    }

    /// 目标页面取走了这张条：记下是哪一次交接、什么时候取的，再清掉（R1-5）。
    private static func taken() {
        if let owner { takenAt[owner] = StreetClock.now() }
        clear()
    }

    // MARK: - 各页取走的那一口

    /// 24 开新店（`NewShopPage.prepare`）。
    static func takeNewShop() -> AssistantPrefill.NewShop? {
        guard matches({ $0 == .newShop }) else { return nil }
        defer { taken() }
        return AssistantPrefill.newShop
    }

    /// 32 改名（`RenameSheet.prepare`）：输入框里先填好的新名字。
    static func takeRename(shopID: UUID) -> String? {
        guard matches({ $0 == .rename(shopID: shopID) }) else { return nil }
        defer { taken() }
        return AssistantPrefill.renameShop
    }

    /// 30 合并（`MergePage.initialTarget`）：「并进这家」先选的那一家店的 id。只认这家源店的合并页；取一次即清（第四轮 W3 · 清单 A4）。
    static func takeMerge(sourceShopID: UUID) -> UUID? {
        guard matches({ $0 == .merge(sourceShopID: sourceShopID) }) else { return nil }
        defer { taken() }
        return AssistantPrefill.mergeInto
    }

    /// 28 账单页要用的（`BillPage.init`）：新建态的草稿，或改一条要弹的那张小弹层。
    struct BillPagePrefill {
        var draft: BillDraft?
        var edit: BillEdit?
    }

    static func takeBill(billID: UUID, isNew: Bool) -> BillPagePrefill? {
        guard let current = slot, matches({ _ in true }) else { return nil }
        switch current {
        case .newBill(let shopName) where isNew:
            defer { taken() }
            guard let p = AssistantPrefill.bill else { return BillPagePrefill() }
            var d = BillDraft()
            if let name = p.name { d.name = name }
            d.amount = p.amount
            d.day = p.day
            d.shopName = shopName
            if let note = p.note { d.note = note }
            if let auto = p.auto { d.auto = auto }
            if let power = p.countsInPower { d.countsInPower = power }
            if let currency = p.currency { d.currency = currency }
            return BillPagePrefill(draft: d)
        case .editBill(let id, let edit) where id == billID && !isNew:
            taken()
            return BillPagePrefill(edit: edit)
        default:
            return nil
        }
    }

    /// 37 一张欠条（`IOUSheetBody.init`）：开哪一档、金额框里先填什么。
    static func takeIOU(id: UUID) -> (mode: IOUSheetMode, amount: Double?)? {
        guard let current = slot, matches({ _ in true }), case .iou(let target, let mode) = current, target == id else { return nil }
        defer { taken() }
        return (mode, AssistantPrefill.iouAmount)
    }

    /// 48 报销到账（`ClaimSheetBody.applyPreset`）：实收（nil = 全额那一档）或直接摆「不报了」。
    static func takeClaim(id: UUID) -> (drop: Bool, received: Double?)? {
        guard let current = slot, matches({ _ in true }), case .claim(let target, let drop) = current, target == id else { return nil }
        defer { taken() }
        return (drop, AssistantPrefill.claimAmount)
    }

    /// 44 存 / 取（`VaultSaveSheet` 的 onAppear）：金额框里先填的数。
    static func takeVault(goalID: UUID?, withdraw: Bool) -> Double? {
        guard let goalID, matches({ $0 == .vault(goalID: goalID, withdraw: withdraw) }) else { return nil }
        defer { taken() }
        return AssistantPrefill.vaultAmount
    }

    /// 46 新目标（`NewGoalSheet.setUp`）。
    static func takeGoal() -> AssistantPrefill.Goal? {
        guard matches({ $0 == .newGoal }) else { return nil }
        defer { taken() }
        return AssistantPrefill.goal
    }

    /// 45 记一笔进账（`IncomeAddSheet.setUp`；第四轮 W11）。
    static func takeIncomeAdd() -> AssistantPrefill.IncomeAdd? {
        guard matches({ $0 == .incomeAdd }) else { return nil }
        defer { taken() }
        return AssistantPrefill.incomeAdd
    }

    /// 68 一件保修（`WarrantySheetBody.init`）：草稿改成预填的样子；`delete` = 一进来就摆「删掉」的确认。
    static func takeWarranty(itemID: UUID?) -> (fields: AssistantPrefill.Warranty?, delete: Bool)? {
        guard let current = slot, matches({ _ in true }), case .warranty(let target, let delete) = current, target == itemID else { return nil }
        defer { taken() }
        return (AssistantPrefill.warranty, delete)
    }

    /// 把预填的几格盖到草稿上（只盖给了的格）。买的日子改了、保到没给：照页上「改买的日子」的规矩，亮着的芯片跟着挪。
    static func apply(_ p: AssistantPrefill.Warranty, to base: WarrantyDraft) -> WarrantyDraft {
        var d = base
        if let name = p.name { d.name = name }
        if let bought = p.boughtOn { d.setBought(bought) }
        if let until = p.until { d.until = until }
        if let price = p.price { d.price = STMoney.bare(price, digits: price == price.rounded() ? 0 : 2).replacingOccurrences(of: ",", with: "") }
        if let serial = p.serial { d.serial = serial }
        if let remind = p.remind { d.remind = remind }
        return d
    }
}

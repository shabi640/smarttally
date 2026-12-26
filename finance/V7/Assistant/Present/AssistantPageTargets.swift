//
//  AssistantPageTargets.swift
//  finance · v7 AI 接口批 · `show_page` 的 35 个目的地（单元 B1；规格 §4.3 的表，契约 docs/v7/ai/AI-CONTRACTS.md §2.8）
//
//  `AssistantPage` → 一个去处（频道 / 一页 / 一张弹层 / 新手引导），外加要带对象的那 9 个按名字或 id 找到库里那一行。
//  只读：这里只取数（`ShopNaming.resolve`、`*Engine` 的读函数），⛔ 不写库。
//  故意不开放的（规格 §4.3 末段）：合并页、删小票 / 删账单 / 关店的确认弹层、掌柜的确认弹层、深链的 close / mock —— 枚举里本来就没有它们。
//
//  页面压在哪个频道的栈上：一律压在掌柜频道（会话流就在那儿），用户按返回就回到聊天（规格 §4.1「用户按返回就回到聊天」）。
//  例外两个：四个频道本身（`go`），以及 25 另一条街（它长得像街区的根页，压在街区频道上，同深链 `paylog://…` 的落点）。
//

import Foundation
import SwiftData

/// 一个去处。
enum AssistantDestination: Hashable {
    /// 只换频道。
    case channel(STChannel)
    /// 切到这个频道，再 push 这一页。
    case route(STRoute, STChannel)
    /// 开一张弹层（盖在当前页上）。
    case sheet(STSheet)
    /// 新手引导从第一步开始（`router.startOnboarding(at: .start)`；只改内存里的引导步数，不动账）。
    case onboarding

    /// 去处条 / 「等着」那一行点了再去一次用的目标；新手引导没有对应的 `KeeperLinkTarget`（nil = 不留去处条）。
    var linkTarget: KeeperLinkTarget? {
        switch self {
        case .channel(let ch): return .channel(ch)
        case .route(let route, let ch): return .route(route, channel: ch)
        case .sheet(let sheet): return .sheet(sheet)
        case .onboarding: return nil
        }
    }
}

/// 解析好的目的地：去处 + 展示回执的 `title` + 展示日志里的 `id`（对象的短 id）。
struct AssistantPageTarget {
    var destination: AssistantDestination
    var title: String
    var objectID: String?
}

@MainActor
enum AssistantPageTargets {

    /// `page` + 入参 `id` / `currency` → 去处。缺 id / 币种回 `invalid`；对象找不到回 `not_found`（附 ≤ 3 个候选）；对上好几个回 `ambiguous`。
    static func resolve(_ page: AssistantPage, id rawID: String?, currency rawCurrency: String?,
                        ctx: AssistantToolContext) -> Result<AssistantPageTarget, AssistantToolError> {
        let lang = ctx.lang
        let id = rawID?.trimmingCharacters(in: .whitespacesAndNewlines)
        if page.needsID, (id ?? "").isEmpty {
            return .failure(AssistantToolError(.invalid, AssistantPresentCopy.needsID(page, lang)))
        }
        let text = id ?? ""
        func plain(_ dest: AssistantDestination) -> Result<AssistantPageTarget, AssistantToolError> {
            .success(AssistantPageTarget(destination: dest, title: AssistantPresentCopy.pageTitle(page, lang: lang)))
        }
        func found(_ pick: Result<AssistantNamedItem, AssistantToolError>,
                   _ make: (UUID) -> AssistantDestination) -> Result<AssistantPageTarget, AssistantToolError> {
            pick.map { item in
                AssistantPageTarget(destination: make(item.id),
                                    title: AssistantPresentCopy.pageTitle(page, object: item.title, lang: lang),
                                    objectID: AssistantShortID.short(item.id))
            }
        }
        switch page {
        case .street: return plain(.channel(.street))
        case .board: return plain(.channel(.board))
        case .ledger: return plain(.channel(.ledger))
        case .keeper: return plain(.channel(.keeper))
        case .settings: return plain(.route(.settings, .keeper))
        case .search: return plain(.route(.search(nil), .keeper))
        case .shops: return plain(.route(.shops, .keeper))
        case .newShop: return plain(.route(.newShop, .keeper))
        case .rules: return plain(.route(.rules, .keeper))
        case .bills: return plain(.route(.bills, .keeper))
        case .history: return plain(.route(.history, .keeper))
        case .taxbox: return plain(.route(.taxbox, .keeper))
        case .warranties: return plain(.route(.warranties, .keeper))
        case .items: return plain(.route(.items, .keeper))
        case .widgets: return plain(.route(.widgetsGallery(page: 0), .keeper))
        case .about: return plain(.route(.about, .keeper))
        case .bankIOUs: return plain(.route(.bank(.ious), .keeper))
        case .bankIncome: return plain(.route(.bank(.income), .keeper))
        case .bankVault: return plain(.route(.bank(.vault), .keeper))
        case .sheetPower: return plain(.sheet(.power))
        case .sheetBillingDay: return plain(.sheet(.period))
        case .sheetIncomeAdd: return plain(.sheet(.incomeAdd))
        case .sheetNewGoal: return plain(.sheet(.newGoal))
        case .sheetReorderShops: return plain(.sheet(.reorderShops))
        case .onboarding: return plain(.onboarding)
        case .streetCurrency:
            guard let raw = rawCurrency?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
                return .failure(AssistantToolError(.invalid, AssistantPresentCopy.needsCurrency(lang)))
            }
            guard let code = AssistantPageTargets.currencyCode(raw) else {
                return .failure(AssistantToolError(.invalid, AssistantPresentCopy.badCurrency(lang)))
            }
            return .success(AssistantPageTarget(destination: .route(.street(currency: code), .street),
                                                title: AssistantPresentCopy.pageTitle(page, object: code, lang: lang)))
        case .shop: return found(shop(text, ctx: ctx)) { .route(.shop($0), .keeper) }
        case .sheetLimit: return found(shop(text, ctx: ctx)) { .sheet(.limit(shopID: $0)) }
        case .rule: return found(rule(text, ctx: ctx)) { .route(.rule($0), .keeper) }
        case .bill: return found(bill(text, ctx: ctx)) { .route(.bill($0), .keeper) }
        case .sheetDueBill: return found(dueBill(text, ctx: ctx)) { .sheet(.dueBill($0)) }
        case .iou: return found(iou(text, claim: false, ctx: ctx)) { .route(.iou($0), .keeper) }
        case .claim: return found(iou(text, claim: true, ctx: ctx)) { .route(.claim($0), .keeper) }
        case .warranty: return found(warranty(text, ctx: ctx)) { .route(.warranty($0), .keeper) }
        case .sheetVaultSave: return found(goal(text, ctx: ctx)) { .sheet(.vaultSave(goalID: $0, withdraw: false)) }
        }
    }

    /// 三个字母的币种码 → 大写；别的写法 nil。
    static func currencyCode(_ raw: String) -> String? {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 3, code.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return code
    }

    // MARK: - 各类对象怎么找

    /// 店：先走 `ShopNaming.resolve`（中 / 英 / 规范名、带「铺」的叫法都认），再按短 id / 名字包含找（只认街上的店，钱庄不算一家店）。
    static func shop(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let lang = ctx.lang
        if let hit = ShopNaming.resolve(text, context: ctx.modelContext), ShopsEngine.isStreetShop(hit) {
            return .success(AssistantNamedItem(id: hit.id, names: [hit.name], title: ShopNaming.displayName(hit, lang: lang)))
        }
        let items = ShopsEngine.allShops(context: ctx.modelContext).filter(ShopsEngine.isStreetShop).map {
            AssistantNamedItem(id: $0.id, names: [$0.name, ShopNaming.displayName($0, lang: "zh-Hans"), ShopNaming.displayName($0, lang: "en")],
                               title: ShopNaming.displayName($0, lang: lang))
        }
        return AssistantNamedItem.pick(text, from: items, lang: lang)
    }

    /// 规则：按商家（同商家 = 归一化相等，`RulesEngine.rule(forMerchant:)`），再按短 id / 商家包含找。
    static func rule(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        if let hit = RulesEngine.rule(forMerchant: text, context: ctx.modelContext) {
            return .success(AssistantNamedItem(id: hit.id, names: [hit.merchantKeyword], title: hit.merchantKeyword))
        }
        let all = RulesEngine.rules(context: ctx.modelContext)
        let items = (all.mine + all.learned).map { AssistantNamedItem(id: $0.id, names: [$0.merchantKeyword], title: $0.merchantKeyword) }
        return AssistantNamedItem.pick(text, from: items, lang: ctx.lang)
    }

    /// 固定账单（含固定进账、含停掉的）：按商户名找。
    static func bill(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let items = BillsEngine.all(context: ctx.modelContext).map {
            AssistantNamedItem(id: $0.id, names: [$0.merchant], title: $0.merchant)
        }
        return AssistantNamedItem.pick(text, from: items, lang: ctx.lang)
    }

    /// 「打这张」弹层（50 屏：打小票 = 记今天、前进一期）只给**今天到日子的「先问我」账单**开（= 首页纸条 `BillsEngine.dueNotes`，
    /// 与 `propose_bill` 的「平常的卡」同一个判据，C3-NOTES）。名字 / id 对上的是没到日子的、自动的、停着的、固定进账 ⇒ `not_found`，
    /// message 说下一张是哪天（R2-L5：以前在全部账单里找，用户一按就提前打了一张）；要提前打走 `propose_bill`（卡上有橙线提醒）。
    static func dueBill(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let lang = ctx.lang
        let due = BillsEngine.dueNotes(context: ctx.modelContext, now: ctx.now).map(\.bill)
        let items = due.map { AssistantNamedItem(id: $0.id, names: [$0.merchant], title: $0.merchant) }
        let pick = AssistantNamedItem.pick(text, from: items, lang: lang)
        guard case .failure(let error) = pick, error.code == .notFound else { return pick }
        // 到期的里没有：在全部账单里还对得上，就说清它为什么开不了
        if case .success(let other) = bill(text, ctx: ctx),
           let b = BillsEngine.all(context: ctx.modelContext).first(where: { $0.id == other.id }) {
            let next = b.isActive ? StreetClock.dayKey(b.nextDueDate) : nil
            return .failure(AssistantToolError(.notFound, AssistantPresentCopy.billNotDue(b.merchant, next: next, lang), instead: AssistantToolName.proposeBill.rawValue))
        }
        return .failure(AssistantToolError(.notFound, AssistantPresentCopy.noDueBill(text, lang),
                                           candidates: AssistantNamedItem.candidates(Array(items.prefix(AssistantLimits.maxCandidates)), among: items)))
    }

    /// 欠条（借出 / 借入 / AA，`claim == false`）或报销（`claim == true`）：短 id，或「谁」/ 商户。
    /// 名字对上好几张时，只剩一张还挂着的就取它（「阿明那张」= 还没还清的那张）。
    static func iou(_ text: String, claim: Bool, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let rows = IOUEngine.allRows(context: ctx.modelContext).filter { ($0.kind == .claim) == claim }
        let items = rows.map { row in
            AssistantNamedItem(id: row.id, names: claim ? [row.merchant, row.who] : [row.who, row.merchant],
                               title: claim ? row.merchant : row.who, isOpen: row.remaining > 0)
        }
        // 欠条 / 报销的 id 就是小票的 id：候选的短 id 要在整本账里唯一（模型会拿它去 get_receipt / propose_iou）
        let ledger = ((try? ctx.modelContext.fetch(FetchDescriptor<Transaction>())) ?? []).map(\.id)
        return AssistantNamedItem.pick(text, from: items, universe: ledger, lang: ctx.lang)
    }

    /// 保修（在保的 + 过保归档的）：按物件名找。
    static func warranty(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let all = StickerEngine.warranties(context: ctx.modelContext) + StickerEngine.archivedWarranties(context: ctx.modelContext)
        let items = all.map { AssistantNamedItem(id: $0.id, names: [$0.name], title: $0.name, isOpen: $0.archivedAt == nil) }
        return AssistantNamedItem.pick(text, from: items, lang: ctx.lang)
    }

    /// 金库目标（在用的）：按名字找。
    static func goal(_ text: String, ctx: AssistantToolContext) -> Result<AssistantNamedItem, AssistantToolError> {
        let items = VaultEngine.goals(context: ctx.modelContext).map { AssistantNamedItem(id: $0.id, names: [$0.name], title: $0.name) }
        return AssistantNamedItem.pick(text, from: items, lang: ctx.lang)
    }
}

/// 一个能被名字或 id 指到的对象（店、规则、账单、欠条、保修、金库目标）。
struct AssistantNamedItem: Hashable {
    var id: UUID
    /// 能拿来对的名字（店的中英文名、欠条的「谁」和商户…）。
    var names: [String]
    /// 屏上 / 候选里印的名字。
    var title: String
    /// 还挂着 / 还在用（名字对上好几个时优先它）。
    var isOpen: Bool = true

    /// 候选 `{id, name}`：短 id 在这一类对象全部（`among`）+ `universe` 里唯一（`AssistantShortID.short(_:among:)`，多数 8 位，
    /// 撞号的加长）—— 模型拿它回来指认时不会 `ambiguous`（R2-L6：以前固定 8 位）。
    static func candidates(_ picked: [AssistantNamedItem], among items: [AssistantNamedItem], universe: [UUID] = []) -> [AssistantJSON] {
        let ids = AssistantShortID.short(picked.map(\.id), among: items.map(\.id) + universe)
        return picked.map { ["id": .string(ids[$0.id] ?? AssistantShortID.short($0.id)), "name": .string($0.title)] }
    }

    /// 按顺序试：完整 UUID → 短 id 前缀（≥ 8 位十六进制）→ 名字折叠后相等 → 名字包含。
    /// 每一步命中 1 个就取；好几个时只剩 1 个 `isOpen` 的取它，否则 `ambiguous`（≤ 3 个候选）；都没有 `not_found`。
    /// `universe`：候选的短 id 还要在这些 id 里唯一（欠条 / 报销 = 整本账的小票）。
    static func pick(_ raw: String, from items: [AssistantNamedItem], universe: [UUID] = [],
                     lang: String) -> Result<AssistantNamedItem, AssistantToolError> {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let uuid = UUID(uuidString: text) {
            if let hit = items.first(where: { $0.id == uuid }) { return .success(hit) }
            return .failure(AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, lang)))
        }
        let key = ShopNaming.foldKey(text)
        guard !key.isEmpty else { return .failure(AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, lang))) }
        let steps: [(AssistantNamedItem) -> Bool] = [
            { AssistantShortID.matches(text, $0.id) },
            { $0.names.contains { ShopNaming.foldKey($0) == key } },
            { $0.names.contains { ShopNaming.foldKey($0).contains(key) } },
        ]
        for step in steps {
            let hits = items.filter(step)
            if hits.count == 1 { return .success(hits[0]) }
            if hits.count > 1 {
                let open = hits.filter(\.isOpen)
                if open.count == 1 { return .success(open[0]) }
                let pool = open.isEmpty ? hits : open
                return .failure(AssistantToolError(.ambiguous, AssistantPresentCopy.ambiguous(text, pool.count, lang),
                                                   candidates: candidates(Array(pool.prefix(AssistantLimits.maxCandidates)), among: items, universe: universe)))
            }
        }
        return .failure(AssistantToolError(.notFound, AssistantPresentCopy.notFound(text, lang)))
    }
}

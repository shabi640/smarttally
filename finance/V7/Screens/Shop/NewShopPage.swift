//
//  NewShopPage.swift
//  finance · v7 U5 店 —— 24 开新店
//
//  screens.html 24-newshop：shophead（店招 SHOP · 开新店 + 右边 ✕）→ sk（店就是分类 …）→ fields（NAME 健身〔自己开的〕/ ICON 挑一个）
//   → icongrid（12 个，选中荧光黄）→ fields（LIMIT 可选 → 41 / PLACE 放在玩乐旁边〔拖着排〕/ GUESS 健身房、PureGym → 这家〔掌柜学〕）
//   → pnote（SHOPS · 现在的街：… 健身（新）… 钱庄）；底部 dock「开张 · 健身铺」。
//  去路（UI-SPEC §3.13）：「开张」→ 29；✕ → 29；LIMIT → 41；GUESS「掌柜学」→ 57。
//  写入只在「开张」：`ShopsEngine.create(name:iconName:limit:placeAfter:)`（可撤销、发 shopsChanged —— 街上的招牌跟着多一家），
//  GUESS 的每个商家词再各记一条你定的规则（`RulesEngine.set(userDefined: true)`，各自一条回执、各自能撤销）。
//  LIMIT / PLACE 在这一页里开 41 / 33 的弹层（`LimitSheet(purpose: .newShopLimit)` / `PickShopSheet(title:…)`），
//  店还没开，所以这两层只把选的数 / 店交回来，⛔ 不写库。
//

import SwiftUI
import SwiftData

struct NewShopPage: View {

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane

    /// 店招后面那句掌柜话距上 8：kit.css 1228 `.duo .dpane .shophead + .sk { margin-top: 8px }` + 题 140（矮屏档 / 字段收紧档也收到 8，G3）。
    /// 手机 12 = kit.css 234 `.sk { margin-top: 12px }`（= `STKeeperBubble` 自带的 `stDefaultMargin(top: 12)`，所以手机上覆盖成 12 和不覆盖一样）。
    static let tightBubbleTop: CGFloat = 8

    /// 折叠屏的格、矮屏档（SE）、字段收紧档 ⇒ 8；其余手机 12。
    static func bubbleTop(pane: STPaneMetrics) -> CGFloat {
        pane.kind != .phone || pane.compactHeight || pane.compactFields ? tightBubbleTop : 12
    }

    @State private var name = ""
    @State private var icon = STIcon.newShopGrid[0]
    @State private var limit: Double?
    @State private var placeAfter: UUID?
    @State private var guess = ""
    @State private var openShops: [ShopsPageModel.Row] = []
    @State private var showLimit = false
    @State private var showPlace = false
    @State private var error: String?
    @State private var prepared = false
    /// 页面还能不能往下滑（底钮底托要不要画上沿渐隐，`STDock(fades:)`）。
    @State private var scrollsDown = false

    private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ZStack(alignment: .bottom) {
            STPage(full: true) {
                head
                // 稿图开头还有一句「店就是分类。」，用户 2026-11-09 说太出戏，去掉（PLAN §7g）
                STKeeperBubble(L("起个名、挑个图标就开张。以后说「\(example) 40」我就带你去这家。",
                                 "Name it and pick an icon to open it. Say \"\(example) 40\" later and I'll bring you here."))
                    .stMargin(top: Self.bubbleTop(pane: pane))
                STFields {
                    STInputField(k: "NAME", text: $name, placeholder: L("起个名字", "Name it")) {
                        STSticker(L("自己开的", "YOURS"), lime: true)
                    }
                    STField(k: "ICON", v: nil, placeholder: L("挑一个，也可以以后换", "Pick one, change it later"))
                }
                STIconGrid(names: STIcon.newShopGrid, selected: icon) { icon = $0 }
                STFields {
                    Button { showLimit = true } label: {
                        STField(k: "LIMIT", v: limit.map { L("额度 \(ShopMoney.trimmed($0, ShopMoney.home)) / 月",
                                                            "Limit \(ShopMoney.trimmed($0, ShopMoney.home)) / month") },
                                placeholder: L("额度 · 可选 · 比如 60 / 月", "Limit · optional · e.g. 60 / month"))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(STPressStyle())
                    Button { showPlace = true } label: {
                        STField(k: "PLACE", v: placeText, placeholder: nil) { STTag(L("拖着排", "drag"), style: .ghost) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(STPressStyle())
                    STInputField(k: "GUESS", text: $guess, placeholder: L("商家，逗号隔开", "places, comma separated"),
                                 suffix: L("→ 这家", "→ here")) {
                        Button { router.push(.rules) } label: { STTag(L("掌柜学", "learns"), style: .ghost) }
                            .buttonStyle(STPressStyle())
                            .stTouchTarget()
                    }
                }
                if let message = error ?? nameProblem {
                    STNote(message, color: ST.Color.orange)
                }
                STPaperNote(small: L("SHOPS · 现在的街", "SHOPS · THE STREET NOW"),
                            text: STStripPart(streetPreview, bold: [newLabel]))
                // 底钮离底手机 30 / SE 16 / Duo 24（kit.css 225 / 1180）：让位跟着底钮离底走（`STDockBase.tail`）
                STDockTail()
            }
            .stScrollsDown($scrollsDown)
            STDock(fades: scrollsDown) {
                STButton(L("开张 · \(ShopCopy.pu(displayName))", "Open · \(displayName)"), icon: "store",
                         style: canOpen ? .lime : .dim, expand: true, fitting: []) { open() }
            }
            .ignoresSafeArea(.container, edges: .bottom)

            // Duo 上宿主要铺到条那一列（暗幕连条一起压暗），面板由 `STSheetHost` 自己让开条宽一次（契约 §4）。
            // D4 实测：导航栈里的页拿到的是窗口的真安全区（竖条那一边 84），宿主不横向忽略安全区的话框已经被让掉 84、面板再让 84 就多让一份；
            // 所以两个宿主都横向忽略 container 安全区（只横向、只 container：手机上高面板不会伸到状态栏底下）。手机竖屏横向安全区是 0，这一句不起作用。
            STSheetHost(isPresented: $showLimit) {
                LimitSheet(purpose: .newShopLimit(shopName: clean, current: limit),
                           onCommit: { limit = $0; showLimit = false },
                           onCancel: { showLimit = false })
            }
            .ignoresSafeArea(.container, edges: .horizontal)
            STSheetHost(isPresented: $showPlace) {
                PickShopSheet(title: L("放在哪家旁边？", "Next to which shop?"),
                              sub: L("开张后排在它后面 · 以后还能拖着排", "It opens right after it · drag to reorder any time"),
                              selected: placeAfter,
                              onPick: { placeAfter = $0; showPlace = false },
                              onCancel: { showPlace = false })
            }
            .ignoresSafeArea(.container, edges: .horizontal)
        }
        .task { prepare() }
        .onChange(of: name) { _, _ in error = nil }
        .onDisappear { ShopMockupState.newShopDraft = nil }
    }

    // MARK: - 头

    /// `.shophead`（kit.css 229 / 1176 / 1183）：店招（照着正在填的名字和图标画）+ 右边 ✕，由设计层 `STShopHead` 画
    /// （手机上 padding-top 60、两头对齐、gap 10，和原来手写的一样；Duo 上贴着条时 ✕ 搬到条上）。
    private var head: some View {
        STShopHead(closeLabel: L("不开了", "Close"), onClose: { router.pop() }) {
            STShopSign(icon: icon, name: displayName, small: L("SHOP · 开新店", "SHOP · NEW"))
        }
    }

    private var displayName: String { clean.isEmpty ? L("新店", "New shop") : clean }

    // MARK: - 掌柜那句话的例子：「以后说「健身房 40」」

    private var guessWords: [String] { Self.words(guess) }

    private var example: String { guessWords.first ?? (clean.isEmpty ? L("健身房", "gym") : clean) }

    /// GUESS 一栏拆成商家词：中英文逗号、顿号、分号、换行都算隔开；去空、去重（同一个商家只记一条）。
    static func words(_ raw: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",，、;；\n")
        var seen = Set<String>(), out: [String] = []
        for part in raw.components(separatedBy: separators) {
            let w = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let k = TransactionManager.normalizeMerchant(w)
            guard !k.isEmpty, !seen.contains(k) else { continue }
            seen.insert(k)
            out.append(w)
        }
        return out
    }

    // MARK: - PLACE 与「现在的街」

    private var placeText: String {
        guard let id = placeAfter, let row = openShops.first(where: { $0.id == id }) else {
            return L("放在街尾", "At the end")
        }
        return L("放在\(row.name)旁边", "Next to \(row.name)")
    }

    private var newLabel: String { L("\(displayName)（新）", "\(displayName) (new)") }

    /// 「咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 健身（新） · 房子 · 订阅 · 钱庄」
    private var streetPreview: String {
        var names = openShops.map(\.name)
        let index = placeAfter.flatMap { id in openShops.firstIndex(where: { $0.id == id }) }.map { $0 + 1 } ?? names.count
        names.insert(newLabel, at: min(index, names.count))
        names.append(L("钱庄", "Bank"))
        return names.joined(separator: " · ")
    }

    /// 默认放在哪：最后一家「不是固定账单、不是『其他』」的店后面（稿图：玩乐旁边 —— 房子 / 订阅是固定账单，「其他」垫底）。
    static func defaultPlace(_ rows: [ShopsPageModel.Row], shops: [TransactionCategory]) -> UUID? {
        let others = Set(shops.filter { $0.systemKey == "other" }.map(\.id))
        return rows.last(where: { !$0.isFixed && !others.contains($0.id) })?.id ?? rows.last?.id
    }

    // MARK: - 能不能开

    private var nameProblem: String? {
        guard !clean.isEmpty else { return nil }
        if ShopsEngine.isReservedName(clean) {
            return L("「钱庄」留给钱庄了，换个名字", "\"Bank\" belongs to the Bank, pick another name")
        }
        if let hit = ShopNaming.resolve(clean, context: context) {
            return hit.isClosed
                ? L("已经有一家「\(ShopCopy.name(hit))」了（关着）· 去店的管理里再开它就行",
                    "There's already a \"\(ShopCopy.name(hit))\" (closed) · reopen it in Shops")
                : L("街上已经有「\(ShopCopy.name(hit))」了 · 换个名字", "\"\(ShopCopy.name(hit))\" is already on the street · pick another name")
        }
        return nil
    }

    private var canOpen: Bool { !clean.isEmpty && nameProblem == nil }

    // MARK: - 取数 / 开张

    private func prepare() {
        guard !prepared else { return }
        prepared = true
        openShops = ShopsPageModel.load(context: context).open
        placeAfter = Self.defaultPlace(openShops, shops: ShopsEngine.openShops(context: context))
        if let d = ShopMockupState.newShopDraft {
            name = d.name; icon = d.icon; guess = d.guess
        }
        // AI 接口批 C3：掌柜带来的预填（`propose_shop(create)`，取走即清；只填格子，按「开张」才写）。
        if let p = AssistantPagePrefill.takeNewShop() { name = p.name; limit = p.limit }
    }

    private func open() {
        guard canOpen else { return }
        let anchor = placeAfter.flatMap { ShopsEngine.shop(id: $0, context: context) }
        do {
            let (shop, _) = try ShopsEngine.create(name: clean, iconName: icon, limit: limit, placeAfter: anchor, context: context)
            for w in guessWords {
                _ = try? RulesEngine.set(merchant: w, shop: shop, userDefined: true, moveHistory: false, context: context)
            }
            bridge.say(L("以后说「\(example) 40」我就带你去这家", "Say \"\(example) 40\" and I'll bring you here"))
            router.pop()
        } catch ShopsEngine.ShopError.duplicateName {
            error = L("街上已经有「\(clean)」了 · 换个名字", "\"\(clean)\" is already on the street · pick another name")
        } catch ShopsEngine.ShopError.reservedName {
            error = L("「钱庄」留给钱庄了，换个名字", "\"Bank\" belongs to the Bank, pick another name")
        } catch {
            self.error = LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
        }
    }
}

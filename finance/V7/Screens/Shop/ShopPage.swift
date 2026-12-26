//
//  ShopPage.swift
//  finance · v7 U5 店 —— 12 一家店 · 吃饭铺（没定额度）/ 13 一家店 · 咖啡铺（定了额度）
//
//  screens.html 12-shop-eat / BUDGET_PAGE（13）的组装顺序：
//   hdrBack(街区, '', more) → shopsign（margin-top −4）→ blk（SHOP · 本月 …）→ chips2（常去）→ list（额度开关行）
//   → sec(本月小票) → rc（最近 4 张 + SUBTOTAL · 还有 N 张）；底部 dock「进店付款」。
//  去路（UI-SPEC §3.13）：‹ → 来路（街区 / 店的管理 / 月结单）；⋯ → 29 店的管理；小票行 → 14；「进店付款」→ 06 / 07；额度那一行 → 41。
//  定了额度：黑块里多 20 格小条 + 「额度 £120 · 剩 £46.20 · 还有 6 天」；快见底格子变橙（同 `.pwr.low`）、
//  见底了那一截画成斜纹、右上标「见底了」（UI-SPEC §3.4：见底了招牌熄灭，不算失败，没有红字）。
//  「还有 N 张」：点小票的空白处（或「本月小票」右边的张数）展开全部、再点收起（稿图只画了收起的样子）。
//

import SwiftUI
import SwiftData

struct ShopPage: View {
    let shopID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Query private var shops: [TransactionCategory]
    @Query(sort: \ChangeRecord.at, order: .reverse) private var history: [ChangeRecord]

    @State private var model: ShopPageModel?
    @State private var loaded = false
    @State private var expanded = false

    init(shopID: UUID) { self.shopID = shopID }

    /// 小票折起来时露几张（稿图 12 / 13 都是 4 张）。
    static let collapsedCount = 4
    /// 页底给 dock 让出的高：dock 离屏幕底 30 + 钮高 54 − 系统底部安全区 34 + 和小票之间 12（稿图 12：锯齿底离 dock 顶约 12）。
    static let dockReserve: CGFloat = 62

    var body: some View {
        let token = ShopChangeToken(shops: shops, history: history)
        ZStack(alignment: .bottom) {
            STPage(full: true) {
                STBackHeader(back: ShopNav.backLabel(router: router, for: .shop(shopID), fallback: L("街区", "Street"),
                                                     context: context),
                             title: "", tool: "more",
                             onBack: { router.pop() }, onTool: { router.push(.shops) })
                if let m = model {
                    content(m)
                    Color.clear.frame(height: Self.dockReserve)
                } else if loaded {
                    STNote(L("找不到这家店了。", "This shop can't be found."))
                }
            }
            if let m = model {
                STDock { dockButton(m) }
                    .ignoresSafeArea(.container, edges: .bottom)
            }
        }
        .task(id: token) {
            model = ShopPageModel.load(shopID: shopID, context: context)
            loaded = true
        }
    }

    // MARK: - 内容

    @ViewBuilder private func content(_ m: ShopPageModel) -> some View {
        STShopSign(icon: m.icon, name: m.name,
                   small: L("SHOP · \(ShopCopy.pu(m.name))", "SHOP · \(m.name.uppercased())"))
            .stMargin(top: -4)
        block(m)
        if !m.regulars.isEmpty {
            STChips(items: m.regulars)
        }
        if !m.isClosed {
            STList { limitRow(m) }
        }
        receiptSection(m)
    }

    /// 黑块：本月多少、几次、平均一次；定了额度多一条 20 格。
    private func block(_ m: ShopPageModel) -> some View {
        let cur = m.currency
        let k = m.limit != nil ? L("SHOP · 本月 · 定了额度", "SHOP · THIS MONTH · LIMIT SET") : L("SHOP · 本月", "SHOP · THIS MONTH")
        let side: String
        if m.visits > 0 {
            let avg = ShopMoney.average(m.average ?? 0, cur)
            side = ShopCopy.visits(m.visits) + "\n" + L("平均一次 \(avg)", "avg \(avg) a visit")
        } else {
            side = L("本月还没来过", "not yet this month")
        }
        let caps = captions(m)
        return STBlackBlock(k: k, big: ShopMoney.trimmed(m.total, cur), side: side,
                            capL: caps.first.map { STStripPart($0) }, capR: caps.dropFirst().first.map { STStripPart($0) },
                            right: { rightTag(m) },
                            body: { limitBar(m) })
    }

    /// 黑块底下那一行（最多两段）：定了额度 ⇒「额度 £120 · 剩 £46.20 · 还有 6 天」+「上月同期 £68」（13）；
    /// 没定 ⇒「上月同期 £402」+「本月电力 剩 £318」（12；没设电力就只有前一段）。
    private func captions(_ m: ShopPageModel) -> [String] {
        let cur = m.currency
        var parts: [String] = []
        if let l = m.limit {
            let a = ShopMoney.trimmed(l.amount, cur)
            if l.state == .out {
                parts.append(L("额度 \(a) · 见底了 · 招牌熄灭", "Limit \(a) · ran out · sign dims"))
            } else {
                let left = ShopMoney.exact(l.left, cur)
                parts.append(L("额度 \(a) · 剩 \(left) · 还有 \(l.daysLeft) 天",
                               "Limit \(a) · \(left) left · \(l.daysLeft) day\(l.daysLeft == 1 ? "" : "s") to go"))
            }
        }
        if let last = m.lastSamePeriod {
            let t = ShopMoney.trimmed(last, cur)
            parts.append(m.naturalMonth ? L("上月同期 \(t)", "\(t) same time last month")
                                        : L("上期同期 \(t)", "\(t) same time last period"))
        }
        if m.limit == nil, let p = m.powerLeft {
            parts.append(p > 0 ? L("本月电力 剩 \(ShopMoney.whole(p, cur))", "Monthly power \(ShopMoney.whole(p, cur)) left")
                               : L("本月电力 用完了", "Monthly power used up"))
        }
        return parts
    }

    @ViewBuilder private func rightTag(_ m: ShopPageModel) -> some View {
        if m.isClosed {
            STTag(L("关了", "CLOSED"), style: .ghost)
        } else if let l = m.limit {
            switch l.state {
            case .out: STTag(L("见底了", "RAN OUT"), style: .paper)
            case .low: STTag(L("剩 \(ShopMoney.exact(l.left, m.currency))", "\(ShopMoney.exact(l.left, m.currency)) LEFT"), style: .orange)
            case .normal: STTag(L("剩 \(ShopMoney.exact(l.left, m.currency))", "\(ShopMoney.exact(l.left, m.currency)) LEFT"), style: .lime)
            }
        } else {
            STTag(L("没定额度", "NO LIMIT"), style: .ghost)
        }
    }

    /// 20 格小条（13 屏 `segs(8)`）；快见底橙格（`.pwr.low .segs i.on`）；见底了画斜纹（`.pwr.out` 的两色）。
    @ViewBuilder private func limitBar(_ m: ShopPageModel) -> some View {
        if let l = m.limit {
            if l.state == .out {
                let light = scheme == .light
                STStripes(a: light ? ST.Color.hex(0xF1EFE8) : ST.Color.hex(0x111111),
                          b: light ? ST.Color.pureWhite : ST.Color.hex(0x1B1B1F))
                    .frame(height: 14)
                    .frame(maxWidth: .infinity)
                    .stDefaultMargin(top: 10)
            } else {
                STSegments(on: l.segmentsOn, onColor: l.state == .low ? ST.Color.orange : nil)
            }
        }
    }

    /// 额度那一行：没定是关着的开关（开 = 去定），定了是开着的开关（点 = 去改 / 不要）—— 都只是打开 41，写入在 41 的确认之后。
    private func limitRow(_ m: ShopPageModel) -> some View {
        let open = { router.present(.limit(shopID: shopID)) }
        let isOn = Binding<Bool>(get: { m.limit != nil }, set: { _ in open() })
        if let l = m.limit {
            return STListRow(label: L("额度 \(ShopMoney.trimmed(l.amount, m.currency)) / 月",
                                      "Limit \(ShopMoney.trimmed(l.amount, m.currency)) / month"),
                             small: L("招牌上多一行「剩多少」· 见底了招牌变暗，不算失败 · 点一下改",
                                      "Adds a \"left\" line to the sign · sign dims when it runs out, not a failure · tap to change"),
                             toggle: isOn, onTap: open)
        }
        return STListRow(label: L("给这家店定个额度", "Set a limit for this shop"),
                         small: L("可选 · 定了招牌上多一行「剩多少」，不定也一样记",
                                  "Optional · adds a \"left\" line to the sign; logging is the same either way"),
                         toggle: isOn, onTap: open)
    }

    // MARK: - 本月小票

    @ViewBuilder private func receiptSection(_ m: ShopPageModel) -> some View {
        let all = m.receipts
        let canFold = all.count > Self.collapsedCount
        let shown = (expanded || !canFold) ? all : Array(all.prefix(Self.collapsedCount))
        let hidden = all.count - shown.count
        let toggle: (() -> Void)? = canFold ? { withAnimation(.easeOut(duration: 0.22)) { expanded.toggle() } } : nil
        let right = expanded && canFold ? L("\(ShopCopy.receipts(all.count)) · 收起", "\(ShopCopy.receipts(all.count)) · collapse")
                                        : ShopCopy.receipts(all.count)
        STSectionHeader(L("本月小票", "This month's receipts"), right: right, onTapRight: toggle)
        if all.isEmpty {
            STNote(L("这家店本月还没有小票，进店记一笔就有了。", "No receipts here this month yet. Pay in shop to add one."))
        } else {
            let subtotal = MoneyRounding.displaySum(shown.map(\.amount), times: 1, to: m.currency)
            let label = hidden > 0 ? L("SUBTOTAL · 还有 \(hidden) 张", "SUBTOTAL · \(hidden) more") : (canFold ? "TOTAL" : "SUBTOTAL")
            STReceipt(head: "RECEIPT · \(m.periodLabel)", headR: m.name,
                      rows: shown.map { row($0, shopName: m.name, currency: m.currency) },
                      total: (label, ShopMoney.exact(subtotal, m.currency)),
                      onTapRow: { r in if let id = UUID(uuidString: r.id) { router.push(.receipt(id)) } })
                .contentShape(Rectangle())
                .onTapGesture { toggle?() }
        }
    }

    private func row(_ r: ShopPageModel.Receipt, shopName: String, currency: String) -> STReceiptRowModel {
        let merchant = r.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = (r.note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return STReceiptRowModel(id: r.id.uuidString,
                                 tm: ShopCopy.monthDot(r.date),
                                 n: merchant.isEmpty ? shopName : merchant,
                                 s: note.isEmpty ? nil : note,
                                 amount: ShopMoney.number(r.amount, currency),
                                 kind: r.amount < 0 ? .income : .normal,
                                 tag: r.isLate ? L("补记", "LATE") : nil)
    }

    // MARK: - dock

    @ViewBuilder private func dockButton(_ m: ShopPageModel) -> some View {
        if m.isClosed {
            STButton(L("再开 · \(ShopCopy.pu(m.name))", "Reopen · \(m.name)"), icon: "store", style: .lime, expand: true) {
                guard let shop = ShopsEngine.shop(id: shopID, context: context) else { return }
                _ = try? ShopsEngine.reopen(shop, context: context)
            }
        } else {
            STButton(L("进店付款", "Pay in shop"), icon: "store", style: .lime, expand: true) {
                router.push(.shopPay(shopID: shopID, draft: nil))
            }
        }
    }
}

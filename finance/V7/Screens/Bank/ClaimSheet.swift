//
//  ClaimSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 48 报销到账（弹层，盖在 20 上；钱庄页托管，见 BankPage 文件头）
//
//  稿图 48：sheet({ title: '公司 · 报销 Uber £38.00', sub: '11.19 垫的 · 出差 · 提交 12 天了 · 当时从出行铺挪进了钱庄',
//    body: filters([全额到账 £38, 实收不一样(on)]) + amt2('£ GBP · 实收', 32) + rc({ lines: [到账 / 差的 £6 / 这张欠条] }),
//    btns: 取消 / 就收 £32, foot: '还没打款 · 催一下 · 不报了 · £38 全记回出行铺(橙)' })
//  · 简报写「两张 STChoiceCard」，稿图（screens.html 48 段与 png）是一排 `.filters` 芯片 —— 照稿图。
//  · 「提交 N 天了」现算：垫付那天到今天（报销标记的时刻不入库，48 没别的日子可用）。
//  · 就收 = `IOUEngine.claimPaid(received:)`：全额 → 结清 + 绿色小票；实收少 → 差额一张普通小票回原店（算垫付那天、进电力）。
//    打完 `.printed` 那张（实收 0 时是回店那张）。
//  · 「不报了」= 先摆后果单子、橙色钮 → `claimDropped`（整笔回店、可撤销）。「还没打款 · 催一下」= 欠条图分享（「公司 欠 我」）。
//

import SwiftUI
import SwiftData

struct ClaimSheet: View {
    let id: UUID
    var close: () -> Void

    @Environment(\.modelContext) private var context

    var body: some View {
        if let row = IOUEngine.row(id, context: context), row.kind == .claim {
            ClaimSheetBody(row: row, close: close)
        } else {
            BankGoneSheet(close: close)
        }
    }
}

private struct ClaimSheetBody: View {
    let row: IOURow
    var close: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var different = false
    @State private var received: BankAmountText
    @State private var showPad = true
    @State private var confirmDrop = false
    @State private var error: String?
    @State private var applied = false

    init(row: IOURow, close: @escaping () -> Void) {
        self.row = row
        self.close = close
        _received = State(initialValue: BankAmountText(currency: row.currency))
    }

    private var c: String { row.currency }
    private var shop: String { ShopNaming.displayName(canonical: row.shopName, lang: AppLanguage.current) }

    var body: some View {
        Group {
            if confirmDrop { dropSheet } else { mainSheet }
        }
        .onAppear(perform: applyPreset)
    }

    private var mainSheet: some View {
        STBottomSheet(title: BankCopy.claimTitle(row), sub: BankCopy.claimSub(row, shop: shop, now: StreetClock.now())) {
            STFilters(items: [.chip(L("全额到账 \(BankMoney.compact(row.original, c))", "Full amount \(BankMoney.compact(row.original, c))"), id: "full"),
                              .chip(L("实收不一样", "Different amount"), id: "diff")],
                      selected: [different ? "diff" : "full"]) { item in
                different = item.id == "diff"
                error = nil
            }
            if different {
                Button { showPad.toggle() } label: {
                    STAmountBox(currency: BankCopy.currencyLabel(c) + L(" · 实收", " · RECEIVED"), amount: received.display)
                }
                .buttonStyle(STPressStyle())
                .stMargin(top: 12)
                if showPad { STNumPad { received.apply($0) } }
            }
            STReceipt(lines: BankCopy.claimLines(claimed: row.original, received: receivedValue, currency: c,
                                                 shop: shop, paidOn: row.date))
            if let error { STNote(error, color: ST.Color.orange) }
            STButtonRow {
                STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true, action: close)
                STButton(confirmTitle, icon: "check", style: valid ? .lime : .dim, small: true, expand: true, action: pay)
            }
            BankFoot(items: [
                BankFootItem(title: L("还没打款 · 催一下", "Not paid yet · nudge"), action: nudge),
                BankFootItem(title: L("不报了 · \(BankMoney.compact(row.original, c)) 全记回\(shop)铺",
                                      "Drop the claim · \(BankMoney.compact(row.original, c)) all back to \(shop)"),
                             danger: true, action: { error = nil; confirmDrop = true }),
            ])
        }
    }

    private var dropSheet: some View {
        STBottomSheet(title: L("不报了？", "Drop the claim?"),
                      sub: "\(row.merchant) · \(BankMoney.exact(row.original, c)) · \(BankDates.md(row.date))") {
            STReceipt(lines: BankCopy.claimDropLines(row, shop: shop))
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true) { confirmDrop = false }
            STButton(L("不报了", "Drop it"), icon: "x", style: .orange, small: true, expand: true, action: drop)
        }
    }

    /// 实收：全额档 = nil（引擎按全额）；不一样档 = 打的数（空 = 0）。
    private var receivedValue: Double? { different ? (received.value ?? 0) : nil }

    private var valid: Bool {
        guard different else { return true }
        guard let v = received.value else { return false }
        return BankKit.minor(v, c) <= BankKit.minor(row.original, c)
    }

    private var confirmTitle: String {
        let v = different ? (received.value ?? 0) : row.original
        return L("就收 \(BankMoney.compact(v, c))", "Receive \(BankMoney.compact(v, c))")
    }

    // MARK: - 动作

    private func applyPreset() {
        guard !applied else { return }
        applied = true
        if let p = BankMockupPresets.takeClaim() {
            different = true
            received = BankAmountText(p.received, currency: c)
            showPad = false
        }
        // AI 接口批 C3：掌柜带来的预填（`propose_iou(claim_paid | claim_dropped)`，取走即清；按页上的钮才写）。
        if let p = AssistantPagePrefill.takeClaim(id: row.iouID) {
            if p.drop {
                confirmDrop = true
            } else if let v = p.received {
                different = true
                received = BankAmountText(value: v, currency: c)
                showPad = false
            }
        }
    }

    private func pay() {
        guard valid else { return }
        do {
            let record = try IOUEngine.claimPaid(row.iouID, received: receivedValue, context: context)
            close()
            if let receipt = record.entityIDs.first(where: { $0 != row.iouID }) {
                router.show(.printed(receiptID: receipt))
            }
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: row.original)
        }
    }

    private func drop() {
        do {
            try IOUEngine.claimDropped(row.iouID, context: context)
            close()
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }

    private func nudge() {
        let image = IOUEngine.nudgeImage(row.iouID, context: context)
        BankShare.present([image, BankCopy.nudgeText(row)])
    }
}

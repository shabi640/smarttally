//
//  PrintedReceiptOverlay.swift
//  finance · v7 屏幕组 U2（进店与小票）—— 08 付款 · 打小票 / 19 AA 的小票（覆盖层 `.printed(receiptID:)`）
//
//  screens.html 08-receipt / 19-aa-receipt：暗幕 + 出票口（STPrintedOverlay）+ 纸白小票（STReceipt）+ 纸屑 + 右上贴纸「+1 章」
//  + 两颗钮「撤销」「好」。小票上：
//  · 普通：一行（时刻 · 商家 · 店 · 备注 · 金额）/ PAID / 「已记」章 / 底下两行：本店本月几次多少钱 │ 今天第几张多少钱；
//    定了额度多「这家店额度 £120 · 剩 £46.20」，设了电力多「本月电力 剩 £286」（两样都有就并一行，同稿）；
//    带路学了规则多一行小字「以后「星巴克」→ 咖啡铺」；没写备注多一行「写一句再 +1 章」（可点，就地输入，章由 StampEngine 发）。
//  · AA：三段 —— 一共 / 我的那份（记进店 · 电力扣这个）/ 欠条 ×N〔钱庄〕（绿色 +）；底下「吃饭铺本月 +£24 │ 钱庄 · 别人欠我 +£72」
//    「谁还了去钱庄点一下 │ 催一下：分享一张欠条图」。
//  · 别人付的 AA（113，UI-SPEC §3.20）：两段 —— 我的那份〔我的那份〕/ 欠条 ×1〔钱庄〕〔我欠〕；底下「LOGGED · 钱还没出去 £24.00」
//    （不印 PAID，两行不相加）；两行小字；点欠条那一行进那张欠条（96），点第一行进这张小票（119）。字在 `OwedShareReceiptFace`。
//    这张的「撤销」撤完回到刚才那张进店页（稿图 §3.13：113「撤销」→ 97；08 / 19 照旧只收起）。
//  · 钱庄的行（进账 / 借还）：一行 + RECEIVED / PAID（钱进来的绿色 +）。
//  「+N 章」= 这张小票上现在还算数的章（stamp + noteStamp）；写了一句当场 +1（UI-SPEC §8「写了一句」）。
//  ⚠️ 稿图 08 印的是「+1 章」+「写一句再 +1 章」，而那张小票自己就带着备注「下午和同事」（夹具 seedAfterKeeperEntry 也发了两枚章）——
//     稿图自相矛盾，这里照数据印「+2 章」、不印「写一句再 +1 章」（写进 U2-NOTES ③）。
//  · 打印音 + 一下震动（E7 `PrintSound` / `Haptics`，音效开关关着不响）；当天第二张起 1.2 秒自动收起（UI-SPEC 08「状态」），
//    碰过它（点了写一句）就不收；稿图模式（夹具）不自动收、不出声。
//  · 「撤销」= 把这次付款退回去（`ReceiptWriter.undoPayment`：付款那条回执 + 顺手学的规则）；「好」= 收起。
//

import SwiftUI
import SwiftData

struct PrintedReceiptOverlay: View {
    let receiptID: UUID

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(\.stEnglish) private var en

    @State private var noteText = ""
    @State private var writingNote = false
    @State private var touched = false
    @State private var failed: String?
    @FocusState private var noteFocused: Bool

    var body: some View {
        if let tx = ReceiptRules.transaction(receiptID, context: context) {
            let model = PrintedReceiptModel(tx: tx, context: context)
            STPrintedOverlay(gain: model.gain) {
                receipt(model)
            } buttons: {
                STButton(ReceiptCopy.undo, icon: "undo", style: .paper, small: true, expand: true) { undo() }
                STButton(ReceiptCopy.ok, style: .lime, small: true, expand: true) { router.hideOverlay() }
            }
            .task(id: receiptID) { await arrive(tx: tx) }
        } else {
            Color.clear.onAppear { router.hideOverlay() }
        }
    }

    private func receipt(_ m: PrintedReceiptModel) -> some View {
        // 额度 / 电力、学了规则、AA 第二行都走 STReceipt 的 meta（STFlexRow：两段按 flex-shrink 折行，同稿图 .rc .meta）；
        // extra 里只放能点的「写一句再 +1 章」和出错那一句。
        STReceipt(head: m.head, headR: m.number, rows: m.rows, total: m.total, stamp: ReceiptCopy.logged,
                  meta: m.meta + m.extra, onTapRow: { tapRow($0, m) }) {
            EmptyView()
        } extra: {
            VStack(alignment: .leading, spacing: 0) {
                if let failed {
                    metaRow(failed, "")
                } else if m.offersNote {
                    noteLine(m)
                }
            }
        }
    }

    /// 113：点欠条那一行进那张欠条的弹层（96），点第一行进这张小票（119）。别的小票（08 / 19）点行照旧什么都不做。
    private func tapRow(_ row: STReceiptRowModel, _ m: PrintedReceiptModel) {
        guard let debt = m.owedDebtID else { return }
        touched = true
        router.hideOverlay()
        router.push(row.id == OwedShareReceiptFace.iouRowID ? .iou(debt) : .receipt(receiptID))
    }

    /// `.rc .meta`：mono 10 / 1.6，#555，左右两段。
    private func metaRow(_ left: String, _ right: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: left).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(verbatim: right).multilineTextAlignment(.trailing)
        }
        .stType(.mono(10, lh: 1.6))
        .foregroundStyle(ST.Color.hex(0x555555))
        .padding(.top, 4)
    }

    /// 「写一句再 +1 章」：点了就地输入（系统键盘），回车写进小票。
    @ViewBuilder private func noteLine(_ m: PrintedReceiptModel) -> some View {
        if writingNote {
            HStack(spacing: 8) {
                TextField(L("写一句", "Add a note"), text: $noteText)
                    .stType(.mono(11, lh: 1.6))
                    .foregroundStyle(ST.Color.black)
                    .tint(ST.Color.orange)
                    .focused($noteFocused)
                    .submitLabel(.done)
                    .onSubmit { saveNote() }
                Button { saveNote() } label: { STTag(L("写好", "Done"), style: .black) }
                    .buttonStyle(STPressStyle())
                    .stTouchTarget()
            }
            .padding(.top, 6)
            .task { try? await Task.sleep(for: .milliseconds(30)); noteFocused = true }
        } else {
            Button {
                touched = true
                writingNote = true
            } label: {
                metaRow(L("写一句再 +1 章", "Add a note for +1 stamp"), "").contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .stTouchTarget()
        }
    }

    private func saveNote() {
        guard let tx = ReceiptRules.transaction(receiptID, context: context) else { return }
        do {
            try ReceiptWriter.editNote(tx, to: noteText, context: context)
            writingNote = false
        } catch {
            failed = ReceiptCopy.paperJam
        }
    }

    private func undo() {
        do {
            try ReceiptWriter.undoPayment(receiptID: receiptID, context: context)
            router.hideOverlay()
            // 113「撤销」→ 回到刚才那张进店页（97 / 115，UI-SPEC §3.13），页上是记下去的那一份，改了再记。
            if let back = ShopPayModel.lastOwedPayment, back.receiptID == receiptID {
                ShopPayModel.lastOwedPayment = nil
                router.push(.shopPay(shopID: back.shopID, draft: back.draft))
            }
        } catch {
            failed = HistoryEngine.undoConflictLine(error) ?? ReceiptCopy.paperJam   // 撞车照实说为什么撤不了（FX-C）
        }
    }

    /// 出票：音 + 震动；当天第二张起 1.2 秒自动收起（刚付的才算；夹具 / 稿图模式不出声不收）。
    private func arrive(tx: Transaction) async {
        let fresh = ReceiptWriter.lastPayment?.receiptID == receiptID && !SharedModelContainer.shared.isMockupFixture
        guard fresh else { return }
        PrintSound.play()
        Haptics.stamp()
        let today = StreetEngine.todayReceipts(currency: tx.currencyCode, context: context)
        guard today.count >= 2 else { return }
        try? await Task.sleep(for: .milliseconds(1200))
        guard !Task.isCancelled, !touched, !writingNote, router.overlay == .printed(receiptID: receiptID) else { return }
        router.hideOverlay()
    }
}

// MARK: - 小票上印什么（纯读，从模型现算）

@MainActor
struct PrintedReceiptModel {
    var head: String
    var number: String
    var rows: [STReceiptRowModel]
    var total: (String, String)
    var meta: [(String, String)]
    var extra: [(String, String)]
    var offersNote: Bool
    var gain: String?
    /// 别人付的 AA（113 那张两段的）：那张欠条的 id；别的小票 = nil。
    var owedDebtID: UUID? = nil

    init(tx: Transaction, context: ModelContext, lang: String = AppLanguage.current) {
        let cur = ReceiptRules.code(tx.currencyCode)
        head = ReceiptFormat.receiptHead(tx.date)
        number = ReceiptFormat.receiptNo(ReceiptRules.receiptNumber(of: tx, context: context))
        let stamps = StampEngine.awards(sourceID: tx.id, kinds: AwardKind.stampKinds, context: context)
            .filter { $0.revokedAt == nil }.count
        gain = stamps > 0 ? L("+\(stamps) 章", "+\(stamps) \(stamps == 1 ? "stamp" : "stamps")", lang) : nil
        meta = []
        extra = []
        offersNote = false

        // 113：别人付的 AA / 只知道我的那份 —— 印两段（我的那份 + 欠条 ×1），不走 19 的三段（那三段按「我付的」算，
        // 套在这里会印出「AA 2 人」「别人欠我 +£0」这种假数；RULINGS F6-26 → F8-41）。
        if let share = IOUEngine.owedShare(of: tx, context: context) {
            let face = OwedShareReceiptFace(share: share, context: context, lang: lang)
            rows = face.rows
            total = face.total
            meta = [face.printedMeta[0]]
            extra = [face.printedMeta[1]]
            offersNote = TransactionManager.normalizedNote(tx.note) == nil
            owedDebtID = face.debtID
            return
        }

        let debts = ReceiptRules.splitDebts(of: tx, context: context)
        if tx.isAA, !debts.isEmpty, debts.allSatisfy({ $0.amount > 0 }), ReceiptRules.isShopReceipt(tx) {
            // 19：AA 三段。
            let all = [tx] + debts
            let total = ReceiptRules.sum(all.filter { $0.amount > 0 }, currency: cur)
            let owed = ReceiptRules.sum(debts.filter { $0.amount > 0 }, currency: cur)
            let people = debts.count + 1
            let power = PowerEngine.status(context: context)
            let inPower = ReceiptRules.countsInPower(tx, status: power)
            let shopLabel = ReceiptCopy.shopLabel(canonical: tx.category, lang: lang)
            let names = debts.map(\.merchant).joined(separator: " · ")
            let amounts = Set(debts.map { MoneyRounding.toMinorUnits(abs($0.amount), code: cur).rounded() })
            let each = amounts.count == 1 ? debts.first.map { ReceiptFormat.trimmed(abs($0.amount), cur) } : nil
            rows = [
                STReceiptRowModel(id: "aa-total", tm: ReceiptFormat.hm(tx.date), n: tx.merchant,
                                  s: ReceiptCopy.rowSub(shopCanonical: tx.category, note: Self.firstNotePart(tx.note),
                                                        extra: [L("AA \(people) 人", "split ×\(people)", lang)], lang: lang),
                                  amount: ReceiptFormat.plain(total, cur)),
                STReceiptRowModel(id: "aa-mine", tm: "", n: L("我的那份", "My share", lang),
                                  s: inPower ? L("记进\(shopLabel) · 电力扣这个", "to \(shopLabel) · this is what power takes", lang)
                                             : L("记进\(shopLabel)", "to \(shopLabel)", lang),
                                  amount: ReceiptFormat.plain(tx.amount, cur)),
                STReceiptRowModel(id: "aa-iou", tm: "", n: L("欠条 ×\(debts.count)", "IOU ×\(debts.count)", lang),
                                  s: each.map { L("\(names) · 每人 \($0)", "\(names) · \($0) each", lang) } ?? names,
                                  amount: ReceiptFormat.plain(owed, cur), kind: .income,
                                  tag: L("钱庄", "Bank", lang)),
            ]
            self.total = ("PAID", ReceiptFormat.exact(total, cur))
            let mine = ReceiptFormat.trimmed(tx.amount, cur)
            meta = [(L("\(shopLabel)本月 +\(mine)", "\(shopLabel) this month +\(mine)", lang),
                     L("钱庄 · 别人欠我 +\(ReceiptFormat.trimmed(owed, cur))", "Bank · owed to me +\(ReceiptFormat.trimmed(owed, cur))", lang))]
            extra = [(L("谁还了去钱庄点一下", "Paid back? Tap it in the Bank", lang),
                      L("催一下：分享一张欠条图", "Nudge: share an IOU card", lang))]
            offersNote = TransactionManager.normalizedNote(tx.note) == nil
            return
        }

        // 08：一张。
        let moneyIn = tx.amount < 0
        var tag: String?
        if tx.isLateEntry { tag = ReceiptCopy.lateTag }
        let big = ReceiptRules.isBig(tx, context: context)
        if big, tag == nil { tag = ReceiptCopy.bigTag }
        let shopCanonical = ReceiptRules.isShopReceipt(tx) || tx.isClaim ? tx.category : DefaultShops.bankCategoryName
        rows = [STReceiptRowModel(id: tx.id.uuidString, tm: ReceiptFormat.hm(tx.date), n: tx.merchant,
                                  s: ReceiptCopy.rowSub(shopCanonical: shopCanonical, note: tx.note, lang: lang),
                                  amount: ReceiptFormat.plain(tx.amount, cur),
                                  kind: moneyIn ? .income : (big ? .big : .normal), tag: tag)]
        total = (moneyIn ? "RECEIVED" : "PAID", (moneyIn ? "+" : "") + ReceiptFormat.exact(abs(tx.amount), cur))

        if ReceiptRules.isShopReceipt(tx) {
            let shop = ShopNaming.resolve(tx.category, context: context)
            let tile = StreetEngine.shops(currency: cur, context: context).first { ReceiptRules.sameShop($0.category.name, tx.category) }
            let shopLabel = ReceiptCopy.shopLabel(canonical: tx.category, lang: lang)
            let today = StreetEngine.today(currency: cur, context: context)
            let todayRows = StreetEngine.todayReceipts(currency: cur, context: context)
            let left: String
            if let tile {
                left = L("\(shopLabel)本月 \(ReceiptFormat.exact(tile.monthTotal, cur)) · \(tile.visits) 次",
                         "\(ReceiptCopy.shopName(canonical: tx.category, lang: lang)) this month \(ReceiptFormat.exact(tile.monthTotal, cur)) · \(ReceiptCopy.visits(tile.visits, lang: lang))", lang)
            } else {
                left = shopLabel
            }
            var right = ""
            if let index = todayRows.firstIndex(where: { $0.id == tx.id }) {
                right = L("今天第 \(index + 1) 张 · \(ReceiptFormat.exact(today.total, cur))",
                          "Today's no. \(index + 1) · \(ReceiptFormat.exact(today.total, cur))", lang)
            }
            meta = [(left, right)]

            var pair: [String] = []
            if let shop, let limit = PowerEngine.shopStatus(shopID: shop.id, context: context),
               ReceiptRules.code(limit.currencyCode) == cur {
                pair.append(L("这家店额度 \(ReceiptFormat.whole(limit.limit, cur)) · 剩 \(ReceiptFormat.exact(limit.left, cur))",
                              "Shop limit \(ReceiptFormat.whole(limit.limit, cur)) · \(ReceiptFormat.exact(limit.left, cur)) left", lang))
            }
            if let power = PowerEngine.status(context: context), ReceiptRules.countsInPower(tx, status: power) {
                pair.append(L("本月电力 剩 \(ReceiptFormat.whole(power.left, power.currencyCode))",
                              "Monthly power \(ReceiptFormat.whole(power.left, power.currencyCode)) left", lang))
            }
            if !pair.isEmpty { extra.append((pair[0], pair.count > 1 ? pair[1] : "")) }
            if let p = ReceiptWriter.lastPayment, p.receiptID == tx.id, let m = p.learnedMerchant, let s = p.learnedShop {
                extra.append((ReceiptCopy.learnedLine(merchant: m, shopCanonical: s, lang: lang), ""))
            }
            offersNote = TransactionManager.normalizedNote(tx.note) == nil
        } else {
            meta = [(ReceiptCopy.shopName(canonical: DefaultShops.bankCategoryName, lang: lang)
                        + (tx.kind == .income ? L(" · 进账", " · Income", lang) : L(" · 借还", " · IOUs", lang)),
                     L("不算花掉 · 不算电力", "not spending · not power", lang))]
            offersNote = false
        }
    }

    /// AA 那行的小字只取备注的第一段（「和同事 · 阿明 小周 Sam」→「和同事」，名字在欠条那一行）。
    static func firstNotePart(_ note: String?) -> String? {
        guard let n = TransactionManager.normalizedNote(note) else { return nil }
        return n.components(separatedBy: " · ").first
    }
}

extension ReceiptRules {
    /// AA 的欠条伴行（`splitSourceID` = 我那份、`loanOut`）。顺序：刚付的那次按写下的顺序（`ReceiptWriter.lastPayment`）；
    /// 别的按记账时刻、同一刻按 id（一次 AA 的几张欠条记账时刻相同；夹具的固定 id 就是写下的顺序：阿明 · 小周 · Sam）。
    @MainActor
    static func splitDebts(of tx: Transaction, context: ModelContext) -> [Transaction] {
        let source: UUID? = tx.id
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.splitSourceID == source }))) ?? []
        let debts = rows.filter { $0.kind == .loanOut }
        if let p = ReceiptWriter.lastPayment, p.receiptID == tx.id, !p.debtIDs.isEmpty {
            let order = Dictionary(uniqueKeysWithValues: p.debtIDs.enumerated().map { ($1, $0) })
            return debts.sorted { (order[$0.id] ?? Int.max) < (order[$1.id] ?? Int.max) }
        }
        return debts.sorted { a, b in
            a.createdAt != b.createdAt ? a.createdAt < b.createdAt : a.id.uuidString < b.id.uuidString
        }
    }
}

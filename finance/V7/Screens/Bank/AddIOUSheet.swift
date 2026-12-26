//
//  AddIOUSheet.swift
//  finance · v7 屏幕组 U8 钱庄 —— 20 右上「＋」手动记一张欠条（钱庄页托管的弹层；稿图没有这一张，照简报：谁 / 借出或借入 / 金额 / 为什么）
//
//  零件全是设计层的：STFilters（哪种）· STField 可输入版（WHO / WHY，系统键盘）· STAmountBox + STNumPad · STButtonRow。
//  写入 = `IOUEngine.addIOU`（借出 = loanOut 正数、借入 = loanOut 负数；记回执、可撤销）→ 打一张小票（`.printed`）。
//  UI-SPEC §3.13 那张表写「20 的 ＋ → 18」（AA）：这里「AA 一顿饭 ›」那一项就是去 18 的门（push 进店页、草稿带 AA）。
//

import SwiftUI
import SwiftData

struct AddIOUSheet: View {
    var close: () -> Void

    @Environment(AppRouter.self) private var router
    @Environment(\.modelContext) private var context
    @State private var direction: IOURow.Direction = .owedToMe
    @State private var who = ""
    @State private var why = ""
    @State private var amount = BankAmountText(currency: StreetSettings.homeCurrency)
    @State private var showPad = true
    @State private var error: String?

    private var c: String { amount.currency }

    var body: some View {
        STBottomSheet(title: L("记一张欠条", "New IOU"),
                      sub: L("借出去、借进来的钱 · 不算花掉、不算电力 · 打一张小票，+1 章",
                             "Money lent or borrowed · not spending, not power · prints a receipt, +1 stamp")) {
            STFilters(items: [.label(L("哪种", "Kind")),
                              .chip(L("借出", "Lent"), id: "lent"),
                              .chip(L("借入", "Borrowed"), id: "borrowed"),
                              .chip(L("AA 一顿饭 ›", "Split a meal ›"), id: "aa")],
                      selected: [direction == .owedToMe ? "lent" : "borrowed"], onSelect: pick)
            STFields {
                STField(k: "WHO", text: $who,
                        placeholder: direction == .owedToMe ? L("谁借走的", "who has it") : L("问谁借的", "who lent it")) { EmptyView() }
            }
            Button { BankKeyboard.dismiss(); showPad.toggle() } label: {
                STAmountBox(currency: BankCopy.currencyLabel(c), amount: amount.display)
            }
            .buttonStyle(STPressStyle())
            .stMargin(top: 12)
            if showPad { STNumPad { amount.apply($0) } }
            STFields {
                STField(k: "WHY", text: $why, placeholder: L("为什么 · 可不填", "what for · optional")) { EmptyView() }
            }
            if let error { STNote(error, color: ST.Color.orange) }
        } buttons: {
            STButton(L("取消", "Cancel"), style: .paper, small: true, expand: true, action: close)
            STButton(confirmTitle, icon: "check", style: valid ? .lime : .dim, small: true, expand: true, action: save)
        }
        .onBankKeyboardWillShow { showPad = false }
    }

    private var valid: Bool {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return false }
        return !who.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var confirmTitle: String {
        guard let v = amount.value, BankKit.minor(v, c) > 0 else { return L("记上", "Log") }
        return L("记上 \(BankMoney.compact(v, c))", "Log \(BankMoney.compact(v, c))")
    }

    private func pick(_ item: STFilterItem) {
        switch item.id {
        case "lent": direction = .owedToMe
        case "borrowed": direction = .iOwe
        case "aa":
            // 去 18 进店 · AA：一张空的 AA 草稿（两个人起，金额在进店页填）。
            let now = StreetClock.now()
            let draft = ReceiptDraft(currencyCode: c, date: now, source: ReceiptSource.manual,
                                     aa: AASplitDraft.even(total: 0, people: 2, currency: c))
            close()
            router.push(.shopPay(shopID: nil, draft: draft))
        default:
            break
        }
    }

    private func save() {
        guard valid, let v = amount.value else { return }
        let note = why.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let record = try IOUEngine.addIOU(direction, who: who.trimmingCharacters(in: .whitespacesAndNewlines),
                                              amount: v, currency: c, note: note.isEmpty ? nil : note, context: context)
            close()
            if let receipt = record.entityIDs.first { router.show(.printed(receiptID: receipt)) }
        } catch {
            self.error = BankErrors.text(error, currency: c, limit: nil)
        }
    }
}

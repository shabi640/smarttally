//
//  BillSheets.swift
//  finance · v7 屏幕组 U9（固定账单）—— 28 页自己开的几张弹层：NAME（32 同款）· AMOUNT（41 同款）· NOTE（39 同款）·
//  新建态的 DAY（35 同款；改一条的 DAY 走 U7 的 `.billDay`）
//
//  为什么是本页自己开、不走壳的 `STSheet`：契约 §3 的 `STSheet` 里没有账单的改名 / 金额 / 备注这三档（`.rename` 是店的、
//  `.limit` 是店的额度、`.note` 是小票的），新建态还没有 id、`.billDay(billID:)` 也接不上 —— ⛔ 不改 Shell，
//  就在 28 页上用设计层的 `STSheetHost`（暗幕 + 从底下滑上来 + 点暗幕关，和壳的弹层同一个件、同一个样子）自己托着。
//  要收编成 `STSheet` 档的话 NOTES ⑥ 给了语句。
//  每张都是一张 `STBottomSheet`：标题一行黑体、副标题一行等宽灰字、中间这件事、底下「取消」+ 确认（荧光黄）。
//  写入在确认之后（改一条 → `BillActions` → `BillsEngine.update`；新建态只改草稿，「加上」时一次落库）；
//  写不进去副标题下面一行橙字「出票口卡纸了，再来一次」。
//  键盘：契约 §2.2 kb 不做、用系统键盘；输入框借 U2 的 `ReceiptTextField`（点一下就地输入）；让键盘由设计层的
//  `STSheetHost` 管（D2；原来借 U2 的 `.receiptKeyboardLift` 垫高，K2 删了）。
//

import SwiftUI
import SwiftData

/// 28 页自己托着的弹层。`from` 只有新建页的进账档用（FROM 谁给的）。
enum BillLocalSheet: String, Hashable, Identifiable {
    case name, amount, note, day, from
    var id: Self { self }

    #if DEBUG
    /// 实拍用（只在 DEBUG）：`-v7U9Sheet <name|amount|note|day|from>` 让 28 一打开就开那一张（实拍脚本点不到屏幕；同 U3 的 `-v7U3Pick`）。
    static var launchSheet: BillLocalSheet? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-v7U9Sheet"), i + 1 < args.count else { return nil }
        return BillLocalSheet(rawValue: args[i + 1])
    }
    #else
    static var launchSheet: BillLocalSheet? { nil }
    #endif
}

// MARK: - NAME / NOTE：一行字（32 / 39 同款）

struct BillTextSheet: View {
    let title: String
    let sub: String
    /// 「NAME」/「NOTE」
    let key: String
    let placeholder: String
    /// 字段右边的灰标签（「打过 4 张」：提醒改的是谁，同 32 屏「9 次 · £42」）。
    var ghost: String?
    /// 「常写」（NOTE）。
    var suggestions: [String] = []
    /// 空的不能确认（NAME）。
    var required: Bool = false
    let onCancel: () -> Void
    let onConfirm: (String) throws -> Void

    @State private var text: String
    @State private var failed: String?

    init(title: String, sub: String, key: String, placeholder: String, ghost: String? = nil, suggestions: [String] = [],
         required: Bool = false, initial: String, onCancel: @escaping () -> Void, onConfirm: @escaping (String) throws -> Void) {
        self.title = title; self.sub = sub; self.key = key; self.placeholder = placeholder; self.ghost = ghost
        self.suggestions = suggestions; self.required = required; self.onCancel = onCancel; self.onConfirm = onConfirm
        _text = State(initialValue: initial)
    }

    var body: some View {
        let ok = !required || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        STBottomSheet(title: title, sub: sub) {
            if let failed { STNote(failed, color: ST.Color.orange) }
            STFields {
                // 一出来就弹系统键盘；稿图模式（夹具实拍）不弹 —— 共享模拟器第一次弹键盘会盖一层系统「滑动输入」引导（U2 实拍 39 撞到过）。
                ReceiptTextField(k: key, text: $text, placeholder: placeholder, ghost: ghost,
                                 autoFocus: !SharedModelContainer.shared.isMockupFixture, onCommit: confirm)
            }
            if !suggestions.isEmpty {
                STFilters(items: [.label(BillCopy.oftenLabel())] + suggestions.map { STFilterItem.chip($0) }) { item in
                    append(item.title)
                }
            }
        } buttons: {
            STButton(BillCopy.cancel(), style: .paper, small: true, expand: true, action: onCancel)
            STButton(BillCopy.done(), icon: ok ? "check" : nil, style: ok ? .lime : .dim, small: true, expand: true, action: confirm)
        }
    }

    /// 点「常写」：空的就填上，有字就接在后面（「房东 · 自动缴」），已经有了不重复。
    private func append(_ word: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { text = word } else if !t.contains(word) { text = t + " · " + word }
    }

    private func confirm() {
        guard !required || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        do {
            try onConfirm(text)
        } catch {
            failed = BillCopy.paperJam()
        }
    }
}

// MARK: - AMOUNT：每月金额（41 同款：大号金额 + 快捷数 + 数字键盘）

struct BillAmountSheet: View {
    let title: String
    let sub: String
    let currency: String
    var chips: [BillChip] = []
    let onCancel: () -> Void
    let onConfirm: (Double) throws -> Void

    @State private var input: AmountInput
    @State private var failed: String?

    init(title: String, sub: String, currency: String, chips: [BillChip] = [], initial: Double?,
         onCancel: @escaping () -> Void, onConfirm: @escaping (Double) throws -> Void) {
        self.title = title; self.sub = sub; self.currency = currency; self.chips = chips
        self.onCancel = onCancel; self.onConfirm = onConfirm
        _input = State(initialValue: AmountInput(currency: currency, prefill: initial))
    }

    var body: some View {
        let value = input.value ?? 0
        let selected = chips.selected(for: input.value, currency: currency)
        STBottomSheet(title: title, sub: sub) {
            if let failed { STNote(failed, color: ST.Color.orange) }
            STAmountBox(currency: BillCopy.perMonthBox(BillFormat.boxCurrency(currency)), amount: input.display)
            if !chips.isEmpty {
                STFilters(items: chips.map { STFilterItem.chip($0.label, id: $0.id) },
                          selected: selected.map { [$0.id] } ?? []) { item in
                    if let chip = chips.first(where: { $0.id == item.id }) { input.set(chip.value, currency: currency) }
                }
            }
            STNumPad { input.press($0) }
        } buttons: {
            STButton(BillCopy.cancel(), style: .paper, small: true, expand: true, action: onCancel)
            STButton(BillCopy.amountConfirm(BillFormat.compact(value, currency)), icon: input.isPositive ? "check" : nil,
                     style: input.isPositive ? .lime : .dim, small: true, expand: true, action: confirm)
        }
    }

    private func confirm() {
        guard let value = input.value, value > 0 else { return }
        do {
            try onConfirm(value)
        } catch {
            failed = BillCopy.paperJam()
        }
    }
}

// MARK: - DAY（新建态）：每月几号（35 同款）

struct BillDraftDaySheet: View {
    /// 进账档（新建页）：副标题换成「第一张从下一个那天起进」，其余（31 = 月底等）不变。
    let income: Bool
    let onCancel: () -> Void
    let onConfirm: (Int) -> Void

    @State private var day: Int?

    init(initial: Int?, income: Bool = false, onCancel: @escaping () -> Void, onConfirm: @escaping (Int) -> Void) {
        self.income = income; self.onCancel = onCancel; self.onConfirm = onConfirm
        _day = State(initialValue: initial)
    }

    var body: some View {
        STBottomSheet(title: BillCopy.daySheetTitle(), sub: income ? BillCopy.incomeDaySheetSub() : BillCopy.daySheetSub()) {
            // 31 = 每月最后一天（契约 §1.2：anchorDay 31 表示月底）⇒「31」与「月底」是同一个选择，两格一起亮。
            STDayGrid(selected: day, endOfMonth: day == 31) { choice in
                switch choice {
                case .day(let d): day = d
                case .endOfMonth: day = 31
                }
            }
            STNote(BillCopy.dayShortMonthNote())
        } buttons: {
            STButton(BillCopy.cancel(), style: .paper, small: true, expand: true, action: onCancel)
            STButton(BillCopy.dayConfirm(day), icon: day == nil ? nil : "check", style: day == nil ? .dim : .lime,
                     small: true, expand: true) {
                if let day { onConfirm(day) }
            }
        }
    }
}

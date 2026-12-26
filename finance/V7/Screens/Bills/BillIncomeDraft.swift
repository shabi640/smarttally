//
//  BillIncomeDraft.swift
//  finance · v7 屏幕组 U9（固定账单）—— 28「加一条」新建页的进账档（稿图 192–196，第六轮 R6A）
//
//  新建页店招下面一排两档开关「账单｜进账」（钱庄页三档同一个组件 `STStreetSwitcher`）：账单档 = 原来的新建页；
//  进账档 = 只设一条固定进账的日程、**现在不记账**（不写任何进账小票，第一张到日子才进）：
//  店招「IN · 加一条 / 钱庄」（不能点）→ 开关 → 来源一排（同 45）→ FROM / AMOUNT / DAY / NOTE 四格 → 「到日子自动进」→ 掌柜那一句
//  →（撞上「同来源、同一天、在跑的」那一条时）一行带去改那一条 →「取消」「加上」。没有 SHOP、没有「算进电力」。
//
//  类型深度纪律：真机栈只有 1 MB（模拟器 8 MB 测不出来）。进账档这一块做成这里一个具体类型的 struct，`BillPage` 只拿 form + bindings + 闭包，
//  不在它的 `content` 里再堆一大坨 `if`。`body` 是几个并列的顶层子视图（不外包 VStack）：页面的竖排是 `STPage` 里的 `STFlow`，
//  它读直接子视图上的 `.stDefaultMargin` / `.stMargin`，struct 的 body 是多个子视图时照样被一个个排（BankPage 里 STStreetSwitcher 也是这么嵌的）。
//

import SwiftUI
import SwiftData

// MARK: - 新建页的格子

/// 值列的裁切：只在改一条那页（`newPage == false`）裁，为了和原来的 `STField` 一模一样（`STField` 的值列 `.clipped()`）；
/// 新建页不裁：上一版新建页本来就没有这一道，加上之后英文 192 两个占位字（「e.g. Rent」「I'll guess」）里「g」的下伸部分最底下一行像素被切掉
/// （各 7 个像素），而稿图是不切的。做成一个 `ViewModifier`，分支在它自己的 `body` 里、不进 `BillNewField` 的类型，类型深度只多一层 `.modifier()`。
private struct BillFieldValueClip: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.clipped() } else { content }
    }
}

/// 固定账单 28 页（新建的两档 + 改一条）的一格：照 `STField` 只读那一种的样子，只有两处不一样 ——
/// ① 值那一行不 `.fixedSize()` + 裁切，改成 `.lineLimit(1)` + `.minimumScaleFactor(0.8)`：放不下就整行缩一点，不裁掉半截字
///    （`STField` 在英文 DAY 那一格把「20th monthly · first 12.20」裁成「…12.2」）；放得下的格子和 `STField` 画得一样；
/// ② 值和占位字的字号：新建页（`newPage`）中文 15、英文 14（稿图 kit.css `html[lang="en"] .billnew .fld .v { font-size: 14px }`，只管新建页），
///    改一条那页中英一律 15（和原来一样）。
/// 其余全部照 `STField`：键那一列（mono 9、中 .18em / 英 .12em、ink2、宽 56）、间距 10、值列 `frame(minWidth: 0, maxWidth: .infinity)` +（改一条那页）`.clipped()`（新建页不裁，见 `BillFieldValueClip`）、
/// 值 bold / 占位 medium + ink3、内边距（竖 9 横 14）、最小高 44、底色与 2pt 边（含「在弹层里」那两种）、右边灰标签（没有标签 = 不画，SHOP 那格不可点）。
/// `STField` 的 `tag2` / `cursor` / 可输入版这几个口子 28 页不用，这里不画。设计层组件只用不改，所以这里自己画。
struct BillNewField: View {
    let k: String
    let v: String?
    let placeholder: String
    var tag: String?
    /// 新建页（两档）= true；改一条那页 = false。只决定英文的字号。
    let newPage: Bool

    @Environment(\.stEnglish) private var en
    @Environment(\.stInSheet) private var inSheet
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stTight) private var tight

    /// 值 / 占位字的字号：新建页中文 15、英文 14；改一条那页中英都是 15。
    static func valueSize(english: Bool, newPage: Bool) -> CGFloat { english && newPage ? 14 : 15 }

    var body: some View {
        let light = scheme == .light
        let bg: Color = inSheet ? (light ? ST.Color.pureWhite : ST.Color.panel2) : (light ? ST.Color.pureWhite : ST.Color.panel)
        let border: Color = inSheet ? (light ? ST.Color.black : ST.Color.line) : (light ? ST.Color.hex(0xD6D4CC) : ST.Color.line)
        let empty = (v ?? "").isEmpty
        let size = Self.valueSize(english: en, newPage: newPage)
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: k)
                .stType(.mono(9, lh: 1.3, em: en ? 0.12 : 0.18))
                .foregroundStyle(ST.Color.ink2)
                .frame(width: 56, alignment: .leading)
            value(empty ? placeholder : (v ?? ""), type: STType.sans(empty ? .medium : .bold, size, lh: 1.3),
                  color: empty ? ST.Color.ink3 : ST.Color.ink)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .modifier(BillFieldValueClip(on: !newPage))
            if let tag { STTag(tag, style: .ghost) }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .frame(maxWidth: .infinity)
        .background(bg)
        .stBorder(2, border)
    }

    /// 值那一行：`\.stTight` 之外 = 原来那一个（一行、放不下缩到 0.8）；320 上放不下折两行（题 619 A · T5）。
    @ViewBuilder private func value(_ text: String, type: STType, color: Color) -> some View {
        if tight {
            BillFieldValueFold(text: text, type: type)
                .foregroundStyle(color)
        } else {
            Text(verbatim: text)
                .stType(type)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// 320 上固定账单那一格的值：原字号一行放得下 = 一行；放不下原字号折两行（「 · 」后，没有就在空格处；还宽缩到 0.8）。没处可折 = 一行缩到 0.8（原样）。
private struct BillFieldValueFold: View {
    let text: String
    let type: STType

    var body: some View {
        if let lines = STButtonWrap.split(text, width: { STMeasure.width($0, type) }) {
            ViewThatFits(in: .horizontal) {
                Text(verbatim: text).stType(type).lineLimit(1).fixedSize()
                Text(verbatim: lines.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: "\n"))
                    .stType(type)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: text))
            }
        } else {
            Text(verbatim: text).stType(type).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}

// MARK: - 两档开关

/// 店招下面那排「账单 · 每月付的｜进账 · 每月进的」。新建页的两档都用它（账单档在 `BillPage.content`，进账档在下面那个 section）。
struct BillNewModeSwitch: View {
    @Binding var mode: BillNewMode

    var body: some View {
        STStreetSwitcher(items: [STStreetItem(BillCopy.modeBill(), id: BillNewMode.bill.rawValue),
                                 STStreetItem(BillCopy.modeIncome(), id: BillNewMode.income.rawValue)],
                         selected: mode.rawValue) { item in
            if let m = BillNewMode(rawValue: item.id) { mode = m }
        }
    }
}

// MARK: - 进账档的整页（店招以下）

struct BillIncomeDraftSection: View {
    let form: BillIncomeForm
    @Binding var mode: BillNewMode
    @Binding var auto: Bool
    /// 写不进去的卡纸句（压过掌柜那一句，同账单档）。
    let failed: String?
    let onSource: (IncomeSource) -> Void
    /// 点格子开本页的小弹层（FROM / AMOUNT / DAY / NOTE）。
    let onField: (BillLocalSheet) -> Void
    /// 撞上了：点那一行去改那一条。
    let onDuplicate: (UUID) -> Void
    let onCancel: () -> Void
    let onAdd: () -> Void

    var body: some View {
        sign
        BillNewModeSwitch(mode: $mode)
        STFilters(items: sourceItems, selected: [form.source.rawValue]) { item in
            if let s = IncomeSource(rawValue: item.id) { onSource(s) }
        }
        STFields {
            field("FROM", form.from, BillCopy.incomeFromPlaceholder(), tag: BillCopy.editTag()) { onField(.from) }
            field("AMOUNT", form.amount, BillCopy.amountPlaceholder(), tag: BillCopy.editTag()) { onField(.amount) }
            field("DAY", form.day, BillCopy.dayPlaceholder(), tag: BillCopy.dayTag()) { onField(.day) }
            field("NOTE", form.note, BillCopy.notePlaceholder(), tag: BillCopy.editTag()) { onField(.note) }
        }
        STList {
            STListRow(label: BillCopy.incomeAutoLabel(), small: BillCopy.incomeAutoSmall(), toggle: $auto)
        }
        STKeeperBubble(text: failed.map { STStripPart($0) } ?? form.bubble)
        duplicateRow
        STButtonRow {
            STButton(BillCopy.cancel(), style: .paper, small: true, expand: true, action: onCancel)
            STButton(BillCopy.add(), icon: form.canAdd ? "check" : nil, style: form.canAdd ? .lime : .dim,
                     small: true, expand: true) { if form.canAdd { onAdd() } }
        }
        Color.clear.frame(height: 24)
    }

    /// 店招换成钱庄（稿里 `shopsign('bank', 'IN · 加一条')`，margin-top −4）；进账都进钱庄，不给换店 ⇒ 不能点。
    private var sign: some View {
        HStack(spacing: 0) {
            Button {} label: {
                STShopSign(icon: form.signIcon, name: form.signName, small: form.signSmall)
            }
            .buttonStyle(STPressStyle())
            .disabled(true)
            Spacer(minLength: 0)
        }
        .stMargin(top: -4)
    }

    /// 「来源」前缀 + 工资 / 转账 / 利息 / 卖东西 / 其他（同 45）。
    private var sourceItems: [STFilterItem] {
        [STFilterItem.label(BillCopy.incomeFromLabel())]
            + IncomeSource.allCases.map { STFilterItem.chip(BankCopy.sourceTitle($0), id: $0.rawValue) }
    }

    /// 撞上的那一条（稿里 `.list.golist`，margin-top 10）；不给 value / toggle 的行自己画右边的 ›。
    @ViewBuilder private var duplicateRow: some View {
        if let dup = form.duplicate {
            STList {
                STListRow(label: dup.label, small: dup.small, onTap: { onDuplicate(dup.id) })
            }
            .stMargin(top: 10)
        }
    }

    /// 一个字段：整格可点，右边灰标签（同 `BillPage.field`；格子用 `BillNewField`，见那边的说明）。
    private func field(_ k: String, _ v: String?, _ placeholder: String, tag: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            BillNewField(k: k, v: v, placeholder: placeholder, tag: tag, newPage: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
    }
}

// MARK: - 进账档的小弹层

/// 进账档的四张小弹层（`BillPage.sheet` 按档分过来）：FROM · AMOUNT（只收主币种）· DAY · NOTE（和账单档同一张）。
struct BillIncomeSheet: View {
    let sheet: BillLocalSheet
    @Binding var draft: IncomeDraft
    let onClose: () -> Void

    @Environment(\.modelContext) private var context

    var body: some View {
        switch sheet {
        case .from:
            BillTextSheet(title: BillCopy.fromSheetTitle(), sub: BillCopy.fromSheetSub(), key: "FROM",
                          placeholder: BillCopy.incomeFromPlaceholder(), required: false, initial: draft.from,
                          onCancel: onClose) { text in
                draft.from = text
                onClose()
            }
        case .amount:
            BillAmountSheet(title: BillCopy.amountSheetTitle(name: nil), sub: BillCopy.incomeAmountSheetSub(),
                            currency: BillFormat.code(draft.currency), chips: [], initial: draft.amount,
                            onCancel: onClose) { value in
                draft.amount = value
                onClose()
            }
        case .day:
            BillDraftDaySheet(initial: draft.day, income: true, onCancel: onClose) { day in
                draft.day = day
                onClose()
            }
        case .note:
            BillTextSheet(title: BillCopy.noteSheetTitle(name: nil), sub: BillCopy.noteSheetSub(), key: "NOTE",
                          placeholder: BillCopy.notePlaceholder(), suggestions: BillsModel.noteSuggestions(context: context),
                          initial: draft.note, onCancel: onClose) { text in
                draft.note = text
                onClose()
            }
        case .name:
            EmptyView()   // 进账档没有 NAME 这一格
        }
    }
}

//
//  ReceiptControls.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  这一组几屏共用的小件（都由设计层组件拼，⛔ 不另画一套）：
//  · `ReceiptTextField`：STField 的「点一下就地输入」版 —— 平常照稿画（占位字 --ink-3 / 500），点了换成 TextField + 系统键盘
//    （契约 §2.2：kb 不做，用系统键盘；稿里的键盘是示意）；
//  · `TimePickPanel`：40 改时间的身子（最近七天 + 时 / 分两列 + 更早 · 选个日期 + 快捷 · 刚才 / 昨晚），
//    06 进店页的 TIME 一行就地展开用同一个；
//  弹层让键盘在设计层的 `STSheetHost`（D2）；原来这里的 `KeyboardInset` / `.receiptKeyboardLift` K2 清掉了
//  （垫高早已是无操作；`KeyboardInset` 只剩 U11 的引导气泡在用，搬到 `Onboarding/OnboardingKeyboardInset.swift`）。
//

import SwiftUI

// MARK: - 就地输入的字段

struct ReceiptTextField: View {
    let k: String
    @Binding var text: String
    var placeholder: String
    /// 第三列的荧光黄贴纸（「掌柜填的」）；输入中不显示。
    var tag: String? = nil
    /// 第三列的灰标签（「+1 章 · 已盖」「报税备注 · 可不写」）。
    var ghost: String? = nil
    /// 320（`\.stTight`）上带灰标签时键和标签一行、输入框另起一行占满（题 619 A · T4）；39 改备注、64 贴纸、鞋盒的报税备注三处打开。
    var stacksGhost: Bool = false
    var tight: Bool = false
    /// 一出现就进入输入（39 改备注）。
    var autoFocus: Bool = false
    var onCommit: () -> Void = {}

    @State private var editing = false
    @FocusState private var focused: Bool
    @Environment(\.stTight) private var narrowest

    /// 两行的排法：点开前后、打字前后一直是它（不按字放不放得下判，免得打到一半换排法）。
    private var stacked: Bool { stacksGhost && narrowest && ghost != nil }

    var body: some View {
        Group {
            if editing {
                input
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { focused = false; onCommit() }
                    .task {
                        // 换上 TextField 之后的下一拍再要焦点（同一拍里它还不在树上）。
                        try? await Task.sleep(for: .milliseconds(30))
                        focused = true
                    }
            } else {
                Button { editing = true } label: {
                    resting
                        .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
            }
        }
        .onChange(of: focused) { _, now in
            if !now { editing = false }
        }
        .onAppear { if autoFocus { editing = true } }
    }

    /// 正在输入的样子。
    @ViewBuilder private var input: some View {
        if stacked {
            STStackedField(k: k, text: $text, placeholder: placeholder, tight: tight) { trailing(editing: true) }
        } else {
            STField(k: k, text: $text, placeholder: placeholder, tight: tight) { trailing(editing: true) }
        }
    }

    /// 没点开的样子。
    @ViewBuilder private var resting: some View {
        if stacked {
            STStackedField(k: k, v: text, placeholder: placeholder, tight: tight) { trailing(editing: false) }
        } else {
            STField(k: k, v: text, placeholder: placeholder, tight: tight) { trailing(editing: false) }
        }
    }

    @ViewBuilder private func trailing(editing: Bool) -> some View {
        if let ghost {
            STTag(ghost, style: .ghost)
        } else if let tag, !editing {
            STSticker(tag, lime: true)
        }
    }
}

// MARK: - 改时间的身子（40 / 06 就地）

struct TimePickPanel: View {
    @Binding var date: Date
    var now: Date

    @State private var showCalendar = false

    var body: some View {
        let days = TimeSheetDays.lastSeven(endingAt: now)
        let selectedDay = days.first { StreetClock.calendar.isDate($0.date, inSameDayAs: date) }?.strip.id
        // STFlow（不是 VStack）：几个零件自带的外边距（.datestrip 12 / .tp 12 / .filters 10）要照 CSS 折叠才和稿图一样。
        STFlow {
            STDateStrip(days: days.map(\.strip), selected: selectedDay) { picked in
                guard let day = days.first(where: { $0.strip.id == picked.id }) else { return }
                date = TimeSheetDays.combine(day: day.date, hour: hour, minute: minute)
            }
            STTimePicker(hour: hourBinding, minute: minuteBinding)
            STFilters(items: [.label(L("更早", "Earlier")), .chip(L("选个日期", "pick a date"), id: "pick"),
                              .label(L("快捷", "Quick")), .chip(L("刚才", "just now"), id: "now"),
                              .chip(L("昨晚", "last night"), id: "night")],
                      selected: showCalendar ? ["pick"] : []) { item in
                switch item.id {
                case "pick": showCalendar.toggle()
                case "now": date = TimeSheetDays.justNow(now)
                case "night": date = TimeSheetDays.lastNight(now)
                default: break
                }
            }
            if showCalendar {
                DatePicker("", selection: dayBinding, in: ...now, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .tint(ST.Color.limeText)
                    .stDefaultMargin(top: 8)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var hour: Int { StreetClock.calendar.component(.hour, from: date) }
    private var minute: Int { StreetClock.calendar.component(.minute, from: date) }

    private var hourBinding: Binding<Int> {
        Binding(get: { hour }, set: { date = TimeSheetDays.combine(day: date, hour: $0, minute: minute) })
    }

    private var minuteBinding: Binding<Int> {
        Binding(get: { minute }, set: { date = TimeSheetDays.combine(day: date, hour: hour, minute: $0) })
    }

    /// 日历只换日子，时分留着。
    private var dayBinding: Binding<Date> {
        Binding(get: { date }, set: { date = TimeSheetDays.combine(day: $0, hour: hour, minute: minute) })
    }
}

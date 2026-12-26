//
//  SubscriptionNoteViews.swift
//  finance · v7 第三轮 · 单元 S2b —— 订阅散在别的页上的三处视图
//
//  · `SubscriptionStreetNote`：街上的纸条（稿图 108；和「到日子了」同一种 `STPaperNote`）。挂在 `StreetHome` 今天块下面、街的上面。
//  · `SubscriptionLapseNote`：到期后掌柜页上那张纸条（稿图 110 / 129 / 130，kit.css `.pnote.lapse`：字和钮上下排、钮纸白靠左、右上一颗叉）。
//  · `SubscriptionNoticePage`：快到日子的那条通知长什么样（稿图 109）。照 71 那一屏的做法（用户 11-09：不要假锁屏）——
//    只摆通知本体，没有锁屏的钟、日期、手电筒。路由 `STRoute.subscription(.notice)`。
//  三处都只读 `SubscriptionCenter`（环境里那一份），字在 `SubscriptionNotes.swift`。
//

import SwiftUI

// MARK: - 108 街上的纸条

/// 到提醒的钟点（那一天往前 3 天的 10:00）起挂着，那一天到了、或者状态变了（取消了 / 续上了）就收起来（`SubscriptionReminder.isShowing`）。
/// 没有该挂的时候什么都不画（`STFlow` 里不占位）。
struct SubscriptionStreetNote: View {
    /// false = 这条街不挂（别的币种的街）。做成参数，调用方不用在自己的 body 里多写一个 `if`（类型深度纪律）。
    var enabled = true

    @Environment(AppRouter.self) private var router
    @Environment(SubscriptionCenter.self) private var subscription
    @Environment(\.stEnglish) private var en

    var body: some View {
        let now = StreetClock.now()
        if enabled, let reminder = subscription.snapshot.reminder, reminder.isShowing(now: now) {
            let copy = SubscriptionReminderCopy.make(reminder, now: now, lang: en ? "en" : "zh-Hans")
            STPaperNote(small: copy.noteSmall, text: STStripPart(copy.noteText, bold: copy.noteBold), button: copy.noteButton) {
                SubscriptionNav.openManage(router)
            }
        }
    }
}

// MARK: - 到期后掌柜页上的纸条（110 / 129 / 130）

/// 每次到期出一次；叉掉（`dismissLapseNote`）之后这一次不再出，重新订、再到期是新的一次（判断在 `SubscriptionCenter`）。
struct SubscriptionLapseNote: View {
    @Environment(AppRouter.self) private var router
    @Environment(SubscriptionCenter.self) private var subscription
    @Environment(\.stEnglish) private var en

    var body: some View {
        if let lapse = subscription.lapseNote {
            let copy = SubscriptionLapseCopy.make(lapse, refundedCharge: subscription.snapshot.charges.first(where: \.refunded)?.date,
                                                  feeReceiptUndone: subscription.prefs.ledgerFeeOn, lang: en ? "en" : "zh-Hans")
            SubscriptionLapseCard(copy: copy, onButton: { tap(copy.destination) }, onDismiss: { subscription.dismissLapseNote() })
        }
    }

    private func tap(_ destination: SubscriptionLapseCopy.Destination) {
        switch destination {
        case .paywall: SubscriptionNav.openPaywall(router)
        case .appleSheet:
            // F9-62：直接开苹果的订阅管理（更新付款方式在那一层）。没开成（连不上）这里没有放纸条的地方 —— 照实记在 S4-NOTES「存疑」。
            let service = subscription.service
            Task { @MainActor in _ = await service.showManageSubscriptions() }
        }
    }
}

/// kit.css `.pnote.lapse`：`.pnote`（纸白、3px 黑边、padding 10 12）改成竖着排 —— 小字 + 正文在上，纸白小钮（`.bt.paper.sm`）靠左在下，缝 8；
/// 右边多留 34 给右上角那颗叉（离上、右各 5，24×24，图标 14、线宽 3、#666）；离上一块 8。两种主题一样（纸白）。
struct SubscriptionLapseCard: View {
    let copy: SubscriptionLapseCopy
    var onButton: () -> Void = {}
    var onDismiss: () -> Void = {}

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: copy.small)
                    .stType(.mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                    .foregroundStyle(ST.Color.hex(0x666666))
                    .padding(.bottom, 4)
                Text(verbatim: copy.text)
                    .stType(.sans(.medium, 12, lh: 1.55))
                    .foregroundStyle(ST.Color.black)
                    .fixedSize(horizontal: false, vertical: true)
            }
            STButton(copy.button, style: .paper, small: true, action: onButton)
                .fixedSize()
        }
        // padding 10 12（右 34）+ 3px 边
        .padding(EdgeInsets(top: 13, leading: 15, bottom: 13, trailing: 37))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .overlay(alignment: .topTrailing) {
            SubscriptionNoteDismiss(label: copy.dismissLabel, action: onDismiss)
        }
        .stDefaultMargin(top: 8)
    }
}

/// 纸条右上角的叉（`.pnote.lapse .x`：离上、右各 5（边框外沿起量），24×24，图标 14、线宽 3、#666）。触区 44。
private struct SubscriptionNoteDismiss: View {
    let label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            STIcon("x", size: 14, strokeWidth: 3)
                .foregroundStyle(ST.Color.hex(0x666666))
                .frame(width: 24, height: 24)
                .padding(.top, 5)
                .padding(.trailing, 5)
                .frame(width: 44, height: 44, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(STPressStyle())
        .accessibilityLabel(Text(verbatim: label))
    }
}

// MARK: - 109 通知长什么样

struct SubscriptionNoticePage: View {
    @Environment(AppRouter.self) private var router
    @Environment(SubscriptionCenter.self) private var subscription
    @Environment(\.stEnglish) private var en

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        STPage(full: true) {
            // 英文的返回钮写 Back：写 Subscription 会和居中的标题叠在一起（402pt 宽实拍过）。
            STBackHeader(back: L("订阅", "Back", lang), title: L("提醒 · 10:00", "Reminder · 10:00", lang),
                         onBack: { router.pop() })
            if let reminder = subscription.snapshot.reminder {
                let copy = SubscriptionReminderCopy.make(reminder, now: reminder.fireDate, lang: lang)
                SubscriptionNoticeCard(title: copy.title, text: copy.body, lang: lang,
                                       onManage: { router.pop() }, onOK: { router.pop() })
                    .stMargin(top: 14)
                STNote(L("\(SubFormat.md(reminder.fireDate)) 上午 10 点发一条，只提醒这一次；通知没开就只有街上那张纸条",
                         "One alert at 10:00 on \(SubFormat.md(reminder.fireDate)), once only; with notifications off there's just the note on the street", lang),
                       center: true)
            } else {
                STNote(L("现在没有要提醒的事", "Nothing to remind you about right now", lang), center: true)
            }
        }
    }
}

/// 通知本体（kit.css `.noti`）：纸白 96%、圆角 22、padding 12 14 14；页眉一行（22 的黑底图标 + SMART TALLY + 现在）、
/// 标题 900 15/1.3、正文 500 12/1.5 #333、两颗一样大的钮（高 40、字 12，`.noti .bt`）。
struct SubscriptionNoticeCard: View {
    let title: String
    let text: String
    let lang: String
    var onManage: () -> Void
    var onOK: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                STIcon("store", size: 13)
                    .foregroundStyle(ST.Color.lime)
                    .frame(width: 22, height: 22)
                    .background(ST.Color.black, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(verbatim: "SMART TALLY")
                Spacer(minLength: 0)
                Text(verbatim: L("现在", "now", lang))
            }
            .stType(.mono(10, lh: 1, em: 0.04))
            .foregroundStyle(ST.Color.hex(0x666666))
            Text(verbatim: title)
                .stType(.sans(.black, 15, lh: 1.3))
                .foregroundStyle(ST.Color.black)
                .padding(.top, 8)
            STRich.plain(text)
                .stType(.sans(.medium, 12, lh: 1.5))
                .foregroundStyle(ST.Color.hex(0x333333))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 3)
            HStack(spacing: 10) {
                SubscriptionNoticeButton(title: SubscriptionReminderCopy.manageAction(lang: lang), lime: false, action: onManage)
                SubscriptionNoticeButton(title: SubscriptionReminderCopy.okAction(lang: lang), lime: true, action: onOK)
            }
            .padding(.top, 10)
        }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// `.noti .bt`：方角、切右上角 12、高 40、字 900 12（英文 12）、3px 黑边；纸白 / 荧光黄。两颗等宽。
private struct SubscriptionNoticeButton: View {
    let title: String
    let lime: Bool
    var action: () -> Void

    @Environment(\.stEnglish) private var en

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .stType(.sans(.black, 12, lh: 1, em: en ? 0.04 : 0.1))
                .foregroundStyle(ST.Color.black)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 40)
                .background(lime ? ST.Color.lime : ST.Color.white)
                .overlay { Rectangle().strokeBorder(ST.Color.black, lineWidth: 3) }   // 斜角那一边是裁出来的，没有边（clip-path）
                .clipShape(SubscriptionNoticeCut())
        }
        .buttonStyle(STPressStyle())
    }
}

/// `clip-path: polygon(0 0, calc(100% - 12px) 0, 100% 12px, 100% 100%, 0 100%)`。
private struct SubscriptionNoticeCut: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - 12, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 12))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

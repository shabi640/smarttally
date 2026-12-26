//
//  STKeeperBar.swift —— kit.js `aibar({ text, ph })` / kit.css `.aibar` `.foot`
//
//  .aibar { position: absolute; left: 14px; right: 14px; bottom: 30px; height: 58px; background: --white; color: --black;
//           border: 3px solid --black; display: flex; align-items: stretch; box-shadow: 5px 5px 0 --lime }
//  .aibar .av { width: 50px; background: --black; color: --lime; font: 400 20px/1 Anton; letter-spacing: .05em }  「掌」/ 英文「K」
//  .aibar .ph, .txt { flex: 1; align-items: center; padding: 0 12px; nowrap; overflow: hidden }
//  .aibar .ph { font: 400 12px/1.3 mono; color: #666 }
//  .aibar .txt { font: 700 15px/1.3; color: --black }   .txt i（光标）{ 2×20; --orange; margin-left: 2px }
//  .aibar .mic { width: 38px; color: #777 }  svg 18×18
//  .aibar .go { width: 50px; background: --lime; color: --black; border-left: 3px solid --black }  svg 20×20 stroke 2.6
//  .foot { left: 0; right: 46px; bottom: 0; height: 104px; background: --page }（掌柜条底下那块页底色，见 STKeeperFoot）
//  第四轮 W7b（稿图 167–170，kit.css「第四轮」那几条）：掌柜在想时 `.aibar.busy { box-shadow: 5px 5px 0 --ink-3 }`；
//  `.aibar .go.stop { background: --black; color: --lime }` + kit.js `stop` 图标（24 格里 5,5 起一块 14×14 的实心方块，`svg 24×24`）。
//  条里照样能打字（168）；那一格点了是「停」（读屏名「停下」），不是发送。
//  降级那一句（账本库没打开，`KeeperBridge.degradedLine`）是唯一允许折行的提示（`placeholderWraps`，最多三行）：
//  所有者定的字一行放不下；别的提示照旧一行、放不下就从右边裁。
//  降级那一句还要换样子（所有者答题 184-A，稿图 208 / 222 / 223，kit.css `.aibar.warn`）：占位字用黑字（`.ph { color: --black }`，
//  条是纸白底、两种主题一样），条的硬影从荧光黄换成橙色（`box-shadow: 5px 5px 0 --orange`）；条不变高（58 固定、三行 12pt × 1.3 放得进）。
//  参数 `isWarning`（默认 false）管这两样；折行归 `placeholderWraps` 管（稿图里 `.note` 与 `.warn` 是两个类）。
//  读表（`\.stPane`，小屏兼容档 开关进主线 ③；手机上读到的就是上面这些常数）：条高读 `keeperBar.height`（原来的 `ST.M.keeperBarHeight` = 58）；
//  `STKeeperFoot` 的高读 `footHeight`（104）、右边让竖栏读 `drawsSpine ? spineWidth : 0`（手机恒画竖栏 ⇒ 46）。条的左右、离底不在这个文件（`StreetShell` / `KeeperAILabel`）。
//  下一版 · 小屏（设计 DA §3 T2 / T5，所有者已点头；T2 先只在窄屏折灰字，小屏这一轮起所有宽都折、没有冒号的也折，见 `STKeeperHint`）：
//   · T2 灰字示例「Tell the Keeper: Starbucks 32」一行放不下（被右边麦克风挤掉末尾）：在冒号后面折成两行（「Tell the Keeper:」/「Starbucks 32」），
//     12 号字、行高 1.3（每行 15.6，两行 ≤ 32），条高 58 不变；不缩字、不截（`STKeeperHint`：冒号后面那一段当一整块，交给共用折行件 `STFoldText`，读屏标签 = 原句）。
//     「放得下」的判据留 12 的余量（原来的字可以伸进右边那 12 的内边距而不被裁，402 英文就是这样），超出不到 12 不算被切。没有冒号的提示、降级那一句照旧。
//   · T5 输入框里打的字放不下：不显示省略号，露着末尾（`STKeeperTyped`：系统输入框没聚焦时会在末尾画「…」，聚焦着它自己跟着光标走；
//     没聚焦、字比框宽时在它上面盖一层只露末尾的字，点按照旧穿给输入框；字放得下时什么都不盖）。自己画的那一支（`isEditable == false`）也一样露着末尾。
//


import SwiftUI

struct STKeeperBar: View {
    @Binding var text: String
    var placeholder: String
    var isListening: Bool = false
    /// false = 只画字（不放输入框）：画廊 / 渲染自检用，或者壳想自己接管输入时
    var isEditable: Bool = true
    /// 掌柜在想（W7b · 稿图 167）：右边那一格换成「停」，条的影子变灰；回车不发。
    var isBusy: Bool = false
    var onSend: () -> Void
    var onMic: () -> Void
    var onStop: () -> Void
    /// 占位字允许折行（最多三行）。只有降级那一句（`KeeperBridge.placeholderWraps`）给 true；false = 和以前一模一样（一行、放不下就裁）。
    var placeholderWraps: Bool = false
    /// 警告档（所有者答题 184-A · 稿图 208 `.aibar.warn`）：占位字用黑字、条的硬影换成橙色。只有降级那一句（`KeeperBridge.placeholderIsWarning`）给 true；
    /// false = 和以前一模一样（灰字、荧光黄 / 在想时灰的影子）。不管折行（折行归 `placeholderWraps`）。
    var isWarning: Bool = false

    @Environment(\.stEnglish) private var en
    @Environment(\.stPane) private var pane
    @FocusState private var focused: Bool

    init(text: Binding<String>, placeholder: String, isListening: Bool = false, isEditable: Bool = true, isBusy: Bool = false,
         onSend: @escaping () -> Void = {}, onMic: @escaping () -> Void = {}, onStop: @escaping () -> Void = {},
         placeholderWraps: Bool = false, isWarning: Bool = false) {
        self._text = text; self.placeholder = placeholder; self.isListening = isListening
        self.isEditable = isEditable; self.isBusy = isBusy; self.onSend = onSend; self.onMic = onMic; self.onStop = onStop
        self.placeholderWraps = placeholderWraps; self.isWarning = isWarning
    }

    /// 条的硬影子颜色：平常荧光黄；掌柜在想灰（稿图 167，`.aibar.busy`）；账本没打开橙（稿图 208，`.aibar.warn`）。在想最优先。
    /// 壳里（`StreetShell`）裁掉条之后补回来的那层影子也用它，两处不会各写各的。三元表达式，不给视图树加分支。
    static func shadowColor(isBusy: Bool, isWarning: Bool) -> Color {
        isBusy ? ST.Color.ink3 : (isWarning ? ST.Color.orange : ST.Color.lime)
    }

    var body: some View {
        HStack(spacing: 0) {
            Text(verbatim: en ? "K" : "掌")
                .stType(.display(20, lh: 1, em: 0.05))
                .foregroundStyle(ST.Color.lime)
                .frame(width: 50)
                .frame(maxHeight: .infinity)
                .background(ST.Color.black)
            middle
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .clipped()
            Button(action: onMic) {
                STIcon("mic", size: 18)
                    .foregroundStyle(isListening ? ST.Color.orange : ST.Color.hex(0x777777))
                    .frame(width: 38)
                    .frame(maxHeight: .infinity)
                    // 触区 ≥ 44：视觉仍是 38 宽，只往左多吃 6pt（往右会被后画的 go 钮抢走点击）——N-NOTES ⑥-3，总控 2026-11-09
                    .padding(.leading, 6)
                    .contentShape(Rectangle())
                    .padding(.leading, -6)
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t(isListening ? "停止听写" : "听写", isListening ? "Stop dictation" : "Dictate", en)))
            goCell
        }
        .padding(3)
        .frame(height: pane.keeperBar.height)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stHardShadow(Self.shadowColor(isBusy: isBusy, isWarning: isWarning), 5)
    }

    /// 右边那一格：平常是发送（荧光黄底、黑箭头）；掌柜在想时是「停」（黑底、一块荧光黄实心方块，W7b · 稿图 167）。
    /// 分支放在这个小视图里，条本身的视图类型不多一层条件（类型深度纪律）。
    @ViewBuilder private var goCell: some View {
        if isBusy {
            // 点「停」不收键盘：条里的字照样能接着打（168）。
            Button(action: onStop) {
                Rectangle()
                    .fill(ST.Color.lime)
                    .frame(width: 14, height: 14)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("停下", "Stop", en)))
        } else {
            // 点发送和按回车一样收键盘（`.onSubmit` 回车会收、点钮原来不收 ⇒ 新出的卡被键盘和浮在键盘上的条盖住，UX1 · D1）。
            Button(action: { focused = false; onSend() }) {
                STIcon("send", size: 20, strokeWidth: 2.6)
                    .foregroundStyle(ST.Color.black)
                    .frame(width: 47)
                    .frame(maxHeight: .infinity)
                    .background(ST.Color.lime)
                    .padding(.leading, 3)
                    .background(ST.Color.black)
                    .contentShape(Rectangle())
            }
            .buttonStyle(STPressStyle())
            .accessibilityLabel(Text(verbatim: ST.t("发给掌柜", "Send to the Keeper", en)))
        }
    }

    @ViewBuilder private var middle: some View {
        let txt = STType.sans(.bold, 15, lh: 1.3)
        if isEditable {
            ZStack(alignment: .leading) {
                if text.isEmpty && !focused { placeholderText }
                TextField("", text: $text)
                    .font(txt.font)
                    .foregroundStyle(ST.Color.black)
                    .tint(ST.Color.orange)
                    .focused($focused)
                    .submitLabel(.send)
                    // 掌柜在想时回车不发（W7b · 168）：字留着、键盘也留着，接着打。
                    .onSubmit {
                        guard isBusy else { onSend(); return }
                        Task { @MainActor in focused = true }      // 回车会先收焦点：等这一下过去再拿回来
                    }
                    .padding(.horizontal, 12)
                // T5：没聚焦、字比框宽时，系统输入框会在末尾画「…」；盖一层只露末尾的字（字放得下时这一层什么都不画）
                if !text.isEmpty && !focused { STKeeperTyped(text: text, type: txt, cursor: false) }
            }
        } else if text.isEmpty {
            placeholderText
        } else {
            STKeeperTyped(text: text, type: txt, cursor: true)
        }
    }

    @ViewBuilder private var placeholderText: some View {
        if !placeholderWraps {
            // T2：所有宽（小屏这一轮起 402 及更宽也接，135 英「Shut for 9 days. Log one today?」原来在「Log one tod」被切）：放不下就折成两行 —— 冒号后面 / 没有冒号时第一句后面 /
            // 都没有就在空格处（第二行守 W2）；放得下 = 下面那一个 Text，一个像素不变
            STKeeperHint(text: placeholder, tail: STKeeperHint.tail(of: placeholder))
                .foregroundStyle(isWarning ? ST.Color.black : ST.Color.hex(0x666666))
                .padding(.horizontal, 12)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                .clipped()
        } else {
            placeholderLine
        }
    }

    private var placeholderLine: some View {
        // kit.css .ph 是 nowrap + overflow hidden：放不下就从右边裁，不加省略号（英文「Tell the Keeper: Starbucks 32」比可用宽只多 2pt，
        // lineLimit(1) 会把它截成「Starbucks…」，稿图是整句；总控 11-09）。fixedSize 的字套在 minWidth: 0 的 frame 里再 clipped：
        // ⚠️ 没有 minWidth: 0 时 frame 的最小宽 = 字的宽，HStack 收不下去就把整条撑宽 3.7pt（U1 第一次撞到、总控 11-09 实拍复现：
        // 英文 go 钮右缘 1189px vs 中文 1178px），加上 minWidth: 0 两种语言的条一样宽。
        // 唯一的例外：降级那一句（`placeholderWraps`）允许折行、最多三行 —— 所有者定的字一行放不下；这时横向不再 fixedSize。
        Text(verbatim: placeholder)
            .stType(.mono(12, lh: 1.3))
            .foregroundStyle(isWarning ? ST.Color.black : ST.Color.hex(0x666666))
            .lineLimit(placeholderWraps ? 3 : nil)
            .fixedSize(horizontal: !placeholderWraps, vertical: false)
            .padding(.horizontal, 12)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}

/// .foot：掌柜条底下 104pt 高的一块页底色（左 0、右让出竖栏 46），把滚上来的内容盖住。
struct STKeeperFoot: View {
    @Environment(\.stPane) private var pane

    var body: some View {
        ST.Color.page
            .frame(height: pane.footHeight)
            .padding(.trailing, pane.drawsSpine ? pane.spineWidth : 0)
    }
}

/// 灰字示例（占位字）放不下一行时的折法（T2；小屏这一轮起所有宽都折、没有冒号的也折）：
///  · 有冒号：冒号后面那一段当一整块，在冒号后面折成两行（「Tell the Keeper:」/「Starbucks 32」）；
///  · 没有冒号、有句号 / 问号 / 叹号（英文后面跟空格，中文「。」「？」「！」）：第一句后面那一段当一整块，在第一句后面折（「Shut for 9 days.」/「Log one today?」）；
///  · 都没有：在空格处折，第二行守 W2（末行不许只剩一个 ≤ 6 个字母的词 / 一个汉字 / 一个数，`avoidOrphan`）。
/// 12 号字、行高 1.3，两行 ≤ 32（条高 58 里放得下）；一行放得下（含 12 的余量）= 原来那一个 `Text`；读屏标签 = 原句。
struct STKeeperHint: View {
    var text: String
    /// 折行点后面那一段（整块不拆）；nil = 没有冒号也没有第一句的句号，在空格处折。
    var tail: String?

    static let style = STType.mono(12, lh: 1.3)
    /// 原来的字伸进右边内边距（12）也不被裁：超出不到这么多不算放不下。
    static let slack: CGFloat = 12

    /// 折行点后面那一段：冒号（英文「: 」/ 中文「：」，取先出现的）后面；没有冒号就取第一句的句号 / 问号 / 叹号（英文要跟一个空格，中文「。」「？」「！」）后面；
    /// 都没有、或折行点前后有一边是空的 = nil（不按冒号 / 句号折，交给空格）。
    static func tail(of text: String) -> String? {
        let zh = text.range(of: "：")
        let en = text.range(of: ": ")
        let cut: Range<String.Index>
        switch (zh, en) {
        case let (z?, e?): cut = z.lowerBound < e.lowerBound ? z : e
        case let (z?, nil): cut = z
        case let (nil, e?): cut = e
        case (nil, nil): return sentenceTail(of: text)
        }
        let tail = String(text[cut.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !tail.isEmpty, text.distance(from: text.startIndex, to: cut.lowerBound) > 0 else { return sentenceTail(of: text) }
        return tail
    }

    /// 第一句后面那一段：第一个「. 」「? 」「! 」（英文）或「。」「？」「！」（中文）之后的字；第一句前面是空的、后面是空的 = nil。
    private static func sentenceTail(of text: String) -> String? {
        var best: String.Index?
        for mark in [". ", "? ", "! ", "。", "？", "！"] {
            if let r = text.range(of: mark), best == nil || r.upperBound < best! { best = r.upperBound }
        }
        guard let best, text.distance(from: text.startIndex, to: best) > 1 else { return nil }
        let tail = String(text[best...]).trimmingCharacters(in: .whitespaces)
        return tail.isEmpty ? nil : tail
    }

    var body: some View {
        STFoldText(text, style: Self.style, blocks: tail.map { [$0] } ?? [], avoidOrphan: tail == nil, slack: Self.slack,
                   original: Text(verbatim: text).stType(Self.style))
    }
}

/// 输入框里打的字放不下（T5）：不显示省略号，露着末尾。
/// `cursor == false`：盖在系统输入框上面（没聚焦时才摆）。字放得下 = 一层看不见的占位（输入框自己的字照旧）；放不下 = 白底盖住输入框那条「…」，
/// 自己画一份靠右的字（左边被框裁掉）；不接点按。
/// `cursor == true`：自己画的那一支（`isEditable == false`）：字 + 橙色光标，放得下靠左、放不下靠右露着末尾。
struct STKeeperTyped: View {
    var text: String
    var type: STType
    var cursor: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            fit
            tail
        }
        .padding(.horizontal, 12)
        .allowsHitTesting(false)
        .accessibilityHidden(!cursor)
    }

    private var line: some View {
        HStack(spacing: 2) {
            Text(verbatim: text).stType(type).foregroundStyle(ST.Color.black).fixedSize()
            if cursor { Rectangle().fill(ST.Color.orange).frame(width: 2, height: 20) }
        }
    }

    @ViewBuilder private var fit: some View {
        if cursor {
            line.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        } else {
            Text(verbatim: text).stType(type).fixedSize().hidden().frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var tail: some View {
        if cursor {
            line.frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing).clipped()
        } else {
            line.frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing).clipped().background(ST.Color.white)
        }
    }
}

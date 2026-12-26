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

    @Environment(\.stEnglish) private var en
    @FocusState private var focused: Bool

    init(text: Binding<String>, placeholder: String, isListening: Bool = false, isEditable: Bool = true, isBusy: Bool = false,
         onSend: @escaping () -> Void = {}, onMic: @escaping () -> Void = {}, onStop: @escaping () -> Void = {},
         placeholderWraps: Bool = false) {
        self._text = text; self.placeholder = placeholder; self.isListening = isListening
        self.isEditable = isEditable; self.isBusy = isBusy; self.onSend = onSend; self.onMic = onMic; self.onStop = onStop
        self.placeholderWraps = placeholderWraps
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
        .frame(height: ST.M.keeperBarHeight)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .stHardShadow(isBusy ? ST.Color.ink3 : ST.Color.lime, 5)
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
            }
        } else if text.isEmpty {
            placeholderText
        } else {
            HStack(spacing: 2) {
                Text(verbatim: text).stType(txt).foregroundStyle(ST.Color.black).fixedSize()
                Rectangle().fill(ST.Color.orange).frame(width: 2, height: 20)
            }
            .padding(.horizontal, 12)
        }
    }

    private var placeholderText: some View {
        // kit.css .ph 是 nowrap + overflow hidden：放不下就从右边裁，不加省略号（英文「Tell the Keeper: Starbucks 32」比可用宽只多 2pt，
        // lineLimit(1) 会把它截成「Starbucks…」，稿图是整句；总控 11-09）。fixedSize 的字套在 minWidth: 0 的 frame 里再 clipped：
        // ⚠️ 没有 minWidth: 0 时 frame 的最小宽 = 字的宽，HStack 收不下去就把整条撑宽 3.7pt（U1 第一次撞到、总控 11-09 实拍复现：
        // 英文 go 钮右缘 1189px vs 中文 1178px），加上 minWidth: 0 两种语言的条一样宽。
        // 唯一的例外：降级那一句（`placeholderWraps`）允许折行、最多三行 —— 所有者定的字一行放不下；这时横向不再 fixedSize。
        Text(verbatim: placeholder)
            .stType(.mono(12, lh: 1.3))
            .foregroundStyle(ST.Color.hex(0x666666))
            .lineLimit(placeholderWraps ? 3 : nil)
            .fixedSize(horizontal: !placeholderWraps, vertical: false)
            .padding(.horizontal, 12)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}

/// .foot：掌柜条底下 104pt 高的一块页底色（左 0、右让出竖栏 46），把滚上来的内容盖住。
struct STKeeperFoot: View {
    var body: some View {
        ST.Color.page
            .frame(height: ST.M.footHeight)
            .padding(.trailing, ST.M.spineWidth)
    }
}

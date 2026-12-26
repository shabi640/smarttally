//
//  KeeperStubView.swift
//  finance · v7 AI 接口批 · 回执卡 / 没办 / 没办成 / 过期 / 等着（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 74–76 / 87（kit.js `stub`，kit.css `.stub`）：
//  .stub { margin-top: 7px; background: --white; color: --black; display: grid; grid-template-columns: auto 1fr auto auto; gap: 8px;
//          align-items: center; padding: 8px 10px 8px 8px; border-left: 6px solid --lime }
//  .stub .st { border: 2px solid --orange; color: --orange; font: 900 10px/1; letter-spacing: .16em（英文 .06em、9px）;
//              padding: 4px 3px 4px 5px; rotate(-6deg) }
//  .stub .n { font: 700 13px/1.3（英文 12px）}  .n small { block; font: 400 9px/1.45 mono; color: #666 }
//  .stub .stk { rotate(4deg) }（英文整颗藏掉）  撤销 = tg(撤销, ghost)
//  .stub.off { 透明底; color: --ink-3; border: 2px dashed --ink-3 }（左边那道也换成 2px 虚线）  .off .st / small → --ink-3
//  .stub.fail { border-left-color: --orange }  .fail .st { background: --orange; color: #000 }
//  白天：.stub { box-shadow: inset 0 0 0 2px --black; border-left: 6px solid --black }；.off { 无阴影; 2px dashed #9A9890; #8B8A85 }；
//        .fail { border-left-color: --orange }
//  .stub .n small b { font-weight: 700; color: --black }（第六轮 R6B · 稿图 197：不是主币种的回执，时刻后面那截「JPY 日元」黑色加粗；
//    撤销之后的灰纸、没办 / 没办成 / 过期的小字没有这一截）
//  grid 的后两列空着也照样占 gap（kit.js 没有 gain / undo 时塞空 span）⇒ 这里四格总在、空格宽 0。
//  点一行 → `KeeperChatActions.shared.perform(link)`；「撤销」→ `KeeperChatActions.shared.undo(recordID)`；
//  撤没撤去库里看（`KeeperStubUndone.face`），库存盘之后重画。
//  撤销之后（稿图 98，N4）：.stub.undone { background: #C9C6BD; color: #4F4E4A; border-left-color: #6A6A70 }
//    .undone .tt { line-through 2px }  .undone .st { border-color / color #4F4E4A; 透明底; rotate(-3deg) }  .undone small { #4F4E4A }
//    白天：.stub.undone { background: #DDDBD3; inset 0 0 0 2px #9A9890; border-left: 6px solid #9A9890 }
//    （kit.js `stub({ cls: 'undone', undo: false })`：没有「撤销」，也没有「+1 章」。）
//    划线粗细：SwiftUI 的 `Text.strikethrough` 不给粗细，用系统默认那一档（稿是 2px，见 N4-NOTES）。
//

import SwiftUI
import SwiftData

struct KeeperStubView: View {
    let model: KeeperStubModel

    var body: some View {
        KeeperStubRow(model: model)
            .stDefaultMargin(top: 7)
    }
}

/// 回执那一行本身（卡收起之后也用它）。
struct KeeperStubRow: View {
    let model: KeeperStubModel

    @Environment(\.modelContext) private var context
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stEnglish) private var en
    /// 库存盘之后 +1（只用来让「撤销」/ 撤销之后的灰纸重算）。
    @State private var dataVersion = 0

    var body: some View {
        let _ = dataVersion
        let lang = AppLanguage.current
        let face = KeeperStubUndone.face(model, context: context, lang: lang)
        let row = HStack(alignment: .center, spacing: 8) {
            KeeperStubStamp(text: face.stamp, look: face.look)
            KeeperStubText(title: model.title, tag: model.titleTag, sub: face.sub, look: face.look, subBold: face.subBold)
            KeeperStubGain(text: en ? nil : face.gain)
            KeeperStubUndoTag(state: face.undo, recordID: model.recordID, lang: lang)
        }
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 10))
        .modifier(KeeperStubFrame(look: face.look, light: scheme == .light))
        .contentShape(Rectangle())
        .onKeeperDataChange { dataVersion &+= 1 }
        if face.link != nil || model.undid != nil {
            row.onTapGesture { open(face.link) }
                .accessibilityAddTraits(.isButton)
        } else {
            row
        }
    }

    /// 「已撤」那一条点的时候才去查它撤回来的那样东西（`HistoryModel.destination` 要翻库，别在每次画的时候查）。
    private func open(_ link: KeeperLinkTarget?) {
        if let link {
            KeeperChatActions.shared.perform(link)
        } else if let id = model.undid, let target = KeeperStubUndone.link(undid: id, context: context) {
            KeeperChatActions.shared.perform(target)
        }
    }
}

/// 外框：办成 / 没办成是纸白条 + 左边一道（夜荧光黄 / 白天黑；没办成橙）；没办 / 过期 / 等着是虚线空框；撤销之后是灰纸。
struct KeeperStubFrame: ViewModifier {
    let look: KeeperStubFace.Look
    let light: Bool

    func body(content: Content) -> some View {
        switch look {
        case .off:
            content
                .padding(2)
                .stDashedBorder(2, light ? ST.Color.hex(0x9A9890) : ST.Color.ink3)
        case .done, .fail, .undone:
            let paper = look == .undone ? ST.Color.hex(light ? 0xDDDBD3 : 0xC9C6BD) : ST.Color.white
            let edge = look == .undone ? ST.Color.hex(0x9A9890) : ST.Color.black
            let bar: Color = switch look {
            case .fail: ST.Color.orange
            case .undone: ST.Color.hex(light ? 0x9A9890 : 0x6A6A70)
            default: light ? ST.Color.black : ST.Color.lime
            }
            content
                .background(paper)
                .overlay { if light { Rectangle().strokeBorder(edge, lineWidth: 2) } }
                .padding(.leading, 6)
                .background(alignment: .leading) { bar.frame(width: 6) }
        }
    }
}

/// 斜盖的小章。撤销之后是灰框灰字、透明底，只歪 3°（kit.css `.stub.undone .st`）。
struct KeeperStubStamp: View {
    let text: String
    let look: KeeperStubFace.Look

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink: Color = switch look {
        case .off: scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.ink3
        case .undone: KeeperStubFace.undoneInk
        case .done, .fail: ST.Color.orange
        }
        Text(verbatim: text)
            .stType(.sans(.black, en ? 9 : 10, lh: 1, em: en ? 0.06 : 0.16))
            .foregroundStyle(look == .fail ? ST.Color.hex(0x000000) : ink)
            .lineLimit(1)
            .fixedSize()
            .padding(EdgeInsets(top: 6, leading: 7, bottom: 6, trailing: 5))   // 4 3 4 5 + 2px 边
            .background(look == .fail ? ST.Color.orange : Color.clear)
            .stBorder(2, look == .fail ? ST.Color.orange : ink)
            .rotationEffect(.degrees(look == .undone ? -3 : -6))
    }
}

/// 标题 + 一行小字。撤销之后标题划掉、字一律 #4F4E4A（kit.css `.stub.undone`）。
/// 牵涉欠条的标题里夹一颗方向标（稿图 94 / 95：`.stub .tt .tg { vertical-align: 1px }`，N5）。
struct KeeperStubText: View {
    let title: String
    var tag: KeeperStubTitleTag? = nil
    let sub: String?
    let look: KeeperStubFace.Look
    /// 小字里黑色加粗的那几段（只在办成的 `.done` 上画；默认没有）。
    var subBold: [String] = []

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale

    var body: some View {
        let ink3: Color = scheme == .light ? ST.Color.hex(0x8B8A85) : ST.Color.ink3
        let (titleInk, subInk): (Color, Color) = switch look {
        case .off: (ink3, ink3)
        case .undone: (KeeperStubFace.undoneInk, KeeperStubFace.undoneInk)
        case .done, .fail: (ST.Color.black, ST.Color.hex(0x666666))
        }
        VStack(alignment: .leading, spacing: 0) {
            titleText
                .strikethrough(look == .undone, color: titleInk)
                .stType(.sans(.bold, en ? 12 : 13, lh: 1.3))
                .foregroundStyle(titleInk)
                .fixedSize(horizontal: false, vertical: true)
            if let sub {
                subText(sub)
                    .stType(.mono(9, lh: 1.45))
                    .foregroundStyle(subInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 小字：办成的、带加粗段的 ⇒ 那几段 mono 9 粗、黑（`.stub .n small b`）；读屏念整句（`STRich.text` 本来就这样）。别的情况一整句灰字。
    private func subText(_ sub: String) -> Text {
        guard look == .done, !subBold.isEmpty else { return STRich.plain(sub) }
        return STRich.text(STRich.runs(sub, bold: subBold), boldFont: STType.mono(9, bold: true, lh: 1.45).font,
                           boldColor: ST.Color.black)
    }

    private var titleText: Text {
        guard let tag else { return STRich.plain(title) }
        let lang = AppLanguage.current
        let mark = STDirTag.inline(tag.dir, lang: lang, english: en, scale: scale, placement: .raised(1))
        let head = tag.before.isEmpty ? Text(verbatim: "") : Text(verbatim: tag.before + " ")
        let tail = tag.after.isEmpty ? Text(verbatim: "") : Text(verbatim: " " + tag.after)
        return (head + mark + tail + Text(STRich.greedyTail)).accessibilityLabel(Text(verbatim: title))
    }
}

extension KeeperStubFace {
    /// 撤销之后灰纸上的字和章（kit.css `.stub.undone` 的 #4F4E4A，夜昼同一个）。
    static let undoneInk = ST.Color.hex(0x4F4E4A)
}

/// 右边「+1 章」：荧光黄贴纸，转 4°（`.stub .stk`）。没有就是一格空的。
struct KeeperStubGain: View {
    let text: String?

    @Environment(\.stEnglish) private var en

    var body: some View {
        if let text {
            Text(verbatim: text)
                .stType(.mono(10, bold: true, lh: 1, em: en ? 0.04 : 0.08))
                .foregroundStyle(ST.Color.black)
                .fixedSize()
                .padding(EdgeInsets(top: 6, leading: 9, bottom: 6, trailing: 9))
                .background(ST.Color.lime)
                .stBorder(2, ST.Color.black)
                .stHardShadow(ST.Color.black, 3)
                .rotationEffect(.degrees(4))
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// 「撤销」/「已撤销」（tg ghost）。没有就是一格空的。
struct KeeperStubUndoTag: View {
    let state: KeeperStubCopy.Undo
    let recordID: UUID?
    let lang: String

    var body: some View {
        if let title = KeeperStubCopy.undoTitle(state, lang: lang) {
            if state == .available, let recordID {
                Button { KeeperChatActions.shared.undo(recordID) } label: { STTag(title, style: .ghost) }
                    .buttonStyle(STPressStyle())
                    .stTouchTarget()
            } else {
                STTag(title, style: .ghost)
            }
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

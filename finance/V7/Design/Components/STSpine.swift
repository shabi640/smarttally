//
//  STSpine.swift —— kit.js `spine(active)` / kit.css `.spine`
//
//  .spine { position: absolute; right: 0; top: 54px; bottom: 104px; width: 46px; background: --black; flex column; z 25 }
//  .spine .ch { flex: 1; display: flex; center; gap: 8px; writing-mode: vertical-rl; color: --white;
//               font: 900 14px/1; letter-spacing: .22em; border-bottom: 2px solid #26262B }   最后一格没有下边
//  .spine .ch small { font: 400 10px/1 mono; letter-spacing: .1em; opacity: .55 }   「CH·01」
//  .spine .ch.on { background: --lime; color: --black }   .on small { opacity: .75 }
//  白天：.spine { background: #FFFFFF; border-left: 3px solid --black }，.ch 黑字、下边 #D6D4CC
//  英文：.ch 11px / .14em
//  竖排：汉字逐字直立、拉丁字顺时针转 90°（vertical-rl 的样子，见 STVerticalText）。
//  Duo（D3b，读 `\.stPane`）：strip / dual 格里不画竖栏（kit.css 1169 `.duo .dpane .spine { display: none }`、契约 §6.4）——
//  透明、不可点、读屏藏起，占位不变；Duo 不往安全区里铺色（D3a-NOTES ②、契约 §6.2 末条）。手机上 `drawsSpine` 恒 true、
//  铺色照原来的默认（`.all`），逐像素不变。
//  `keeperLit`（第 ⑤ 轮，只有 Duo 竖着的壳传）：「掌柜」那一格也照 .on 亮（稿图 232：引导里掌柜被请出来时街区、掌柜两格都亮）。
//  手机不传、默认 false ⇒ `on` 和原来一样只看 `active`。
//  `tightEnglish`（题 605 = A，只有 Duo 竖着的壳传）：英文名字 11 / .14em → 10 / 0（收紧字距、小一号）；中文、手机、别的样子照原值。
//  量出来（Duo 竖着 165 英文浅色实拍）后两格的空仍比中文少，要不要再动是题 607。
//

import SwiftUI

/// 四个频道（契约 §3）：CH·01 街区 / 02 告示 / 03 账本 / 04 掌柜。
/// ⚠️ 契约把它列在导航壳（P1-N）名下；竖栏组件要用，所以设计层先定义在这里，P1-N 直接用、别再定义一遍。
enum STChannel: String, CaseIterable, Hashable, Sendable {
    case street, board, ledger, keeper

    /// CH 号「01」…「04」
    var number: String {
        switch self {
        case .street: return "01"
        case .board: return "02"
        case .ledger: return "03"
        case .keeper: return "04"
        }
    }
    /// 竖栏 / 频道页眉上的名字（UI-SPEC §12.1：Street / Board / Ledger / Keeper）
    func title(english: Bool) -> String {
        switch self {
        case .street: return english ? "Street" : "街区"
        case .board: return english ? "Board" : "告示"
        case .ledger: return english ? "Ledger" : "账本"
        case .keeper: return english ? "Keeper" : "掌柜"
        }
    }
}

struct STSpine: View {
    var active: STChannel
    var keeperLit: Bool
    var tightEnglish: Bool
    var onSelect: (STChannel) -> Void

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme
    @Environment(\.stPane) private var pane

    init(active: STChannel, keeperLit: Bool = false, tightEnglish: Bool = false, onSelect: @escaping (STChannel) -> Void = { _ in }) {
        self.active = active; self.keeperLit = keeperLit; self.tightEnglish = tightEnglish; self.onSelect = onSelect
    }

    /// 这一格亮不亮（`.on`）：是 `active`，或 `keeperLit` 时的「掌柜」。
    static func isOn(_ ch: STChannel, active: STChannel, keeperLit: Bool) -> Bool {
        ch == active || (keeperLit && ch == .keeper)
    }

    /// 名字的字号 / 字距（em）：中文 14 / .22、英文 11 / .14（kit.css）；`tightEnglish` 时英文 10 / 0（题 605 = A）。
    static func wordStyle(english: Bool, tightEnglish: Bool) -> (size: CGFloat, em: CGFloat) {
        guard english else { return (14, 0.22) }
        return tightEnglish ? (10, 0) : (11, 0.14)
    }

    var body: some View {
        let light = scheme == .light
        let duo = pane.kind != .phone
        let hidden = duo && !pane.drawsSpine
        let word = Self.wordStyle(english: en, tightEnglish: tightEnglish)
        VStack(spacing: 0) {
            ForEach(Array(STChannel.allCases.enumerated()), id: \.element) { i, ch in
                let on = Self.isOn(ch, active: active, keeperLit: keeperLit)
                Button { onSelect(ch) } label: {
                    VStack(spacing: 8) {
                        STRotated90 {
                            Text(verbatim: "CH·\(ch.number)")
                                .stType(.mono(10, lh: 1, em: 0.1))
                                .fixedSize()
                                .rotationEffect(.degrees(90))
                        }
                        .opacity(on ? 0.75 : 0.55)
                        STVerticalText(ch.title(english: en), .sans(.black, word.size, lh: 1, em: word.em))
                    }
                    .foregroundStyle(on || light ? ST.Color.black : ST.Color.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(on ? ST.Color.lime : Color.clear, ignoresSafeAreaEdges: duo ? [] : .all)
                    .overlay(alignment: .bottom) {
                        if i < STChannel.allCases.count - 1 {
                            Rectangle().fill(light ? ST.Color.hex(0xD6D4CC) : ST.Color.hex(0x26262B)).frame(height: 2)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(STPressStyle())
            }
        }
        .padding(.leading, light ? 3 : 0)
        .frame(width: pane.spineWidth)
        .background(light ? ST.Color.pureWhite : ST.Color.black, ignoresSafeAreaEdges: duo ? [] : .all)
        .overlay(alignment: .leading) {
            if light { Rectangle().fill(ST.Color.black).frame(width: 3) }
        }
        .opacity(hidden ? 0 : 1)
        .allowsHitTesting(!hidden)
        .accessibilityHidden(hidden)
    }
}

//
//  KeeperConfirmCardView.swift
//  finance · v7 AI 接口批 · 确认小票（单元 A1；契约 docs/v7/ai/AI-CONTRACTS.md §3）
//
//  稿图 74 / 75 / 77 / 91 / 92（kit.js `confirmCard`）：一张真的小票（锯齿底边）；页眉「CONFIRM · 确认小票 / No.P-82」
//  （删除类右边换成橙字「删除 · 能撤销」，撤销不了的换成橙字「撤销不了」）；标题一行黑体；你的原话一行灰字；
//  样例行（0–3 行）；后果行（`emphasis` 那一段荧光黄底）；橙色竖线的提示；两个钮「算了」「好」（删除类的「好」橙色）。
//  钮 → `KeeperChatActions.shared.decline / approve(model.previewID)`；`model.state != .pending` 时收成 `model.outcome` 那一行。
//  ⛔ 卡上的每个字都来自 `model`（App 从预览里拼的），视图不拼、不算。
//
//  kit.css（照抄）：
//  .rc { background: --white; padding: 12px 14px 16px; 底下 7px 锯齿 }  .rc.confirm { margin-top: 8px; padding-top: 10px }
//  白天 .rc { box-shadow: inset 0 0 0 2px --black; background: #FFFFFF }
//  .rc.confirm .ct { block; 900 15px/1.3（英文 14px）}   .said { 400 10px/1.5 mono; #666; margin: 1px 0 3px }
//  .rc.confirm .warn { margin-top: 6px; padding: 5px 8px; border-left: 4px solid --orange; background: #FFF1E8; 500 11px/1.45 }
//  样例行 = `rrow`（`STReceiptRow`；后面总跟着后果行 ⇒ 都有点线）。
//

import SwiftUI

struct KeeperConfirmCardView: View {
    let model: KeeperConfirmCardModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pending = model.state.isPending
        ZStack(alignment: .top) {
            if pending {
                KeeperConfirmCardPaper(model: model)
                    .transition(KeeperCardMotion.cardTransition)
            } else {
                KeeperCardCollapsed(outcome: model.outcome, state: model.state, title: model.title,
                                    appliedStamp: KeeperChatCopy.stampEdited(AppLanguage.current))
                    .transition(KeeperCardMotion.stubTransition)
            }
        }
        .animation(KeeperCardMotion.collapse(reduceMotion: reduceMotion), value: model.state)
        .onChange(of: model.state) { old, new in KeeperCardMotion.feedback(from: old, to: new) }
        .stDefaultMargin(top: pending ? 8 : 7)
    }
}

/// 确认小票的固定排法：页眉右边那格写什么、是不是橙色，「好」用什么颜色（单测直接调）。
enum KeeperConfirmCardStyle {
    /// 平常的「No.P-82」；删除类「删除 · 能撤销」；撤销不了的「撤销不了」。
    static func headRight(tone: KeeperConfirmCardModel.Tone, number: String, lang: String) -> String {
        switch tone {
        case .normal: return "No.\(number)"
        case .destructive: return KeeperChatCopy.tagDelete(lang)
        case .irreversible: return KeeperChatCopy.tagIrreversible(lang)
        }
    }

    /// 页眉右边那格是不是橙字。
    static func headRightWarning(_ tone: KeeperConfirmCardModel.Tone) -> Bool { tone != .normal }

    /// 「好」那颗：删除类橙色，其余荧光黄（撤销不了的仍是荧光黄，稿图 92「好 · 关掉」）。
    static func okStyle(_ tone: KeeperConfirmCardModel.Tone) -> KeeperCardButtonSpec.Style {
        tone == .destructive ? .orange : .lime
    }
}

/// 摆着的那张小票。
struct KeeperConfirmCardPaper: View {
    let model: KeeperConfirmCardModel

    var body: some View {
        let lang = AppLanguage.current
        VStack(alignment: .leading, spacing: 0) {
            KeeperPaperHead(left: KeeperChatCopy.confirmHead(lang),
                            right: KeeperConfirmCardStyle.headRight(tone: model.tone, number: model.number, lang: lang),
                            rightWarning: KeeperConfirmCardStyle.headRightWarning(model.tone))
            KeeperConfirmCardTitle(title: model.title, said: model.said)
            ForEach(model.rows) { row in
                STReceiptRow(model: row, divider: true)
            }
            KeeperConfirmCardLines(lines: model.lines)
            if let warn = model.warn {
                KeeperConfirmCardWarn(text: warn)
            }
            KeeperCardButtons(items: buttons(lang: lang))
        }
        .modifier(KeeperConfirmPaperStyle())
    }

    private func buttons(lang: String) -> [KeeperCardButtonSpec] {
        let id = model.previewID
        return [
            KeeperCardButtonSpec(KeeperChatCopy.cancel(lang), style: .paper) { KeeperChatActions.shared.decline(id) },
            KeeperCardButtonSpec(model.okTitle, icon: model.okIcon, style: KeeperConfirmCardStyle.okStyle(model.tone)) {
                KeeperChatActions.shared.approve(id)
            },
        ]
    }
}

/// 标题一行 + 你的原话一行灰字。
///
/// 小屏这一轮（505，所有宽都接，`wideJudged: true`：一行放得下 / 系统折得合规 / 判不准 = 原来的 `STRich.plain`，一个像素不挪）：
///  · 标题（91 英「Undo · Amount: Starbucks £32.00 → £23.00」）：「→ 后面那一块」当一整块（W3，`arrowBlock`），箭头不留在行尾、金额不单独掉到下一行；
///    句子里的「 · 」当普通符号（`splitOnDots: false`，标题不是一行用「 · 」连起来的小字，不按 W1 整段接管）；
///  · 灰字那一行（`said`；D13 英「What you say goes to the US, for Keeper AI (a third-party service) to」/「read」，折叠屏外屏那一格宽一些才看得到）：末行不留孤词（`avoidOrphan`；`hyphen: .whenSplit`：「third-party」这种带连字符的词，系统没在连字符处断就不接管），
///    手机三种宽上末行本来就不是孤词的，一个像素不动。
struct KeeperConfirmCardTitle: View {
    let title: String
    let said: String?
    /// 灰字那一行的字。默认 = 原来的等宽 10 / 1.5；联网同意卡（88，R7A）用正文字（`.rc.confirm.consent .said`）。
    var saidType: STType = .mono(10, lh: 1.5)

    @Environment(\.stEnglish) private var en

    /// 标题里「→ 后面那一块」：从「→ 」起到下一个空格或串尾（例「→ £23.00」）；没有「 → 」返回空。W3：箭头跟后面那一块走。
    static func arrowBlocks(_ title: String) -> [String] {
        guard let r = title.range(of: " → ") else { return [] }
        let rest = title[r.upperBound...]
        let word = rest.prefix { !$0.isWhitespace }
        return word.isEmpty ? [] : ["→ " + word]
    }

    var body: some View {
        let titleStyle = STType.sans(.black, en ? 14 : 15, lh: 1.3)
        STFoldText(title, style: titleStyle, blocks: Self.arrowBlocks(title), hyphen: .whenSplit, splitOnDots: false,
                   wideJudged: true, original: STRich.plain(title).stType(titleStyle))
            .foregroundStyle(ST.Color.black)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        if let said {
            STFoldText(said, style: saidType, avoidOrphan: true, hyphen: .whenSplit, splitOnDots: false,
                       wideJudged: true, original: STRich.plain(said).stType(saidType))
                .foregroundStyle(ST.Color.hex(0x666666))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 1)
                .padding(.bottom, 3)
        }
    }
}

/// 后果行。
struct KeeperConfirmCardLines: View {
    let lines: [KeeperCardLine]

    var body: some View {
        ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
            KeeperCardKV(label: line.label, value: line.value, emphasis: line.emphasis)
        }
    }
}

/// 橙色竖线的提示。
struct KeeperConfirmCardWarn: View {
    let text: String

    @Environment(\.stNarrow) private var narrow

    private static let style = STType.sans(.medium, 11, lh: 1.45)

    /// 402 及更宽（辰补）：末行不留孤字（77 中「…一次撤销能全部搬回 / 去。」）；`wideJudged`：放得下 / 折得合规 / 判不准 = 原来那个 `Text`。窄屏一个字不动。
    @ViewBuilder private var line: some View {
        if narrow {
            STRich.plain(text).stType(Self.style)
        } else {
            STFoldText(text, style: Self.style, avoidOrphan: true, wideJudged: true, original: STRich.plain(text).stType(Self.style))
        }
    }

    var body: some View {
        line
            .foregroundStyle(ST.Color.black)
            // 要几行给几行（英文 92 的提示原来被截成两行带「…」）
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(EdgeInsets(top: 5, leading: 8 + 4, bottom: 5, trailing: 8))
            .background(ST.Color.hex(0xFFF1E8))
            .overlay(alignment: .leading) { ST.Color.orange.frame(width: 4) }
            .padding(.top, 6)
    }
}

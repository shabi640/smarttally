//
//  KeeperConfirmSheet.swift
//  finance · v7 屏幕组 U6 —— 掌柜确认弹层（`STSheet.keeperConfirm(proposal)`：掌柜改账 / 删 / 设电力 / 设额度 / 定规则之前摆的确认小票）
//
//  简报：`STBottomSheet(title: proposal.summary, sub: 你说的那句话)` + 一张纸白「确认小票」`STReceipt` 列 consequences 行
//  + 钮「算了」「好」（删除类橙色）→ `KeeperBridge.apply(proposal)` → 结果一句进会话流。
//  版式照同族的确认弹层（47 删小票 / 38 删账单 / 34 关店：`sheet({ title, sub, body: rc({ lines }), btns })`）：
//  后果一行一条「标签 | 值」（E7 `KeeperProposal.lines`，没有就用 `consequences` 整句）；「好」是荧光黄带勾，删除类换成橙色。
//  ⛔ 写入只在按「好」之后（U-COMMON「写入只在付款 / 收摊 / 好 / 确认之后」）；按「算了」或点暗幕什么都不写。
//  AI 接口批（A3）起：确认小票画进会话流（契约 docs/v7/ai/AI-CONTRACTS.md §0.4 第 3 条，`KeeperChatMapper` + A1 的卡）；
//  这张弹层只剩**老路**在用（`KeeperBridge` 没有会话编排时 / 新手引导里，见 `KeeperBridge` 文件头）。`KeeperConfirmModel` 的
//  几个纯函数新路也用（删除类、后果行、你当时那句话）。F5 接线之后弹层还有没有调用方、删不删，归总控（RULINGS E6）。
//

import SwiftUI
import SwiftData

/// 确认弹层的纯逻辑（单测直接调）。
enum KeeperConfirmModel {

    /// 删除类（「好」用橙色）：删一张小票、不要电力、不要额度、批量删（E7 批量提案的标题以「删掉」/ "Delete" 开头）。
    static func isDestructive(_ p: KeeperProposal) -> Bool {
        switch p.kind {
        case .delete, .removePower, .removeLimit:
            return true
        case .batch:
            return p.summaryZh.hasPrefix("删掉") || p.summaryEn.lowercased().hasPrefix("delete")
        case .setPower, .edit, .rule, .setLimit, .postDueBill, .sticker:
            return false
        case .undo, .closeDay:
            // F5 补的两档（稿图 91）：「好 · 撤回去」「好 · 收摊」都是荧光黄，不是删除类。
            return false
        }
    }

    /// 确认小票上的行（标签 | 值）。E7 给了分栏的 `lines` 就用它；只有整句的 `consequences` 时标签留空。
    static func lines(_ p: KeeperProposal) -> [(String, String)] {
        if !p.lines.isEmpty { return p.lines.map { ($0.label, $0.value) } }
        return p.consequences.map { ("", $0) }
    }

    /// 弹层的小字：你当时那句话（中文「额度改成 150」带直角引号；英文用直引号，同 E7 回执 detail 的写法）。没有原话就不写。
    static func sub(_ p: KeeperProposal, lang: String = AppLanguage.current) -> String? {
        let said = p.utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !said.isEmpty else { return nil }
        return L("「\(said)」", "\"\(said)\"", lang)
    }

    /// 没写成时给用户看的一句（引擎的错误不往外冒原文）。
    @MainActor static func failureLine(_ error: Error) -> String {
        if let undo = error as? HistoryEngine.UndoError, case .conflict(let zh, let en) = undo { return L(zh: zh, en: en) }
        if error is KeeperNotWiredError { return KeeperBridge.outLine }
        return LedgerWriteGate.failureLine(otherwise: L("没改成，账没动。再跟掌柜说一次试试", "That didn't go through, nothing changed. Try telling the Keeper again"))
    }
}

/// 确认小票的引用盒子（见 `KeeperConfirmSheet.box`）。
final class KeeperProposalBox {
    let proposal: KeeperProposal
    init(_ proposal: KeeperProposal) { self.proposal = proposal }
}

/// `STSheet.keeperConfirm(proposal)` 的视图（总控在 SheetDestinations 里填：`case .keeperConfirm(let p): KeeperConfirmSheet(proposal: p)`）。
struct KeeperConfirmSheet: View {
    /// 确认小票装在一个引用盒子里，视图本身只存一个指针（⚠️ 直接存 `KeeperProposal` 值，实拍弹出时必崩，见 U6-NOTES ⑥-2）。
    private let box: KeeperProposalBox
    var proposal: KeeperProposal { box.proposal }

    @Environment(AppRouter.self) private var router
    @Environment(KeeperBridge.self) private var bridge
    @Environment(\.modelContext) private var context
    @State private var failure: String?

    init(proposal: KeeperProposal) { self.box = KeeperProposalBox(proposal) }

    var body: some View {
        let lang = AppLanguage.current
        let danger = KeeperConfirmModel.isDestructive(proposal)
        let rows = KeeperConfirmModel.lines(proposal)
        STBottomSheet(title: proposal.summary(lang: lang), sub: KeeperConfirmModel.sub(proposal, lang: lang)) {
            if !rows.isEmpty {
                STReceipt(lines: rows)
            }
            if let failure {
                STNote(failure, color: ST.Color.orange)
            }
        } buttons: {
            STButton(L("算了", "Never mind", lang), style: .paper, small: true, expand: true) {
                bridge.cancel(proposal)
                router.dismissSheet()
            }
            STButton(L("好", "OK", lang), icon: danger ? "x" : "check", style: danger ? .orange : .lime,
                     small: true, expand: true) {
                confirm()
            }
        }
    }

    private func confirm() {
        do {
            try bridge.apply(proposal, router: router, context: context)
            router.dismissSheet()
        } catch {
            failure = KeeperConfirmModel.failureLine(error)
        }
    }
}

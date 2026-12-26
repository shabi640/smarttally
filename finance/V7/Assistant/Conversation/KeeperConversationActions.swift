//
//  KeeperConversationActions.swift
//  finance · v7 AI 接口批 · 会话流里的钮接到哪（单元 F5；契约 §2.5、§2.18；B1-NOTES ⑥-2、C1-NOTES ⑦）
//
//  卡片视图只调 `KeeperChatActions.shared` 的六个闭包（⛔ 不碰路由、不写库）；这里把它们接上：
//    approve / decline → 预览存储（按「好 / 付款」那一刻才 `apply` 写库；「算了」什么都不写）
//    edit              → 预填好的进店页（守 busy：开着弹层 / 正在进店页上就不跳）
//    undo              → `AssistantPreviewStore.undoStub`：这次办成记下的全部回执倒序 `HistoryEngine.undo`（同 52 屏那一行，你按的 = `.me`；
//                        不经模型、不经预览；FX-B · R1-3；动手前整组预问、撤不了照实说，FX-E）
//    perform           → `.say` 当作下一句、`.retry` 原地重试、`.consent` 再摆同意卡；其余（去某页 / 某频道 / 弹层 / 那一天）转给展示出口
//    answerConsent     → 记下答复，接着办押着的那句
//    turnOnCloud       → 点的是哪一颗「让掌柜联网」就作用在那一颗押着的那一句上（第四轮 W7 · 审查清单 B12）
//  ⚠️ 要和 `keeper.conversation = …` 一起接、赶在第一句话之前（A3-NOTES ⑥-2：桥只在没有会话编排时把这几个闭包接到老路）。
//

import Foundation
import SwiftData

extension KeeperConversation {

    /// 把会话流里所有的钮接到这一只会话编排上（`RootComposition.wire` 调一次；单测传自己的一份 `KeeperChatActions`）。
    func install(on actions: KeeperChatActions? = nil, router: AppRouter, context: ModelContext) {
        let actions = actions ?? .shared
        if services.presenter.router == nil { services.presenter.router = router }
        actions.approve = { [weak self] previewID in
            _ = self?.approve(previewID)
        }
        actions.decline = { [weak self] previewID in
            _ = self?.services.previews.decline(previewID)
        }
        actions.edit = { [weak self, weak router] previewID in
            guard let self, let router, !self.services.presenter.isBusy,
                  let route = self.services.previews.editRoute(previewID) else { return }
            router.pushCarried(route)       // 「改一下」开的进店页：两格时开在 App 格（Duo 契约 §3.2，G1-3）
        }
        // 回执卡的「撤销」撤这次办成记下的全部回执（顺手学的规则、一次改几样的后几样），后记的先撤；没撤完照实追加一行（FX-B · R1-3）。
        // 动手前整组预问、撤不了照实说，话落在这一只会话编排自己的那段会话流里（FX-E）。
        let previews = services.previews
        let chat = self.chat
        actions.undo = { recordID in
            _ = previews.undoStub(recordID, context: context, chat: chat)
        }
        actions.perform = { [weak self, weak router] target in
            guard let self, let router else { return }
            switch target {
            case .say(let text):
                Task { await self.submit(text, router: router, context: context) }
            case .retry(let text):
                Task { await self.retry(text, router: router, context: context) }
            case .consent:
                self.offerConsent(router: router, context: context)
            case .route, .channel, .sheet, .ledgerDay:
                self.services.presenter.follow(target)
            }
        }
        actions.answerConsent = { [weak self, weak router] card, granted in
            guard let self, let router else { return }
            Task { await self.answerConsent(card, granted: granted, router: router, context: context) }
        }
        actions.turnOnCloud = { [weak self, weak router] block in
            guard let self, let router else { return }
            self.offerConsent(for: block, router: router, context: context)
        }
    }
}

//
//  MockupScreensAIX1.swift
//  finance · v7 AI 接口批 · 补漏单元 X1 的自检屏（稿图没有这一屏）
//
//  `47-delete-aa`：14 = 夹具里 11.22 那张 AA（Nando's 我的那份 £24，`IDs.aaMine`）→ 47 删掉这张小票。
//  夹具里这张挂着三张欠条：阿明 £24、小周 £24 没还过（一起删），Sam 已经还清（留着）—— 后果单子上那两行就是这三个人。
//  其余照 `47-del-entry` 的 prepare（种上电力，单子上有电力那一行）。
//

import Foundation
import SwiftData

enum MockupScreensAIX1 {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "47-delete-aa") { router, context in
            try? MockupFixture.seedPowerPlan(context: context)
            router.push(.receipt(MockupFixture.IDs.aaMine))
            router.present(.deleteEntry(MockupFixture.IDs.aaMine))
        },
    ]
}

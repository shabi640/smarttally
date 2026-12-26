//
//  MockupScreensSG.swift
//  finance · v7 设置 › 快捷指令 —— 实拍 / 深链 `mock/<id>` 用的 prepare（契约 §3「屏幕注册表」）
//
//  稿图 206 / 207（第八轮 2026-11-18，screens.html scPage）：
//  · `206-shortcuts-shot`  截图记账（focus = .scan）；
//  · `207-shortcuts-pay`   刷卡记账（focus = .wallet，快捷指令磁贴来的样子）。
//  进法同设置的其它子页：设置的正门在掌柜频道 ⇒ 先 `go(.keeper)`、回根页，再 push 设置、再 push 这一页（返回钮写「‹ 设置」）。
//

import Foundation

enum MockupScreensSG {
    static let screens: [MockupScreen] = [
        MockupScreen(id: "206-shortcuts-shot") { router, _ in
            open(router, focus: .scan)
        },
        MockupScreen(id: "207-shortcuts-pay") { router, _ in
            open(router, focus: .wallet)
        },
    ]

    @MainActor
    private static func open(_ router: AppRouter, focus: ShortcutsGuideFocus) {
        router.go(.keeper)
        router.popToRoot()
        router.push(.settings)
        router.push(.shortcutsGuide(focus))
    }
}

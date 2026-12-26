//
//  MockupScreenRegistry.swift
//  finance · v7 导航壳（P1-N 建骨架，契约 §3「屏幕注册表」）
//
//  ⚠️ **这份由总控维护**：屏幕组在自己的目录放 `MockupScreens<组>.swift`
//     （`enum MockupScreensU1 { static let screens: [MockupScreen] = [ … ] }`），总控合流时把它拼进下面的 `all()`。
//     屏幕组⛔ 不直接改这份。
//
//  `-v7Screen <id>`（实拍 / 调试）与深链 `paylog://mock/<id>` 都走 `run(id:router:context:)`：
//  壳出现后（引擎装好之后）查这张表、执行那一屏的 `prepare`（push / present / show、需要的话补这一屏特有的数据）；
//  找不到就打一行警告、停在街区。id = 稿图文件名去掉 `-dark/-light`（例：`01-street`、`16b-settings-more`）。
//  ⛔ 只在夹具模式或 DEBUG 构建里跑（`isAllowed`，AI 接口批 fix10）：正式构建里整条 `paylog://mock/…` 无操作。
//

import Foundation
import SwiftData

struct MockupScreen {
    let id: String
    let prepare: @MainActor (AppRouter, ModelContext) -> Void
}

enum MockupScreenRegistry {

    /// 全部屏（总控维护：U1.screens + U2.screens + …；合流一组就去掉那一行的注释）。
    static func all() -> [MockupScreen] {
        let groups: [[MockupScreen]] = [
            MockupScreensU1.screens,        // 01 02 03 04 05 25 26 49（U1 街区）
            MockupScreensU2.screens,        // 06 07 08 14 18 19 39 40 47 58 60 64 237（U2 进店与小票）
            MockupScreensU3.screens,        // 09 22（U3 告示与东西）
            MockupScreensU4.screens,        // 10 11 31 51 63（U4 账本）
            MockupScreensU5.screens,        // 12 13 24 29 30 32 33 34 36 41（U5 店）
            MockupScreensU6.screens,        // 15 52 57 59 + 自检（U6 掌柜与规则）
            MockupScreensU7.screens,        // 16 16b 35 61 62 72（U7 设置；25 在 U1）
            MockupScreensU8.screens,        // 20 37 42 43 44 45 46 48（U8 钱庄）
            MockupScreensU9.screens,        // 27 28 38 50 + 28-bill-new（U9 固定账单；49 在 U1）
            MockupScreensU10.screens,       // 65 66 67 68 + 自检（U10 鞋盒与保修）
            MockupScreensU11.screens,       // 53 54 55 56（U11 新手引导）
            MockupScreensW.screens,         // 69 70 71（W 小组件画廊）
            MockupScreensAI.screens,        // 73–92 + 自检（AI 接口批：各单元各自一份，聚合在 Screens/Keeper/Chat/MockupScreensAI.swift）
            MockupScreensDuo.screens,       // 147–165 175–184 226–236（41 屏，iPhone Duo · D7a；只在 Duo 那台上拍）
            MockupScreensSG.screens,        // 206 207（设置 › 快捷指令，第八轮）
            MockupScreensRestore.screens,   // 213 214 215 215b 216 217 217b 218 219 220 222 223（设置 › 从备份恢复，设计第 21 件；222 / 223 要带 -v7ForceDegraded 1）
        ]
        return groups.flatMap { $0 }
    }

    /// 按 id 找（大小写敏感，id 就是稿图名）。同一个 id 注册了两次以先注册的为准（DEBUG 下打警告）。
    static func screen(id: String, in screens: [MockupScreen]) -> MockupScreen? {
        let hits = screens.filter { $0.id == id }
        #if DEBUG
        if hits.count > 1 { print("⚠️ MockupScreenRegistry：\(id) 注册了 \(hits.count) 次，用第一个") }
        #endif
        return hits.first
    }

    /// 稿图屏能不能跑：只在夹具模式（`-v7Fixture mockup`，内存库）或 DEBUG 构建里（AI 接口批 fix10 · 规格 §10 第 1 条）。
    /// ⚠️ 好几屏的 prepare 直接写库（24-newshop 删店、13 / 41 等插假小票、65 / 66 插带「税」的假小票）；
    /// 正式构建里任何能打开 URL 的东西（网页、别的 App、二维码）原来一条 `paylog://mock/<屏>` 就能让它们往真库里写。
    static func isAllowed(fixture: Bool, debugBuild: Bool) -> Bool { fixture || debugBuild }

    /// 这个进程里的判定（夹具看启动参数，和 `SharedModelContainer.isMockupFixture` 同源）。
    static var isAllowedHere: Bool {
        #if DEBUG
        let debugBuild = true
        #else
        let debugBuild = false
        #endif
        return isAllowed(fixture: V7LaunchOptions.isMockupFixture, debugBuild: debugBuild)
    }

    /// 执行那一屏的 prepare。找不到 ⇒ 打警告、什么都不动（壳停在街区），返回 false。
    /// 不在夹具 / DEBUG（`allowed == false`）⇒ 一样什么都不动、返回 false（深链 `paylog://mock/…` 与 `-v7Screen` 都走这里）。
    @MainActor @discardableResult
    static func run(id: String, router: AppRouter, context: ModelContext,
                    screens: [MockupScreen] = MockupScreenRegistry.all(),
                    allowed: Bool = MockupScreenRegistry.isAllowedHere) -> Bool {
        guard allowed else {
            print("⚠️ -v7Screen / mock：不在夹具模式也不是 DEBUG 构建，「\(id)」不跑")
            return false
        }
        guard let screen = screen(id: id, in: screens) else {
            print("⚠️ -v7Screen / mock：注册表里没有「\(id)」（现在共 \(screens.count) 屏），停在街区")
            return false
        }
        screen.prepare(router, context)
        try? MockupLongSum.scaleAll(context, afterPrepare: true, dayCloses: false)   // 调试口子（长数）：prepare 新写进库的行
        return true
    }
}

//
//  RestoreDock.swift
//  finance · v7 壳 · 账本没打开时钉在掌柜条上面的那一条去处条（下一版「从备份恢复」，设计答复 `DESIGN-ANSWERS-9` §21-4 / 222 / 223，所有者 11-26 点头）
//
//  账本库没打开（降级，`LedgerStoreHealth.isDegraded`）时，四个频道的根页（街区 / 告示 / 账本 / 掌柜；推进去的子页不出）在掌柜条上面钉一条去处条，
//  点了到「设置 › 从备份恢复」。替掉过渡版「每说一句就在那一轮后面挂一条」（要先说话才出来、人在别的三页看不到）。
//  条本身就是会话流里画去处条的那个现成部件（`KeeperGoStripView`，一个字没改）：标题 = 第 11 句，小字 = 第 12 句的短版（`RestoreBackupCopy`），
//  左边那格图标用 `import`（`KeeperGoStripModel` 本来就有 `icon`，只是换个值，会话流里别的去处条一像素不变）；去处 = `RestoreBackupStrip.target`。
//
//  位置（稿图 222 / 223 的 `.godock`，402 宽的手机上）：
//   · 左 16、右 62（让开右边 46 的竖栏）= 页面内容那一栏（`ST.M.pageLeading` / `pageTrailingWithSpine`），宽 324、高 53；
//   · 下沿离掌柜条上沿 16：街区 / 告示 / 账本三页离屏底 104（= foot 的高），掌柜页那块底色高 112（条抬高了 `KeeperAILabel.barLift`）。
//     条在哪这里就跟到哪（`KeeperAILabel.barBottom`），所以两种页都是「条离底 + 条高 58 + 16」；
//   · 英文小字要是折成两行（现在的短句不会）条往上长，下沿不动。
//  层次：页面内容上面、竖栏和掌柜条下面（在 `StreetShell.chrome` 里是第一个子视图）；弹层出来时和掌柜条一样被暗幕盖住（弹层层在 chrome 之上）。
//  键盘起来时不摆，收起来回来（同掌柜条「浮在键盘上」的另一半：这条不浮、直接让位）。
//  页面内容底下多留出「条的高 + 8」：条盖着页面内容的最底下一截，滚到底最后一块不被它挡 —— 靠环境值 `stDockReserve`（壳在频道根页上一处写入，
//  `STPage` 的非 full 页与掌柜页的会话流各读一次；不降级 = 0，布局逐点不变）。
//
//  什么时候出：降级 + 当前频道在根页（栈是空的）+ 不在新手引导里 + 键盘没起来。引导里的 54 / 55 虽然摆着掌柜条，但那是第一次打开的人，
//  引导第一步自己就有「导入备份」，账本没打开时那一步也走「重建」（`OnboardingStartPage`：同一只 `RestoreBackupController`、同一份弹层画法，所有者答题 431 = A），
//  所以不在引导里摆这条（同过渡版：引导里的话不进会话流，也就没有挂条）。
//
//  为什么是单独一个小 View + 壳里只多一个子视图 / 一个 modifier：真机栈只有 1 MB（`paylog-swiftui-type-depth-crash` 那条教训），条件分支包在自己的类型里，
//  壳的 `chrome` / `channelStack` 不多层级。
//

import SwiftUI

enum RestoreDock {

    /// 条的高（稿图量出来的 53；`KeeperGoStripView` 的内边距 11 + 两行字 31 + 11，边框画在内边距里）。
    static let height: CGFloat = 53
    /// 页面内容和条之间多留的一截。
    static let contentGap: CGFloat = 8
    /// 条出着的时候页面内容底下多留多少（条的高 + 8 = 61）。
    static let reserve: CGFloat = height + contentGap
    /// 条的下沿离掌柜条上沿多远。
    static let aboveBar: CGFloat = 16
    /// 左右留白：照页面内容那一栏（左 16、右 62 让开竖栏）。
    static let leading: CGFloat = ST.M.pageLeading
    static let trailing: CGFloat = ST.M.pageTrailingWithSpine
    /// 界面测试用的无障碍标识。
    static let identifier = "restoreBackup.dock"

    /// 条的下沿离屏幕底多远，给的是掌柜条现在离底多少（`KeeperAILabel.barBottom`：街区 / 告示 / 账本 30、掌柜页 38）⇒ 104 / 112。
    static func bottomOffset(barBottom: CGFloat) -> CGFloat {
        barBottom + ST.M.keeperBarHeight + aboveBar
    }

    /// 该不该摆（纯函数，四个条件都要满足）。
    static func isShown(degraded: Bool, onChannelRoot: Bool, inOnboarding: Bool, keyboardUp: Bool) -> Bool {
        degraded && onChannelRoot && !inOnboarding && !keyboardUp
    }

    /// 现在该不该摆（给定键盘高度；单测直接传）。
    @MainActor
    static func isShown(_ router: AppRouter, keyboardHeight: CGFloat) -> Bool {
        isShown(degraded: LedgerStoreHealth.isDegraded,
                onChannelRoot: router.path(for: router.channel).isEmpty,
                inOnboarding: router.onboarding != nil,
                keyboardUp: keyboardHeight > 0)
    }

    /// 现在该不该摆（视图用，读真的键盘）。不降级时根本不去读键盘：视图就不会因为键盘高度变而重算 —— 不降级什么都不变。
    @MainActor
    static func isShown(_ router: AppRouter) -> Bool {
        guard LedgerStoreHealth.isDegraded else { return false }
        return isShown(router, keyboardHeight: STKeyboard.shared.height)
    }

    /// 页面内容底下现在该多留多少：摆着 = `reserve`，没摆 = 0。
    @MainActor
    static func contentReserve(_ router: AppRouter, keyboardHeight: CGFloat) -> CGFloat {
        isShown(router, keyboardHeight: keyboardHeight) ? reserve : 0
    }

    /// 同上，视图用（读真的键盘）。
    @MainActor
    static func contentReserve(_ router: AppRouter) -> CGFloat {
        isShown(router) ? reserve : 0
    }
}

// MARK: - 条本身（壳 `chrome` 里的第一个子视图）

struct RestoreDockView: View {

    @Environment(AppRouter.self) private var router
    @Environment(\.stPane) private var pane

    var body: some View {
        if RestoreDock.isShown(router) {
            KeeperGoStripView(model: RestoreBackupStrip.model())
                .padding(.leading, RestoreDock.leading)
                .padding(.trailing, RestoreDock.trailing)
                .padding(.bottom, RestoreDock.bottomOffset(barBottom: KeeperAILabel.barBottom(router, pane: pane)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .ignoresSafeArea()          // 从屏幕底量（同 foot / 竖栏：钉在屏幕上，不跟键盘走）
                .accessibilityIdentifier(RestoreDock.identifier)
        }
    }
}

// MARK: - 页面内容底下多留的那一截（环境值）

private struct STDockReserveKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    /// 钉在掌柜条上面的条出着时，频道根页内容底下多留的高（`RestoreDock.reserve`）；没出 = 0。只由壳在根页上写（`RestoreDockReserve`）。
    var stDockReserve: CGFloat {
        get { self[STDockReserveKey.self] }
        set { self[STDockReserveKey.self] = newValue }
    }
}

/// 壳挂在频道根页上的一个 modifier：把 `stDockReserve` 写进环境。推进去的子页不在这棵子树里，读到的永远是 0。
struct RestoreDockReserve: ViewModifier {

    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.environment(\.stDockReserve, RestoreDock.contentReserve(router))
    }
}

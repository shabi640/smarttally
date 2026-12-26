//
//  DraftHandoffIntent.swift
//  finance
//
//  把「在 App 里改」这条交接**从 URL 换成 intent 接力**。
//
//  ⚠️ 为什么不能再用 `OpenURLIntent(paylog://draft?s=…)`（实证，别再改回去）：
//  `OpenURLIntent` 只放行 http/https 一类，自订 scheme 被 LinkServices **硬拒**：
//      LNURLLaunchRequestErrorDomain Code=1
//      "The provided URL scheme `paylog` is unsupported; launch is prohibited"
//  屏幕上是一个系统红字弹窗，整条快捷指令**报失败** —— 比静默失败还难看。
//  正确姿势是把 opensIntent 换成自家的、`openAppWhenRun = true` 的 AppIntent，
//  token 走 `@Parameter`（顺带把「token 出现在会被系统记录的 URL 里」这个隐患也消掉了）。
//
//  ⚠️ `paylog://` scheme 本身**保留**：控制中心原生控件与手工调试仍走
//  `ContentView.handleDeepLink`。它只是不再当 intent 之间的交接通道。
//

import AppIntents
import Foundation

/// 内部接力：把 App 拉到前台，并告诉它「有一份草稿等着弹出来」。
///
/// 它是 `SmartLedgerImageIntent` 返回值里的 `opensIntent`，用户在快捷指令里
/// **看不到也搜不到**（`isDiscoverable = false`）—— 所以标题写什么都不影响谁的快捷指令。
struct OpenDraftHandoffIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Draft in Smart Tally"

    /// 系统据此把 App 拉到前台（实证：`didForeground: YES`）。
    ///
    /// ⚠️ 这里用的是 iOS 26 起标记为 deprecated 的 `openAppWhenRun` 而不是
    /// `supportedModes = .foreground(.immediate)`：**因为前者是这条路上唯一被实测跑通过的写法**
    /// （编译产物元数据里两者都落成 `openAppWhenRun: true`，等价）。要换成 `supportedModes`
    /// 请先在备用机上重跑一次「快捷指令 → 在 App 里改 → App 弹出表单」，别只看编译过。
    /// 实现协议里一个 deprecated 的要求不会产生警告（`OpenQuickAddIntent` 一直是这么写的）。
    static var openAppWhenRun: Bool = true

    /// 内部接力，不进快捷指令库、不进 Siri、不进聚焦。
    static var isDiscoverable: Bool = false

    /// ⚠️ 只放一个 UUID，不放商户名/金额 —— 与 `paylog://draft?s=…` 时代同一条底线。
    @Parameter(title: "Session") var session: String

    init() {}
    init(session: String) { self.session = session }

    @MainActor
    func perform() async throws -> some IntentResult {
        // 这一次 perform **可能跑在一个全新的进程里**（原进程在后台被回收/崩掉了），
        // 那时 `DraftEditStore.shared` 是空的 —— 草稿由落盘槽负责，这里只负责举手。
        //
        // ⚠️ `handOff` 里那条「消费是终局的」守卫是**必需**的，别绕开它直接写 `pending`：
        //    实测这一次 perform 常常**晚于** `ContentView` 的进前台 drain（面包屑顺序
        //    ⑥ 早于 ⑦），那时槽已经被消费、表单已经弹出来了；再装填一次的后果是
        //    用户保存完、表单一关，同一张预填表单又弹一遍（详见 `consumedTokens`）。
        DraftHandoffRouter.shared.handOff(token: session,
                                          draft: DraftEditStore.shared.session(session)?.handoffDraft)
        // ⑦ **刻意排在 ⑥（`ContentView.drainHandoff()`）后面**（2026-08-25 重排，原来这里是
        // ⑥、那边是 ⑦ —— 编号台账在 `LedgerDiagnostics`）：编号按**因果序**写，而这一句
        // 在因果上就是末位 —— 草稿早在落盘槽里，交付由 drain 完成，这次 perform 只是举手；
        // 上面那条实测顺序说的正是它常常来晚，来晚那次还会被 `consumedTokens` 吃成空操作。
        LedgerDiagnostics.step("⑦ 交接已被 App 接手")
        return .result()
    }
}

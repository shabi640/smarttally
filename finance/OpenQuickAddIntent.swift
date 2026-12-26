//
//  OpenQuickAddIntent.swift
//  finance
//
//  控制中心「记一笔」控件点击后运行的 intent：打开 App 并弹出手动记账表单。
//
//  ⚠️ 这个文件需要**同时**加入主 App target 和 Widget Extension target 的
//  成员资格（在 Xcode 右侧 File Inspector 的 Target Membership 里两个都勾上），
//  否则控件那边引用不到它。
//

import AppIntents
import Foundation

struct OpenQuickAddIntent: AppIntent {
    // ⚠️ **元数据一律英文**，和 `SmartLedgerImageIntent` / `FinanceAppShortcuts.swift`
    // 文件头是同一条约定：快捷指令 App、控制中心、Siri、聚焦显示的就是这两行，而它们
    // 由系统在 App 启动前抽取（`isDiscoverable = true`，编译产物
    // `Metadata.appintents/extract.actionsdata` 里能看到），那时读不到
    // `@AppStorage("appLanguage")` —— 所以走不了 `L()`，目标用户是欧洲用户就写英文。
    // 这个 intent **没有参数**，`title` 只是显示标签，改它不会让谁已配好的快捷指令
    // 变成「需要修复」（那种风险只来自改参数签名）。
    static var title: LocalizedStringResource = "Log Expense by Hand"
    // searchKeywords 是新用户在快捷指令的动作搜索框里能打出来的那些词。
    // 元数据改成英文真名的那一提交里，`SmartLedgerImageIntent` 补了关键词、这里漏了 ——
    // 于是这个动作的中文抓手一个不剩：动作名是 "Log Expense by Hand"、分组名走 bundle
    // 显示名（Smart Tally），照着设置页一步步做的中文用户搜「记账」什么都搜不到。
    // 关键词不属于参数签名，改它不会让已配好的快捷指令变「需要修复」（同上一段的理由）。
    // SDK 签名已核实（本机 iPhoneOS26.5.sdk）：
    // AppIntents.swiftinterface:867 `init(_:categoryName:searchKeywords:)`，两个参数都有默认值。
    static var description = IntentDescription(
        "Opens Smart Tally and brings up the manual entry form.",
        searchKeywords: ["Smart Tally", "manual", "expense", "记账", "记一笔"])

    // 必须打开 App —— 手动表单是 App 内的 UI。
    static var openAppWhenRun: Bool = true
    // widget extension 里同一份源码会被再抽取一次元数据（实证：appex 的
    // Metadata.appintents 里出现了本 intent）——不加条件会在快捷指令动作列表里出现两次。
    #if PAYLOG_WIDGET_EXT
    static var isDiscoverable: Bool = false
    #else
    static var isDiscoverable: Bool = true
    #endif

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        // ⚠️ 这里原来是 `.result(opensIntent: OpenURLIntent(URL(string: "paylog://add")!))`。
        // 换掉的理由见 `DraftHandoffIntent.swift` 文件头：`OpenURLIntent` 不放行自订
        // scheme（`LNURLLaunchRequestErrorDomain Code=1 … launch is prohibited`）。
        // `openAppWhenRun = true` 本来就会把 App 拉到前台，表单由 App 侧的
        // `ContentView.drainHandoff()` 弹出来，中间不再经过任何 URL。
        // `paylog://add` 这条深链**没有删**：控制中心原生控件与调试入口还在用它。
        DraftHandoffRouter.shared.handOffQuickAdd()
        return .result()
    }
}

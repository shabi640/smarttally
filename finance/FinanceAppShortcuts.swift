// 文件名: FinanceAppShortcuts.swift
import AppIntents

/// 📱 App 对外可发现的动作有六个，但**磁贴注册四块**（下面 1、2、3 和 6）：
///   1. 图片添加 —— 截图/小票 → 版面 OCR → AI 提取（推荐主力）
///   2. 手动添加 —— 打开 App 弹手动记账表单（AI 不可用或补记旧账时用）
///   3. 一句话记账 —— 「Starbucks 4.50」→ 端侧抽取 → 确认 → 入库
///      （LogSentenceIntent.swift，2026-08-18 R-F 新增）
///   4.（可发现、**不注册磁贴**）Log Wallet Transaction —— 「钱包」个人自动化专用的
///      静默入库动作（LogWalletTransactionIntent.swift）。不注册的理由：
///      它的 isDiscoverable 默认就是 true，自动化编辑器的动作搜索里已经找得到，
///      这就够了；而 AppShortcut 磁贴 / Siri 短语是给「用户主动触发」的动作准备的 ——
///      这个动作只该被刷卡自动触发，手动跑一个 Amount 没接线的它只会得到一条报错。
///   5.（可发现、**不注册磁贴**）Turn a Module On or Off —— 模块可见性开关
///      （ToggleModuleIntent.swift，2026-08-18 R-G 新增）。⛔ 不注册的理由用的是
///      **同一条判据的另一半**：磁贴是给「用户主动、**反复**触发」的动作准备的，
///      而一个模块一辈子被打开一次 —— 常驻磁贴等于拿主屏一个永久的位置换一次性的动作。
///      它在快捷指令编辑器里照样搜得到，也照样能被别的快捷指令/自动化编排
///      （「工作 Focus 打开时开某个模块」）。
///      ⚠️ 这条会随事实变：模块变成十几个、用户开始按情境来回切两套时，它就变成
///      高频主动作，那时该注册。
///   6.（可发现、**注册磁贴**）Set Up Wallet Logging —— 打开 App 里「设置 › 快捷指令」引导页、
///      停在刷卡记账那一段（OpenShortcutsGuideIntent.swift，2026-11-18 新增）。见下面的补充。
///
/// 🆕 **第四块磁贴「Set Up Wallet Logging」（2026-11-18 所有者定的）**：上面第 4 条的结论不变 ——
///    钱包记账动作（Log Wallet Transaction）本身仍然**不上磁贴**。磁贴里放的是另一个只负责
///    「打开 App 里的设置步骤」的小动作：用户主动点、点完就有事发生（App 打开、停在刷卡记账那一段），
///    不像手动跑记账动作那样会得到一条没接线的报错。
///
/// ⭐ **第 3 条为什么注册磁贴、而第 4 条不注册**（2026-08-18 R-F 的裁定，判据就是上面
///    那句话）：一句话记账**只可能由用户主动触发** —— 它的整个价值就是「不用打开 App
///    就能记一笔」，而这件事非得有个说得出口的口令（Siri）或一颗点得到的磁贴不可。
///    ⚠️ 它有一个 String 参数：磁贴/口令里**不插值那个参数**（`\(\.$x)` 只对
///    AppEnum/AppEntity 成立），空着跑时 AppIntents 会用 `requestValueDialog`
///    当场问「What did you spend?」——那正是想要的形态。
///
/// 内部接力用的 `OpenDraftHandoffIntent` 与 `OpenSavedTransactionIntent`
/// （都 isDiscoverable=false）不在这里注册，也不该单独出现在快捷指令库里。
/// ⚠️ 成功卡片「修改」按钮 2026-08-30 起走后者（原来那句「另走
/// `OpenURLIntent(paylog://edit)`、随 `.card` 档休眠」已被真机双重证伪：
/// 卡片在 `.list` 档的结果位真实渲染，而 OpenURLIntent 被 LinkServices 静默拒 ——
/// 真机缺陷 #1，机制见 `OpenSavedTransactionIntent` 的注释）。
/// ⚠️ 别再写旧名 OpenEditTransactionIntent —— 那个类型 2026-07-20 作为死代码删了。
///
/// ⚠️ **这里的文案是元数据，不是 App 内文案，所以不走 `L()`。**
/// `shortTitle` / `phrases` 由系统在 App 启动前抽取并索引（快捷指令 App、控制中心、
/// Siri、聚焦都读它），那时读不到 `@AppStorage("appLanguage")`。
/// 1.0 首发注册英文短语；短语本地化在后续版本再做。
struct FinanceAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // ① 图片添加
        AppShortcut(
            intent: SmartLedgerImageIntent(),
            phrases: [
                "Scan a receipt in \(.applicationName)",
                "Log a payment in \(.applicationName)"
            ],
            shortTitle: "Scan & Log",
            systemImageName: "camera.viewfinder"
        )

        // ② 手动添加
        AppShortcut(
            intent: OpenQuickAddIntent(),
            phrases: [
                "Add an expense in \(.applicationName)",
                "Log it by hand in \(.applicationName)"
            ],
            shortTitle: "Log by Hand",
            systemImageName: "square.and.pencil"
        )

        // ③ 一句话记账
        AppShortcut(
            intent: LogSentenceIntent(),
            phrases: [
                "Log a spend in \(.applicationName)",
                "Add a transaction to \(.applicationName)"
            ],
            shortTitle: "Log by Sentence",
            systemImageName: "text.bubble"
        )

        // ④ 打开刷卡记账的设置步骤（2026-11-18；记账动作本身不上磁贴，见文件头）
        AppShortcut(
            intent: OpenShortcutsGuideIntent(),
            phrases: [
                "Set up Wallet logging in \(.applicationName)",
                "Set up card payment logging in \(.applicationName)"
            ],
            shortTitle: "Set Up Wallet Logging",
            systemImageName: "wallet.pass"
        )
    }
}

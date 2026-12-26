//
//  LedgerDiagnostics.swift
//  finance
//
//  记账链路的「上一次跑成什么样」面包屑。
//
//  为什么需要它：快捷指令里的 intent 是**没有界面**的，失败或走错分支时用户只看到
//  「什么都没发生」。而 `print()` 只有在 App 被 Xcode 调试器附着时才看得到 ——
//  从控制中心触发的那次运行恰恰不是。于是「卡片没弹出来」这种问题在真机上完全没法定位：
//  分不清是 OCR 挂了、AI 挂了、走了别的确认档位、还是卡片渲染不出来。
//
//  这里把每一步写进 UserDefaults，设置页直接显示出来。不需要接电脑、不需要 Console.app。
//
//  ⚠️ 只记**结构性**信息（步骤名、形态、分层、错误类型）。不记商户名、不记金额 ——
//  UserDefaults 会进 iTunes/iCloud 备份，账本内容不该往那里漏。
//

import Foundation
import os

enum LedgerDiagnostics {

    private static let key = "lastLedgerRun"
    /// 「这台设备真的跑过一次完整记账链路」。首屏指路牌靠它决定还要不要出现
    /// （`TransactionListView`）。刻意**独立于** `last`：面包屑只留最近一次、还能被
    /// 设置页一键清空，拿它当「跑过没有」的判据，清一次日志指路牌就复活了。
    /// ⚠️ 名字是跨文件契约，和 `@AppStorage("ledgerFlowEverRan")` 必须一字不差。
    private static let everRanKey = "ledgerFlowEverRan"
    private static let logger = Logger(subsystem: "personal.finance", category: "ledger")

    /// 作用域静音：`true` 时 `step`/`finish` 一个字都不写（`begin` 不受影响 ——
    /// 它本来就该显式重置一次记录）。
    ///
    /// 为什么需要：这块面板记的是「**快捷指令**上一次跑成什么样」，而相册补账
    /// （`PhotoBackfillPipeline`）内部也会调到 `ReceiptOCR` 的 step。`step` 只认
    /// 「有没有最近一次记录」、不看它收没收场 —— 于是补账的日志被追加进快捷指令
    /// 上一条**已经收场**的记录里：实测跑一次快捷指令（6 步、收场「已保存」）之后
    /// 连做 3 次相册补账，steps 变 15 条、outcome 还是「已保存」、startedAt 一秒没动。
    ///
    /// 为什么不加「已收场就不再追加」的全局护栏：`DraftEditIntents.swift:243` 之后的
    /// ④a/④e 两条**刻意**排在 finish 之后，PROJECT.md §0 那整段卡片调查就靠它们取证。
    ///
    /// 为什么是 `@TaskLocal` 而不是 `@MainActor static var`：`step` 有一半调用点在
    /// 非隔离的 async 上下文里（`ReceiptOCR.recognize` / `deepRead`），加 `@MainActor`
    /// 直接编译不过（"main actor-isolated static property can not be referenced from a
    /// nonisolated context"）。任务局部值顺着 await 链自然传进去，静音只作用于这一条
    /// 管线的任务树 —— 同时跑的快捷指令一条面包屑都不会少，也不需要手写 defer 复位。
    @TaskLocal static var isMuted = false

    struct Record: Codable {
        var startedAt: Date
        var steps: [String]
        var outcome: String?

        var summary: String {
            steps.joined(separator: "\n")
        }
    }

    /// 一次记账开始。会覆盖上一次的记录 —— 我们只关心最近这次。
    static func begin() {
        var record = Record(startedAt: Date(), steps: [], outcome: nil)
        record.steps.append("① 开始")
        write(record)
        // 「跑过一次」是**不可逆**的事实，写死在这里而不是让界面去推断：
        // 只有真正的记账链路（快捷指令）会调 begin，相册补账全程静音、不写这一笔。
        UserDefaults.standard.set(true, forKey: everRanKey)
        logger.info("🧾 ledger run started")
    }

    // MARK: - 编号台账（加新步骤前先读这张表）
    //
    // 面包屑前面那个圈号是**读序**，不是 ID —— 它只服务一件事：设置页
    // 「拷贝诊断详情」拷出来的那份日志，要能被人从上往下读懂因果。两条纪律：
    //
    // ① **圈号是主干、字母是同一阶段的分支或子步**（②a 字形改写、③c AI 编的日期被丢弃、
    //    ④a~④g 卡片档…）。同一个号下的几支往往是**互斥结局**（② 的「OCR 失败 /
    //    没识别到文字 / 完成」就是三选一），那不是撞号。⛔ 别拿号当身份：
    //    真要认某一步，认它的文案（`SettingsView.diagnosticsOutcome` 就是这么认的）。
    // ② **号序必须等于因果序**。撞号和倒序都会让读日志的人得出错误的因果 ——
    //    2026-08-25 修掉的那次就是：⑦ 同时被「草稿已在 App 里打开」和「成功卡片 body
    //    被求值了」占着，而它又常常排在 ⑥ 前面。（⛔ 别在这里写 PROJECT.md 的
    //    §7-N 条目号：那是一个 markdown 有序列表的序号，销一条号后面全体前移。）
    //
    // 今天的分配（判据 = `grep -rn 'LedgerDiagnostics\.step("[①-⑳]' finance/`；
    // 本表**只写文件名不写行号**，行号会漂）：
    //
    //     ①   开始 ················· 本文件 `begin()`
    //     ①b  财政 QR 命中 ·········· `Services/ReceiptOCR`
    //     ②   OCR（三支互斥结局）···· `SmartLedgerImageIntent`
    //     ②a  字形档（四支计数）····· `Services/ReceiptOCR`
    //     ②b  拒绝闸门 ·············· `SmartLedgerImageIntent`
    //     ③   AI（成功 / 降级两支）·· `SmartLedgerImageIntent`
    //     ③a  币种票（两支）········· `SmartLedgerImageIntent`
    //     ③b  ⚠️ **两个主**：币种改判（`SmartLedgerImageIntent`）＋规则未写入
    //         （`TransactionConfirmationFlow`）。后者发生在**落库之后**（`saveAndFinish`
    //         第 3 步「规则表」的 catch），和 ③ 这一阶段（AI 提取）根本不是一件事；
    //         今天无害（两条文案完全不同、不会被读错），⛔ 但别照它再挂新号
    //     ③c  AI 编的日期被丢弃 ····· `SmartLedgerImageIntent`
    //     ③d  分类默认值取自你的规则 · `SmartLedgerImageIntent`
    //     ③e  上标还原的反向候选 ···· `SmartLedgerImageIntent`
    //     ④   即将请求确认 ·········· `SmartLedgerImageIntent`
    //     ④N  列表档每一轮（四支）···· `SmartLedgerImageIntent`（源码写作 `④\(rounds)`）
    //     ④a  卡片 perform 被调用了 · `DraftEditIntents`
    //     ④b  卡片拿不到会话 ········ `DraftEditIntents`
    //     ④c  卡片已构造 ············ `DraftEditIntents`
    //     ④d  卡片 body 被求值了 ···· `DraftConfirmCard`
    //     ④e  卡片重画成「已保存」··· `DraftEditIntents`
    //     ④f  交接已发出 ············ `DraftEditIntents`（卡片上那颗「在 App 里改」）
    //     ④g  成功卡片 body 被求值了 · `TransactionSnippetViews`
    //     ④h  修改按钮交接已发出 ····· `DraftEditIntents`（成功卡片上那颗「修改」）
    //     ⑤   确认框返回了 ·········· `SmartLedgerImageIntent`
    //     ⑥   草稿已在 App 里打开 ··· `ContentView.drainHandoff()`
    //     ⑥a  打开已保存那一笔（两支互斥结局）· `ContentView`（drainEditHandoff 那条线）
    //     ⑦   交接已被 App 接手 ····· `DraftHandoffIntent.perform()`
    //
    // ⭐ **④g 与 ⑥/⑦ 是 2026-08-25 重排来的**（原来是「⑦ 成功卡片」「⑥ 接手」「⑦ 打开」，
    // 两条 ⑦ 撞在一起、而 ⑦ 又常常排在 ⑥ 前面）：
    // · **④g**：这一条的用途是给 ④d 当**对照组**（两张卡都不被求值 ⇒ 是宿主一律不画
    //   snippet，不是确认卡片自己的问题）。既然是对照组，它就该和 ④d 同族、
    //   紧挨着读，而不是跑到主干末尾去占一个 ⑦。
    // · **⑥/⑦ 对调**：编号记的是**因果序**，不是两个进程的墙钟序。落盘槽是 intent
    //   在 `return .result(opensIntent:)` **之前**写好的，所以「落盘 → 交付草稿」这一段
    //   是硬顺序；而 `OpenDraftHandoffIntent.perform()` 只负责举手，实测里它**常常**
    //   晚于 App 进前台的 drain（E2E 取证见 `DraftHandoffRouter.consumedTokens` 注释）。
    //   真正把草稿交到用户面前的永远是 drain（⑥），迟到的那次举手（⑦）会被
    //   `consumedTokens` 吃成空操作。⇒ ⑥ 在前是对的；哪天 perform 抢先，
    //   面板上先出 ⑦ 也只是说明那一次的墙钟序反了，交付方仍是 ⑥。
    //
    // ⭐ **④h / ⑥a 是 2026-08-30 修「成功卡片修改按钮」真机缺陷时加的一对**：
    //   ④h 撒在按钮 intent 的 perform（= 交接**发出**了），⑥a 撒在 App 侧
    //   打开/找不到那一刻（= 交付段）。有这一对才分得清「按了没反应」到底是
    //   「按钮的 intent 根本没跑」（面板上只有 ④a/④e/④g 的重画）还是
    //   「发出了但 App 没接住」（有 ④h、无 ⑥a）—— 修前那次取证正是靠
    //   「四组重画、零交接」定的案。号序仍等于因果序：④h 收在卡片档一族末尾，
    //   ⑥a 挂在 ⑥ 的交付段下当分支。

    /// 记一步。`detail` 只能是结构性信息，不要放账本内容。
    ///
    /// ⚠️⚠️ **面包屑不随语言重译，这是裁定不是欠账**（2026-08-25 裁定：维持现状）。
    /// `detail` 是**写入那一刻**就定型的中文字面串，切到 English 之后历史步骤仍是中文。
    /// 三条理由，**后两条能在代码里当场查到**：
    /// ① **它是日志不是文案**。步骤记的是「当时发生了什么」，回头把历史行按今天的
    ///    语言设置重写一遍，就是在改一份已经写完的事故记录 —— 排障时最不该动的东西。
    /// ② **下游有个按中文关键词认命的解析器**：`SettingsView.diagnosticsOutcome`
    ///    靠 `outcome.contains(…)` 五个中文词（`交接` / `已保存` / `保存过` / `幂等` /
    ///    `取消`）折出四档本地化状态，认不出就落到最保守的「没有保存」。真让它们跟着
    ///    语言变，英文界面下这份判据全数落空 —— 而那块面板唯一不能犯的错，
    ///    正是把「记上了」报成「没记上」。
    /// ③ **屏上本来就不渲染这份原文**（`SettingsView.diagnosticsRows` 的注释，
    ///    它引的是审计 §1-9）：
    ///    用户看到的是两行本地化状态，原文只走「拷贝诊断详情」那颗按钮，
    ///    而它唯一的去处是贴给开发者。⇒ 「英文用户读到中文」这件事在屏幕上并不发生。
    /// ⭐ **回退法**（真要做的话，只有这一种形状是对的）：**存侧照旧存中文，翻译放读侧** ——
    /// 照 `diagnosticsOutcome` 的样子给 `steps` 也写一张读侧映射表，记录本身一个字不改。
    /// ⛔ **别改成写侧本地化**（`step(L("…","…"))` 或存 key＋参数）：那既撞①②，
    /// 又要给 `finance/` 里 **70** 处 `step(` 调用点逐一配译文（其中 **33** 处带编号前缀、
    /// 多数还带插值），加一条面包屑从此要动四语表。这两个数是 2026-08-25 在 `21e8a4b`
    /// 上用 `grep -rn 'LedgerDiagnostics\.step(' finance/` 实数出来的。
    static func step(_ detail: String) {
        guard !isMuted, var record = last else { return }
        record.steps.append(detail)
        write(record)
        logger.info("🧾 \(detail, privacy: .public)")
    }

    /// 一次记账收场（保存成功 / 取消 / 交接 / 报错）。
    static func finish(_ outcome: String) {
        guard !isMuted, var record = last else { return }
        record.outcome = outcome
        record.steps.append("✓ \(outcome)")
        write(record)
        logger.info("🧾 finished: \(outcome, privacy: .public)")
    }

    static var last: Record? { last(UserDefaults.standard) }

    /// 同 `last`，但 defaults 可注入（2026-09-01 B1-10：注册表那条 `diagnosticsClear`
    /// 的 preview 要在**注入 defaults** 的单测里读得到面包屑）。
    /// ⚠️ 纯附加：`last` 就是它传 `.standard` 的那一档，⛔ 生产行为一个字节没变。
    static func last(_ defaults: UserDefaults) -> Record? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    /// ⚠️⚠️ **只 removeObject 面包屑那一个 key，⛔ 不碰 `ledgerFlowEverRan`** ——
    /// 整段理由在设置页那颗「清除」按钮旁边（清掉那个 key 会让首页「还没开启极速记账」
    /// 的指路牌莫名复活，而用户没有任何办法把它和刚按下的这颗按钮联系起来）。
    /// ⭐ 2026-09-01 B1-10 起 AI 也走**这一句**（`CapabilityKey.diagnosticsClear`）——
    /// ⛔ 那条能力的 `apply` 不许自己去 removeObject，正是为了让这条纪律只有一处实现。
    static func clear(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }

    private static func write(_ record: Record) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

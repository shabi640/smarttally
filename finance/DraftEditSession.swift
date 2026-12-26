//
//  DraftEditSession.swift
//  finance
//
//  确认过程中「用户改到一半」的那份草稿住在哪里。
//
//  为什么需要一个 store 而不是把数据塞进 intent 参数：
//  确认卡片上的每个按钮都是一个独立的 AppIntent，点一下就是一次全新的 perform()。
//  按钮之间没有共享内存，卡片本身也是无状态的（系统会反复重新渲染它）。
//  所以「当前改到什么样了」必须存在进程里，卡片和按钮之间只传一个 token。
//
//  ⚠️⚠️ 这个类依赖一个工程事实：**凡是碰这个 store 的 AppIntent 都只编在主 App target**。
//  今天成立（2026-08-24 R-AI 核实并收窄措辞 —— 工程早已是 5 个 target：app / unit-test /
//  ui-testing / PayLogWidgetExtension / PayLogNotificationContent，⛔ 别再抄旧句「只有三个」）：
//  碰 `DraftEditStore` 的那几个 intent（`SmartLedgerImageIntent` / `DraftEditIntents` 全家 /
//  `DraftHandoffIntent` / `LogSentenceIntent`）都**不在** widget 的 membershipExceptions 里
//  （pbxproj 的 exception set 是权威清单）。唯一编进扩展的 `OpenQuickAddIntent` 可在扩展
//  进程执行，但它只写 `DraftHandoffRouter` 的 App Group 槽、不碰本 store。
//  将来若把上面任何一个 intent 勾进扩展 target，这个 store 会当场失效
//  （两个进程各有一份空的 sessions），必须改走 App Group + 共享文件。改 membership 的人请先读这段。
//
//  ⚠️⚠️ 上面那条只说了「将来」，漏了**今天就成立**的一半：同进程 ≠ 同一个活着的进程。
//  intent 是在**后台被拉起的** App 进程里跑的，而那个进程随时会死（崩溃 / jetsam /
//  RunningBoard 回收）。取证时当场撞到：intent 跑在 PID 24874，perform 结束后
//  0.05 秒该进程退出，用户再点图标起来的是 PID 25982 —— `sessions` 是空的，
//  草稿**无痕消失**。所以「在 App 里改」这条路**不能**只靠这个 store：
//  交接的那一份草稿另有一个落盘槽（`DraftHandoffRouter`），这里的会话只是「更新的那一份」。
//
//  另一条底线：token 里只有一个 UUID，**不放商户名/金额**。它曾经出现在
//  `paylog://draft?s=…` 这个 URL 里，而 URL 会被系统记录 ——
//  现在交接改走 `OpenDraftHandoffIntent` 的 `@Parameter`，那条 URL 只剩调试用途，
//  但这条底线继续保留（`paylog://draft` 仍可手工触发）。
//

import Foundation

/// 确认框长什么样。**恒为 `.list`** —— 设置页那行「确认框」已于 2026-08-14 下架
/// （另两档一个画不出来、一个没有纠错回路，见下），存量的别档值进设置页会被静默迁回默认档。
///
/// ⚠️ 为什么默认不是那张更好看的卡片：**快捷指令这个宿主根本不画 snippet。**
/// 真机三次实测（面包屑见 PROJECT.md §0）：
///   · `requestConfirmation(…snippetIntent:)` → 系统调了 snippet 的 perform，
///     但 SwiftUI 的 `body` **从未被求值**，屏幕上一片空白；
///   · `.result(…snippetIntent:)`            → 连 perform 都不调用，确认步骤整个消失；
///   · `.result(view:)` 静态 snippet         → `body` 被求值了，用户依然看不到。
/// 佐证：Apple 文档明写「从控制中心的 control 执行的 intent 不能显示 snippet」；
/// 论坛 FB21076429 记录了 snippet 在快捷指令里渲染不出来，iOS 26.1→26.2 beta 3 均存在、
/// **无 workaround**。
///
/// 所以「就地纠错」改用 `.list` 实现 —— `requestChoice` 的选项标题是任意字符串，
/// 把 `DraftAudit` 捞出来的候选直接做成选项，一样是「点一下就改好」，
/// 而且用的是**一定画得出来**的系统 UI。
enum ConfirmStyle: String, CaseIterable, Sendable {
    /// 可选列表：保存 / 候选修正 / 在 App 里改 / 取消。纯系统 UI，**默认，也是今天唯一在跑的一档**。
    case list
    /// 交互式 SwiftUI 卡片（iOS 26 `SnippetIntent`）。
    /// 休眠兼容值，**设置页不给选、出厂仍为 list**。某个模拟器能画出它不构成开放条件。
    /// 重开需先验证状态/编辑/保存全链与实际目标宿主，再单独裁定（裁定359）。
    case card
    /// 最朴素的纯文字确认框，只能「是 / 否」。**设置页 2026-08-14 起不给选**
    /// （§8-6③ 用户拍板：候选质量验证充分之后它就没有位置了），
    /// case 保留作宿主侧兜底与存量 rawValue 的迁移源。
    case text

    static let storageKey = "confirmStyle"

    /// 默认档。设置页的 @AppStorage 默认值必须引用它，不能自己再写一份 ——
    /// 两处各写一份曾经真的分叉过：设置页显示选中「卡片」，实际记账走的却是列表。
    static let defaultStyle: ConfirmStyle = .list

    static var current: ConfirmStyle {
        ConfirmStyle(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? defaultStyle
    }

    /// 档位名。**设置页 2026-08-14 起不再印它** —— 「确认框」那行整行下架了
    /// （`SettingsView.selectableConfirmStyles` 过滤完只剩 `.list`，一档的选择器是噪音）。
    ///
    /// 那为什么这两个属性还在：`LocalizationTests` 拿 `ConfirmStyle.allCases` 逐档查译文表
    /// （`DYNAMIC_KEYS` 登记的动态调用点，静态抽取器看不见它们），而枚举本体是**留着**的 ——
    /// intent 侧 `ConfirmStyle.current` 还在读这个 rawValue，哪天换宿主（Siri / Spotlight）
    /// 或 Apple 修好 snippet，把档位从那张过滤名单里放出来、Picker 就能原样回来。
    ///
    /// ⚠️ 括号里那半句是「代价」，不是修饰：`.list` 走 `requestChoice`（候选修正 +
    /// 「在 App 里改」），`.text` 只有「是/否」—— 选它等于静默关掉整条纠错回路，
    /// 而后果要到下一次站在收银台前、金额读错了却只能按「是」的时候才显形。
    /// **正是这个代价让它下架**：PROJECT §8-6③「`.text` 要不要删」用户已拍板删，
    /// 那一条就此结清。⛔ 别删 `.text` 这个 case 本身 —— 它是宿主侧的兜底
    /// （§0 坑⑤：ConfirmStyle 是安全网不是偏好设置），删了存量 rawValue 就没得迁。
    var titleZH: String {
        switch self {
        case .list: return "可选列表（可当场改）"
        case .card: return "卡片（实验）"
        case .text: return "纯文字（只能确认）"
        }
    }

    var titleEN: String {
        switch self {
        case .list: return "Choice list (fix inline)"
        case .card: return "Card (experimental)"
        case .text: return "Plain text (confirm only)"
        }
    }
}

/// 主要币种（本币）。
///
/// 为什么值得单独存一个设置：日常消费**绝大多数是同一种币**。
/// 拿不准的时候，「你平时用的那种」比模型的猜测靠谱得多 ——
/// 真实翻车样本：Amazon.co.uk 的页面上印着 `£`，AI 却说 EUR。
///
/// 默认取系统区域的币种（在英国就是 GBP），用户可以在设置里改。
enum HomeCurrency {
    static let storageKey = "homeCurrency"

    static var current: String { current(.standard) }

    /// 带 defaults 注入的读口。**测试一律走它**（碑：新 UserDefaults 型 store 必须带
    /// `(defaults:)` 注入参数，否则测不了；同 `AppLockGrace.current(_:)` 的姿势）。
    static func current(_ defaults: UserDefaults = .standard) -> String {
        if let saved = defaults.string(forKey: storageKey),
           DraftAudit.isKnownCurrencyCode(saved) {
            return saved.uppercased()
        }
        return systemDefault
    }

    /// **全 App 唯一的写入点**（同 `MonthPeriod.set` / `BudgetStore.set` / `AppLockGrace.set`）。
    ///
    /// 在这之前主币种压根没有写入函数 —— 写侧是两处裸 `$homeCurrency` 绑定
    /// （设置页那颗 Picker、首启屏那颗）加一句 `UserDefaults.standard.set(...)`，
    /// 于是**读侧那道脏码校验（`current` 里的 `isKnownCurrencyCode`）在写侧一次都没跑过**。
    /// 手动 UI 之所以一直没出事，只是因为两颗 Picker 的选项恰好都来自 `options()`；
    /// 而 AI 那条路（`CapabilityRegistry`）的入参是**模型吐出来的字符串** ——
    /// 端侧实测过：省略句会把「EUR」灌进一个金额字段，反过来也一样会灌进这里。
    ///
    /// - Returns: 真的写进去了才是 `true`。⛔ 非法码**不写、不抛、不静默成功** ——
    ///   调用方（确认卡/注册表）据此报「这个币种码不认识」，而不是渲染一次假回执。
    @discardableResult
    static func set(_ code: String, _ defaults: UserDefaults = .standard) -> Bool {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard DraftAudit.isKnownCurrencyCode(clean) else { return false }
        defaults.set(clean, forKey: storageKey)
        return true
    }

    static var systemDefault: String {
        let code = Locale.current.currency?.identifier ?? "GBP"
        return DraftAudit.isKnownCurrencyCode(code) ? code.uppercased() : "GBP"
    }

    /// 设置页选项：本币 + 账本里真的用过的 + 几个常见的，去重。
    /// 刻意**不**给一个几百项的全球币种列表 —— 那是个人记账 App，不是外汇终端。
    ///
    /// ⭐ **种子第一项是 `current(defaults)`，不是 `systemDefault`**（2026-08-24 修）：
    /// 上面那句「本币」指的是**主要币种**（见 `HomeCurrency` 文件头），而这里原来播的是
    /// **设备地区**币种 —— 两者在「首启时选了本地币、之后改设备地区」「用外币记了一阵账
    /// 之后那个码掉出最近 200 笔的前 4」这两条路上会分家。分家的后果不是少一个选项，
    /// 而是**喂给 Picker 的 tag 表里没有它自己的选中值** ⇒ 那一行渲染成空白且选不回来
    /// （同一个失效模式在交易表单上立过碑：`AddTransactionFormView.buildCurrencyChoices`）。
    /// 把当前值放在第一位之后，「selection ∈ tags」对**每一个**吃这份名单的 Picker
    /// 都是构造性为真，不再靠「运气好，它恰好还在最近用过里」。
    ///
    /// 连带修好三处消费点：设置页那颗（`SettingsView`）、新建周期账那颗
    /// （`RecurringTemplatesView.currencyOptions`，新建态 `editingTemplate == nil`，
    /// 原来一个补项都没有）、以及 AI 那格的 anyOf 词表（`AssistantDeltaExtractor`
    /// 的 `.currency` 词表就是这份名单 —— 用户说「主币种换成 X」时，模型的候选里
    /// 从此一定有他**现在**这个）。
    ///
    /// ⚠️ `defaults` 形参是给测试用的注入口（碑：新 UserDefaults 型 store 必须带
    /// `(defaults:)`，同上面 `current(_:)` / `set(_:_:)`）—— 没有它，这个函数会从
    /// 「纯 Locale 依赖」变成偷偷读 `.standard`，测不了，也会成为下一个并行毒源。
    static func options(recentlyUsed: [String] = [],
                        defaults: UserDefaults = .standard) -> [String] {
        var out: [String] = []
        for code in [current(defaults), systemDefault] + recentlyUsed
                    + ["GBP", "CNY", "EUR", "USD", "HKD", "JPY"] {
            let c = code.uppercased()
            if DraftAudit.isKnownCurrencyCode(c), !out.contains(c) { out.append(c) }
        }
        return out
    }
}

/// 「这一次前台会话里，上一笔**手动记账**用的是哪种币」——**只活在内存里**。
///
/// 为什么需要：出国那几天每一笔都是同一种外币，而手动表单每次都从主币种起步 ——
/// 用户要么每笔多点两下改币种，要么漏改一次记出一笔错币的账（后者不会报错、
/// 也不会有任何提示，因为「主币种」在结构上永远是合法值）。
///
/// ⚠️ **刻意不落盘**（不是懒，是裁定）：落盘就等于把「我这次出门在用欧元」变成
/// 一条**永久**偏好 —— 回国之后第一笔账会静默记成 EUR，而那一笔看起来完全正常。
/// 内存态给的是「这一趟」的记忆：冷启动、以及退到后台再回来（= 新会话）都回落主币种，
/// 用户永远不会带着一个自己不记得设过的默认值过日子。
///
/// ⚠️ 只记**手动记账**这一条路：截图/相册那条路的币种是从票面读出来的证据，
/// 不是用户的选择，拿它当下一笔的默认值等于让 OCR 的结论渗进手动入口。
///
/// ⚠️ 清空由 `financeApp` 的 `scenePhase` 钩子在 **`.background`** 时调 ——
/// ⛔ 别改成 `.inactive`：下拉控制中心、来电横幅、系统弹窗都会把 App 打成 `.inactive`，
/// 那不是「离开」，把记忆在那里清掉等于随机失效。
@MainActor
enum ManualCurrencyMemory {

    private static var lastUsed: String?

    /// 上一笔手动记账的币种；这一次会话里还没记过就是 nil（调用方回落主币种）。
    static var current: String? { lastUsed }

    /// 一笔手动记账真的落库了。⚠️ 只收**合法**币种码：脏值进来会让下一张表单的
    /// Picker 找不到自己的 tag（那一格历史上静默串币种就是这么来的）。
    static func remember(_ code: String) {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard DraftAudit.isKnownCurrencyCode(c) else { return }
        lastUsed = c
    }

    /// 退到后台 = 这一趟结束。下次进来是新会话，回落主币种。
    static func reset() { lastUsed = nil }
}

/// A missing in-memory token says nothing about whether its transaction was saved.
/// The same copy serves pending, saved, evicted and expired cards; never suggest logging again.
enum DraftSnippetFallbackText {
    static func message(lang: String = AppLanguage.current) -> String {
        L("这张卡片显示不了。请打开 Smart Tally 查看。",
          "This card is unavailable. Open Smart Tally to check.", lang)
    }
}

/// 这一份草稿是谁读出来的（截图记账确认框的第一行用，`SmartLedgerImageIntent.resultPrefix`）。
/// 下一版 · 截图记账交给掌柜 AI 读（所有者 2026-12-06 22:01 UTC 题 492 = A：RULINGS 第 196 条；整件事见第 187–201 条）：
/// - `onDevice`：手机上的模型读的（今天的样子；也是 `open` 的默认值，别的调用点不用改）；
/// - `keeperAI`：手机模型用不了、订着掌柜联网并点过新卡，掌柜 AI 读出来的（`ScreenshotCloudReader`）；
/// - `heuristic`：谁都没读成，是本机启发式凑的草稿（这时确认框第一行印的是 `aiFailure` 那句原因，和今天一字不差）。
enum DraftReader: String, Sendable {
    case onDevice, keeperAI, heuristic
}

@MainActor
final class DraftEditStore {

    static let shared = DraftEditStore()

    /// 一次确认过程的全部可变状态。
    struct Session {
        /// 用户改过之后的当前值 —— 保存时以它为准。
        var draft: TransactionDraft
        /// AI 最初给的那份，用来在卡片上标出「哪几格被改过」。
        let original: TransactionDraft
        let audit: DraftAudit
        /// 当前展开的是哪一格候选条。一次只允许展开一条。
        var focus: DraftField?
        /// 用户动过手的字段。规则学习的语义完全由它决定，见 `ruleIntent`。
        var touched: Set<DraftField> = []
        /// 「同时记住这家店的分类」开关。只在用户改过分类时才显示。
        var rememberCategory: Bool = true
        /// 用户已经点了「在 App 里改」—— 此后确认卡片再点「添加」也不许写库。
        var handedOff: Bool = false
        /// 已经在卡片上按过「保存」并落库了。卡片据此切到「已保存」形态，
        /// 同时**保证再点一次也不会重复写库**（卡片会一直挂在屏幕上，用户完全可能再点）。
        var saved: SavedSummary?
        /// AI 整条链路失败时带上原因，卡片顶部会显示它。
        let aiFailure: LedgerIntentError?
        /// 谁读出来的（确认框第一行用：掌柜 AI 读成功、没有疑点时那一行换字，见 `SmartLedgerImageIntent.resultPrefix`）。
        let readBy: DraftReader
        let createdAt: Date

        var isEdited: Bool { !touched.isEmpty }

        /// Preserve category provenance through both live and disk handoffs.
        var handoffDraft: TransactionDraft {
            var out = draft
            out.categoryWasUserSelected = touched.contains(.category)
            return out
        }
    }

    /// 同时最多留几份。正常情况只会有 1 份；留 3 份是给「用户连点了两次快捷指令」留余地。
    private static let capacity = 3
    /// 过期时间。超过这个时间的卡片即使还挂在屏幕上，点「添加」也会报
    /// `draftSessionExpired` 而不是保存一份可能已经不相关的草稿。
    private static let ttl: TimeInterval = 10 * 60

    private var sessions: [String: Session] = [:]

    private let now: () -> Date

    /// Production keeps the real clock and the original 600-second, in-memory lifetime.
    /// Isolated readers can advance time without sleeping or changing the shared store.
    init(now: @escaping () -> Date = Date.init) { self.now = now }

    // MARK: - 生命周期

    func open(draft: TransactionDraft,
              audit: DraftAudit,
              aiFailure: LedgerIntentError? = nil,
              readBy: DraftReader = .onDevice) -> String {
        prune()
        let token = UUID().uuidString
        sessions[token] = Session(draft: draft,
                                  original: draft,
                                  audit: audit,
                                  focus: audit.focus,
                                  aiFailure: aiFailure,
                                  readBy: readBy,
                                  createdAt: now())
        // 满了就把最老的挤出去，避免一个没人点「添加」的卡片把 store 撑爆。
        if sessions.count > Self.capacity,
           let oldest = sessions.min(by: { $0.value.createdAt < $1.value.createdAt })?.key {
            sessions.removeValue(forKey: oldest)
        }
        return token
    }

    /// 已经交接给 App、且还没过 TTL 的会话 token。
    ///
    /// 给 `ContentView.drainHandoff()` 当**兜底扫描**用：交接槽和深链都丢了、
    /// 但会话还在同一个进程里活着时，这条还能把草稿捞回来。
    func handedOffTokens() -> Set<String> {
        prune()
        return Set(sessions.filter { $0.value.handedOff }.map(\.key))
    }

    func session(_ token: String) -> Session? {
        guard let s = sessions[token] else { return nil }
        guard now().timeIntervalSince(s.createdAt) < Self.ttl else {
            sessions.removeValue(forKey: token)
            return nil
        }
        return s
    }

    /// Intent 不主动关闭会话，未完成会话由 TTL prune；App 表单保存/取消时 close。
    func close(_ token: String) {
        sessions.removeValue(forKey: token)
    }

    private func prune() {
        let instant = now()
        sessions = sessions.filter { instant.timeIntervalSince($0.value.createdAt) < Self.ttl }
    }

    // MARK: - 编辑

    /// 把候选胶囊上的值写回草稿。
    ///
    /// 每个字段都在这里做一次校验：卡片上的值来自 OCR 文本，不是可信输入。
    /// 校验不过就**原样不动**（而不是写进一个坏值）——用户会看到卡片没变化，再点一个别的候选。
    ///
    /// ⚠️ **值没变就不算「用户动过」**（不进 `touched`）。这条不是优化，是正确性：
    /// `touched` 是规则语义的唯一依据（见 `ruleIntent`），把「写了个一模一样的值」
    /// 记成用户意图，就会让 AI 猜的分类被当成用户确认过的、去 `upsert` 覆盖掉
    /// 用户自己建的规则 —— 正是 `8cb7d17` 修掉的那条自我毒化链的新变种。
    /// 两条真实路径会踩到：卡片上点回「当前」那颗胶囊；以及 App 内表单保存时
    /// 无条件把最终分类回写一次（`AddTransactionFormView.ruleIntent`）。
    @discardableResult
    func apply(_ token: String, field: DraftField, rawValue: String) -> Bool {
        guard var s = session(token) else { return false }
        let raw = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var changed = false

        switch field {
        case .amount:
            // 同时接受 12.50 和 12,50，和 App 内手动表单一致 —— **同一个** `parse`，
            // 不是「一致的两份实现」（判据只许有一份，见 `AmountFieldText`）。
            guard let v = AmountFieldText.parse(raw),
                  v.isFinite, v > 0, v < 1e12 else { return false }
            changed = (v != s.draft.amount)
            s.draft.amount = v

        case .currency:
            let c = raw.uppercased()
            guard DraftAudit.isKnownCurrencyCode(c) else { return false }
            changed = (c != s.draft.currency)
            s.draft.currency = c

        case .merchant:
            guard !DraftAudit.isUnusableMerchant(raw) else { return false }
            changed = (raw != s.draft.merchant)
            s.draft.merchant = raw

        case .category:
            guard !raw.isEmpty else { return false }
            changed = (raw != s.draft.categoryName)
            s.draft.categoryName = raw

        case .date:
            // ⚠️ 走 parseAIDate 这个严格解析器（TransactionSharedEntities.swift:31）：
            // 它会拒掉 OCR 坏值和未来日期。别换成宽容的 ParseStrategy。
            guard let d = TransactionDraft.parseAIDate(raw) else { return false }
            // 卡片上显示的是 yyyy-MM-dd（没有时分），所以「点回当前那颗胶囊」
            // 解析出来是当天零点、和草稿里带时分的时间不相等 —— 按**同一天**比。
            if !Calendar.current.isDate(d, inSameDayAs: s.draft.date) {
                s.draft.date = d
                changed = true
            }
        }

        if changed { s.touched.insert(field) }
        s.focus = nil          // 点完就收起候选条，卡片回到紧凑形态
        sessions[token] = s
        return true
    }

    /// 展开/收起某一格的候选条。一次只允许展开一条 —— 卡片高度有限，
    /// 而且「满屏都是候选」会让用户退化成无脑点确认。
    func setFocus(_ token: String, field: DraftField?) {
        guard var s = session(token) else { return }
        s.focus = (s.focus == field) ? nil : field
        sessions[token] = s
    }

    func toggleRemember(_ token: String) {
        guard var s = session(token) else { return }
        s.rememberCategory.toggle()
        sessions[token] = s
    }

    /// 用户点了「在 App 里改」。之后这个 token 只能由 App 内的表单落库。
    func markHandedOff(_ token: String) {
        guard var s = session(token) else { return }
        s.handedOff = true
        sessions[token] = s
    }

    /// 卡片上按了「保存」并且真的落库了。
    ///
    /// ⚠️ 这个标记是**防重复入账**的关键：交互卡片作为 intent 的返回值显示时，
    /// 它会一直挂在屏幕上，用户完全可能再点一次「保存」。有了它，第二次点击
    /// 只会重新画一遍「已保存」，不会再写一笔。
    func markSaved(_ token: String, summary: SavedSummary) {
        guard var s = session(token) else { return }
        s.saved = summary
        sessions[token] = s
    }

    // MARK: - 规则语义

    /// 这一笔该不该、以及怎么写规则表。
    ///
    /// ⚠️ 这是全项目**成本随时间单调增长**的唯一一类缺陷（账本「越用越错」，见
    /// `TransactionManager.swift:152-159` 那段墓志铭）。三态不是过度设计：
    ///   · `.upsert`        用户明确挑了分类 = 确定的意图，必须能覆盖旧规则；
    ///   · `.learnIfAbsent` AI 猜的 = 不该压过用户以前确认过的；
    ///   · `.none`          有理由怀疑这条规则会是错的，宁可不学。
    func ruleIntent(for token: String) -> RuleIntent {
        guard let s = session(token) else { return .none }

        // 商户名本身就是乱码 → 拿它当规则 key 会永久污染规则表。
        if s.audit.blocksRuleLearning { return .none }

        if s.touched.contains(.category) {
            // 用户亲手挑的分类。开关关掉就只改这一笔、不建规则。
            return s.rememberCategory ? .upsert : .none
        }

        // 分类没被改，但别的格子被改了 —— 这个动作本身就是在说「AI 判错了」。
        // 此时把 AI 猜的分类固化成规则是最糟的时机。
        if s.isEdited { return .none }

        // 什么都没改 = 今天的行为。
        return .learnIfAbsent
    }
}

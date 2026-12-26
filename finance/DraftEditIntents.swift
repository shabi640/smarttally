//
//  DraftEditIntents.swift
//  finance
//
//  确认卡片上那几个按钮背后的 intent，以及卡片本身（SnippetIntent）。
//
//  为什么是 intent 而不是普通的 SwiftUI action：快捷指令渲染的卡片是**跨进程**的，
//  普通闭包/绑定传不回来。iOS 26 起 AppIntents 提供了这条正经通路：
//    · `SnippetIntent`（AppIntents.swiftinterface:10573，iOS 26+）
//      —— 一个「会画出一张卡片」的 intent，可以被反复重新 perform；
//    · `requestConfirmation(…, snippetIntent:)`（同上 :4340，iOS 26+）
//      —— 把这张卡片当确认框弹出来，**并且能拿回卡片的返回值**；
//    · `Button(intent:)`（_AppIntents_SwiftUI.swiftinterface:141，iOS 17+）
//      —— 卡片里的按钮，点一下就跑一个 intent。
//
//  ⚠️ 这几个 intent 全部 `isDiscoverable = false`：它们是卡片的内部零件，
//  不该出现在快捷指令 App 的动作列表里（那会让用户能手工搭出一条毫无意义的指令，
//  也扩大了被系统索引的面积）。
//

import AppIntents
import Foundation
import SwiftUI

// MARK: - 卡片本身

/// 确认卡片。被 `SmartLedgerImageIntent` 通过 `requestConfirmation(snippetIntent:)` 弹出。
///
/// 返回值是当前草稿的 JSON —— 只作**兜底**。父 intent 保存时以 `DraftEditStore`
/// 里的会话为准（Apple 自己也说：函数返回后应该重新读属性，而不是信缓存的版本）。
@available(iOS 26.0, *)
struct ConfirmDraftSnippetIntent: SnippetIntent {
    static var title: LocalizedStringResource = "核对这一笔"
    static var isDiscoverable: Bool { false }

    /// 只传 token。**不要**把商户名/金额塞进参数 —— 它们会被系统序列化和记录。
    @Parameter(title: "Session")
    var session: String

    init() {}
    init(session: String) { self.session = session }

    @MainActor
    func perform() async throws -> some ReturnsValue<String> & ShowsSnippetView {
        // ⚠️ 这个 perform 会被系统**反复**调用（每次按钮之后、切深色模式时都会重跑）。
        //    所以它必须**零副作用**：不写库、不建会话、不学规则。会话是父 intent
        //    在 requestConfirmation 之前建好的。
        // ⚠️ 这条面包屑是用来回答一个**只有真机能回答**的问题：
        //    系统到底有没有调用这个 perform？
        //    · 有 → 卡片逻辑跑了，空白是渲染/布局问题；
        //    · 没有 → 这个宿主根本不渲染 SnippetIntent，整条卡片路线在这里走不通，
        //             得退到「系统列表」档。
        //    分不清这两者，后面的每一步都是瞎猜。
        LedgerDiagnostics.step("④a 卡片 perform 被调用了")

        guard let s = DraftEditStore.shared.session(session) else {
            // 会话过期/被挤掉：给一张说明卡片，而不是崩掉或显示空白。
            LedgerDiagnostics.step("④b 卡片拿不到会话（token 对不上）")
            return .result(value: "", view: ExpiredDraftSnippetView())
        }

        // 已经保存过 → 卡片切成「已保存」形态。用户按完保存后看到的就是它。
        if let saved = s.saved {
            LedgerDiagnostics.step("④e 卡片重画成「已保存」")
            return .result(value: s.draft.toJson() ?? "", view: SuccessSnippetView(saved: saved))
        }
        if s.handedOff {
            return .result(value: s.draft.toJson() ?? "", view: HandedOffSnippetView())
        }

        let snapshot = DraftCardSnapshot(
            token: session,
            amountText: DraftAudit.formatAmount(s.draft.amount),
            currency: s.draft.currency,
            merchant: s.draft.merchant,
            category: s.draft.categoryName,
            dateText: Self.dateKey(s.draft.date),
            tier: s.audit.tier,
            focus: s.focus,
            // 用户已经动过的格子不再亮橙点：审计是对**AI 那份**草稿做的，
            // 改完还挂着警告就是在说「你刚改的也不对」，而我们并不知道这件事。
            flagged: Set(DraftField.allCases.filter { s.audit.isFlagged($0) }).subtracting(s.touched),
            edited: s.touched,
            reasons: Self.reasons(from: s.audit).filter { !s.touched.contains($0.key) },
            candidates: s.audit.candidates,
            showRememberToggle: s.touched.contains(.category) && !s.audit.blocksRuleLearning,
            rememberCategory: s.rememberCategory,
            failureText: s.aiFailure.map { String(localized: $0.localizedStringResource) }
        )

        LedgerDiagnostics.step("④c 卡片已构造（分层=\(snapshot.tier) 展开=\(snapshot.focus?.rawValue ?? "无")）")
        return .result(value: s.draft.toJson() ?? "", view: DraftConfirmCard(snapshot: snapshot))
    }

    /// 日期在卡片上和候选里都用 yyyy-MM-dd —— 卡片显示的字符串必须和候选的 `value`
    /// 完全一致，否则「哪个候选是当前值」判不出来。
    static func dateKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        return f.string(from: date)
    }

    private static func reasons(from audit: DraftAudit) -> [DraftField: String] {
        var out: [DraftField: String] = [:]
        for s in audit.suspicions where s.score >= DraftAudit.flagThreshold {
            out[s.field] = s.reason()
        }
        return out
    }
}

// MARK: - 按钮

/// 点一个候选胶囊：把值写回草稿。
@available(iOS 26.0, *)
struct SetDraftFieldIntent: AppIntent {
    static var title: LocalizedStringResource = "修改草稿字段"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Session") var session: String
    @Parameter(title: "Field")   var field: String
    @Parameter(title: "Value")   var value: String

    init() {}
    init(session: String, field: String, value: String) {
        self.session = session
        self.field = field
        self.value = value
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let f = DraftField(rawValue: field) {
            // 写不进去（校验没过）时刻意**不报错**：卡片会原样不动，
            // 用户自然会去点别的候选。在确认框里弹错误对话框只会打断流程。
            DraftEditStore.shared.apply(session, field: f, rawValue: value)
        }
        ConfirmDraftSnippetIntent.reload()
        return .result()
    }
}

/// 点一行：展开/收起那一格的候选条。
@available(iOS 26.0, *)
struct FocusDraftFieldIntent: AppIntent {
    static var title: LocalizedStringResource = "展开候选"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Session") var session: String
    @Parameter(title: "Field")   var field: String

    init() {}
    init(session: String, field: String) {
        self.session = session
        self.field = field
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        DraftEditStore.shared.setFocus(session, field: DraftField(rawValue: field))
        ConfirmDraftSnippetIntent.reload()
        return .result()
    }
}

/// 「记住该商户的分类」开关。
@available(iOS 26.0, *)
struct ToggleRememberRuleIntent: AppIntent {
    static var title: LocalizedStringResource = "记住这家店的分类"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Session") var session: String

    init() {}
    init(session: String) { self.session = session }

    @MainActor
    func perform() async throws -> some IntentResult {
        DraftEditStore.shared.toggleRemember(session)
        ConfirmDraftSnippetIntent.reload()
        return .result()
    }
}

/// 卡片上的「保存」。
///
/// ⚠️ 为什么保存动作跑到卡片里来了：
/// 卡片现在是 intent 的**返回值**（`.result(snippetIntent:)`），不再是 `requestConfirmation`
/// 弹出来的确认框 —— 因为真机实测证明后者的 `body` 根本不会被求值（见 DraftEditSession.ConfirmStyle）。
/// intent 在返回的那一刻就结束了，所以「确认后保存」这个动作必须由卡片自己完成。
///
/// 好处是语义反而更干净：**不点保存就什么都没发生**，草稿从头到尾没进过数据库。
@available(iOS 26.0, *)
struct SaveDraftIntent: AppIntent {
    static var title: LocalizedStringResource = "保存这一笔"
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Session") var session: String

    init() {}
    init(session: String) { self.session = session }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let s = DraftEditStore.shared.session(session) else {
            throw LedgerIntentError.draftSessionExpired
        }
        // 已经存过了就只重画一遍 —— 卡片会一直挂在屏幕上，用户完全可能再点一次。
        guard s.saved == nil else {
            ConfirmDraftSnippetIntent.reload()
            return .result()
        }
        // 用户已经把这一笔交给 App 了，这里再存就是两笔重复账。
        guard !s.handedOff else {
            ConfirmDraftSnippetIntent.reload()
            return .result()
        }

        let outcome = try TransactionSharedLogic.saveAndFinish(
            draft: s.draft,
            rule: DraftEditStore.shared.ruleIntent(for: session),
            isAutoRecord: !s.isEdited,
            categoryIsExplicit: s.touched.contains(.category),
            source: ReceiptSource.ocr    // 这张卡只从截图记账来（`SmartLedgerImageIntent` 开的会话）
        )
        DraftEditStore.shared.markSaved(session, summary: SavedSummary(outcome.transaction))
        LedgerDiagnostics.finish("已保存（卡片上按的保存，改过 \(s.touched.count) 处）")
        ConfirmDraftSnippetIntent.reload()
        return .result()
    }
}

/// 「在 App 里改」：把草稿交给 App 内的表单，并打上交接标记。
///
/// 交接之后父 intent 即使再收到「添加」也不会写库（见 `SmartLedgerImageIntent`），
/// 保证同一时刻只有一条写入路径活着 —— 否则就是两笔重复账。
///
/// ⚠️ 草稿此刻**还没有落库**。这是刻意的：OPTIMIZATION.md §1.2 记着反过来做的下场 ——
/// 「先存再让用户改，取消就删」曾经把一笔已入账的记录悄悄删掉。
@available(iOS 26.0, *)
struct HandOffDraftIntent: AppIntent {
    static var title: LocalizedStringResource = "在 App 里修改这一笔"
    static var isDiscoverable: Bool { false }
    /// 必须把 App 拉到前台 —— 表单是 App 内的 UI。
    /// （iOS 26 起用 supportedModes 取代已弃用的 openAppWhenRun，见 AppIntents.swiftinterface:555。）
    static var supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Session") var session: String

    init() {}
    init(session: String) { self.session = session }

    @MainActor
    func perform() async throws -> some IntentResult {
        DraftEditStore.shared.markHandedOff(session)
        ConfirmDraftSnippetIntent.reload()
        // ⚠️ 这里原来是 `.result(opensIntent: OpenURLIntent(URL(string: "paylog://draft?s=\(session)")!))`。
        // 换掉的理由见 `DraftHandoffIntent.swift` 文件头：`OpenURLIntent` 不放行自订 scheme。
        // 本 intent 自己就是 `.foreground(.immediate)`，App 会被拉到前台；
        // 草稿走交接槽（内存 + 落盘），由 `ContentView.drainHandoff()` 取。
        if let draft = DraftEditStore.shared.session(session)?.handoffDraft {
            DraftHandoffRouter.shared.handOff(token: session, draft: draft)
        }
        // ④f 接在卡片档 ④a~④e 后面。⛔ 别写成 "⑤"：那个号已经被
        // `SmartLedgerImageIntent.perform()` 里「⑤ 确认框返回了」那条面包屑占着，同一份面包屑里撞号会读错。
        LedgerDiagnostics.step("④f 交接已发出，等待 App 接手")
        return .result()
    }
}

/// 成功卡片上的「修改」：把 App 拉到前台，打开**已入库的那一笔**的详情页。
///
/// ⚠️ 交接对象是 transaction 的 **id**，不是草稿：按下这颗按钮时草稿早已由
/// `saveAndFinish` 落库（卡片上画的就是 `SavedSummary`），要编辑的是数据库里的实体。
/// 所以走独立的「编辑交接槽」（`DraftHandoffRouter.handOffEditTransaction`，盘上只有
/// UUID + 时刻、零账本内容），App 侧由 `ContentView.drainEditHandoff()` 取、弹详情页。
/// ⛔ 不写草稿槽：那会让 drain 弹出一张「新草稿」表单，保存后就是第二笔重复账。
///
/// ⚠️⚠️ **为什么存在（2026-08-30 真机缺陷 #1 的修复）**：这颗按钮原来绑的是
/// `OpenURLIntent(paylog://edit?id=…)`。真机实测（iPhone 16 Pro，诊断面包屑连续四组
/// ④a/④e/④g、零 ④f/⑥/⑦、交接槽从未写过）：每次按下系统只重跑 snippet 的 perform
/// 并重画卡片，App 从未被打开。病因与 `DraftHandoffIntent.swift` 文件头同族 ——
/// `OpenURLIntent` 不放行自订 scheme（LinkServices「launch is prohibited」），只是在
/// snippet 按钮位上它是**静默**失败（快捷指令流程早已收场，没有红字的去处）。
/// 修法照搬那两次已实证的替换（OCR 死胡同 → `OpenQuickAddIntent`、`.editInApp` →
/// `OpenDraftHandoffIntent`）：自家 intent + `openAppWhenRun = true` + 落盘槽。
/// 即使某个宿主吞掉前台请求，槽也已经写上 —— 用户 10 分钟内手动打开 App，
/// 详情页照样弹出来。这颗按钮从此不可能再是「按了什么都不发生」。
struct OpenSavedTransactionIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Logged Expense"

    /// 内部接力，不进快捷指令库、不进 Siri、不进聚焦。
    static var isDiscoverable: Bool { false }

    /// 系统据此把 App 拉到前台 —— 详情页是 App 内的 UI。
    /// ⚠️ 写法碑在 `OpenDraftHandoffIntent.openAppWhenRun`：deprecated 的
    /// `openAppWhenRun` 是这条路上唯一被实测跑通过的写法，⛔ 别顺手换成
    /// `supportedModes = .foreground(.immediate)`（那个写法从未真机验证过）。
    static var openAppWhenRun: Bool = true

    /// ⚠️ 只放一个 UUID，不放商户名/金额 —— 与全家交接 token 同一条底线。
    @Parameter(title: "Transaction") var transactionID: String

    init() {}
    init(transactionID: String) { self.transactionID = transactionID }

    @MainActor
    func perform() async throws -> some IntentResult {
        // 槽先写、面包屑后撒：④h 的语义是「已发出」，撒在写完之后它才是实话。
        DraftHandoffRouter.shared.handOffEditTransaction(id: transactionID)
        // ④h 与 ④a/④e/④g 的分工（台账在 `LedgerDiagnostics`）：那三条只说明「卡片被
        // 重画了」，④h 才说明「按钮的 intent 真的跑了、交接真的发出去了」——
        // 修的正是那次四组重画、零交接的静默失败，取证必须能把两者分开。
        LedgerDiagnostics.step("④h 修改按钮已发出交接（打开已保存的那一笔）")
        return .result()
    }
}

/// Missing/expired snippet tokens cannot identify a saved transaction or a pending draft.
/// This internal action only opens the App; it must not create a draft or write a handoff.
/// `supportedModes` describes the requested mode, not proof that every host foregrounds it.
@available(iOS 26.0, *)
struct OpenAppForReceiptIntent: AppIntent {
    static var title: LocalizedStringResource = "打开 Smart Tally"
    static var isDiscoverable: Bool { false }
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @MainActor
    func perform() async throws -> some IntentResult { .result() }
}

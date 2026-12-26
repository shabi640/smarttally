//
//  AssistantToolTypes.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.2；归属：总控）
//
//  给模型的 40 个接口（规格的 39 个 + 第四轮 W8 在规格之外加的 `get_exchange_rate`）的名字、错误码、返回值，以及每个接口要实现的协议。
//  规格：docs/v7/ai/spec/AI-INTERFACE-SPEC-20261110.zh-CN.md §5.2（总表）、§5.1（通用约定）、§7.3（返回的瘦身规则）。
//
//  ⚠️ 与 1.0 的 `Assistant*`（`AssistantRouter` / `AssistantThread` / `AssistantRoute` …，`finance/Services/`）是两套东西：
//     那一套是端侧掌柜的路由与多轮，一个字不动；这一批新加的类型都以 `AssistantTool…` / `AssistantPresent…` /
//     `AssistantPreview…` / `AssistantCloud…` / `AssistantHelp…` / `AssistantConsent…` / `AssistantEval…` / `AssistantJSON` 开头。
//

import Foundation
import SwiftData

// MARK: - 名字

/// 模型可调的 40 个接口。rawValue = 工具名（与 `Resources/AssistantTools.json` 的 `name` 逐字相同，
/// `AssistantToolCatalogTests` 对拍）。`app.resolve_preview` 不在这里：它是 App 内部的落点，模型调不到
/// （`AssistantPreviewStore.resolve`，规格 §6.3）。
enum AssistantToolName: String, CaseIterable, Sendable {
    // 展示 9（单元 B1）
    case showReceipts = "show_receipts"
    case showReceipt = "show_receipt"
    case showPage = "show_page"
    case showStatement = "show_statement"
    case showTrend = "show_trend"
    case showDay = "show_day"
    case showExport = "show_export"
    case askChoice = "ask_choice"
    case showHelp = "show_help"
    // 读取 15（B2：find_receipts / get_receipt / get_day；B3：get_overview / get_spending / get_budget；B4：其余九个）
    case getOverview = "get_overview"
    case getSpending = "get_spending"
    case findReceipts = "find_receipts"
    case getReceipt = "get_receipt"
    case getBudget = "get_budget"
    case getBank = "get_bank"
    case getBills = "get_bills"
    case getShops = "get_shops"
    case getRules = "get_rules"
    case getHistory = "get_history"
    case getSettings = "get_settings"
    case getTaxBox = "get_tax_box"
    case getWarranties = "get_warranties"
    case getRewards = "get_rewards"
    case getDay = "get_day"
    // 读取 · 规格之外新增（第四轮 W8；定义在 scripts/v7/ai/tool-extras.json）
    case getExchangeRate = "get_exchange_rate"
    // 写入预览 12 + 撤销 1（C1：propose_receipt / propose_receipt_edit / propose_undo；C2、C3：其余）
    case proposeReceipt = "propose_receipt"
    case proposeReceiptEdit = "propose_receipt_edit"
    case proposeBulkEdit = "propose_bulk_edit"
    case proposeBudget = "propose_budget"
    case proposeRule = "propose_rule"
    case proposeBill = "propose_bill"
    case proposeShop = "propose_shop"
    case proposeIOU = "propose_iou"
    case proposeVault = "propose_vault"
    case proposeSetting = "propose_setting"
    case proposeWarranty = "propose_warranty"
    case proposeDayClose = "propose_day_close"
    case proposeUndo = "propose_undo"
    // 帮助 2（E1）
    case helpSearch = "help_search"
    case helpGet = "help_get"

    enum Kind: String, Sendable { case present, read, preview, undo, help }
    enum Priority: String, Sendable { case p0 = "P0", p1 = "P1", p2 = "P2" }

    var kind: Kind {
        switch self {
        case .showReceipts, .showReceipt, .showPage, .showStatement, .showTrend, .showDay, .showExport, .askChoice, .showHelp:
            return .present
        case .getOverview, .getSpending, .findReceipts, .getReceipt, .getBudget, .getBank, .getBills, .getShops, .getRules,
             .getHistory, .getSettings, .getTaxBox, .getWarranties, .getRewards, .getDay, .getExchangeRate:
            return .read
        case .proposeReceipt, .proposeReceiptEdit, .proposeBulkEdit, .proposeBudget, .proposeRule, .proposeBill, .proposeShop,
             .proposeIOU, .proposeVault, .proposeSetting, .proposeWarranty, .proposeDayClose:
            return .preview
        case .proposeUndo:
            return .undo
        case .helpSearch, .helpGet:
            return .help
        }
    }

    /// 规格 §5.2 的优先级（§9：P0 先做）。
    var priority: Priority {
        switch self {
        case .showReceipts, .showReceipt, .showPage, .getOverview, .getSpending, .findReceipts, .getReceipt, .getBudget,
             .proposeReceipt, .proposeReceiptEdit, .proposeUndo, .helpSearch:
            return .p0
        case .showStatement, .showTrend, .showDay, .showExport, .askChoice, .getBank, .getBills, .getShops, .getHistory,
             .getSettings, .proposeBulkEdit, .proposeBudget, .proposeRule, .proposeBill, .proposeIOU, .proposeSetting,
             .proposeDayClose, .helpGet:
            return .p1
        case .showHelp, .getRules, .getTaxBox, .getWarranties, .getRewards, .getDay, .proposeShop, .proposeVault, .proposeWarranty,
             .getExchangeRate:
            return .p2
        }
    }

    /// 规格在每个接口那一节写的「返回给模型（上限约 N 字符）」。数的是 `AssistantJSON.renderedCount`。
    /// `find_receipts` 写的是「默认 500；limit=20 时约 2,000」，这里取 2,000，默认那一档由它自己的单测守 500。
    var maxResultChars: Int {
        switch self {
        case .showReceipts: return 600
        case .showReceipt: return 250
        case .showPage: return 120
        case .showStatement: return 450
        case .showTrend: return 420
        case .showDay: return 480
        case .showExport: return 120
        case .askChoice: return 20
        case .showHelp: return 80
        case .getOverview: return 800
        case .getSpending: return 720            // 规格写 700；W10 跟进三 ④ 之后 `other` 多了 `groups` / `count` 两格（最重那种返回里长 16 个字符），原来分组裁完正好 700，不放宽就要多瘦身两步、丢掉 `last.shop` 和逐家的张数（评测方 11-14 同意放到 720，`AIW8EdgeTests.heaviestCombinationLandsOnTheLimit`）
        case .findReceipts: return 2_000
        case .getReceipt: return 500
        case .getBudget: return 500
        case .getBank: return 1_800             // 规格写 700；W10 跟进二 by_person 不截之后放不下钳后的 5 行（总控 11-14 准改这一行）：5 行 × 约 150（夹具 32 位 id 的最坏长短）+ 十来个人 × 约 60 + 分币种合计与表头约 250 ≈ 1,700
        case .getBills: return 700
        case .getShops: return 900
        case .getRules: return 450
        case .getHistory: return 450
        case .getSettings: return 250
        case .getTaxBox: return 500
        case .getWarranties: return 450
        case .getRewards: return 450
        case .getDay: return 350
        case .getExchangeRate: return 600         // 规格里没有：W8 定（最多列 4 个币种，实测见 W8-NOTES ③ / `AIW8EdgeTests.manyStreetsAndADegradedStore`）
        case .proposeReceipt: return 350
        case .proposeReceiptEdit: return 350
        case .proposeBulkEdit: return 400
        case .proposeBudget: return 200
        case .proposeRule: return 200
        case .proposeBill: return 300
        case .proposeShop: return 250
        case .proposeIOU: return 220
        case .proposeVault: return 220
        case .proposeSetting: return 300
        case .proposeWarranty: return 200
        case .proposeDayClose: return 220
        case .proposeUndo: return 220
        case .helpSearch: return AssistantHelpIndex.searchCharLimit      // 第四轮 W5：1,500 → 3,000（整节返回），数只写在那一处
        case .helpGet: return 950
        }
    }
}

// MARK: - 错误

/// 规格 §5.1 的码表（8 个）+ `propose_undo` 自己列的两个（§5.5）。`propose_budget` 写的 `none`（没有电力可撤）归到 `notFound`。
enum AssistantToolErrorCode: String, Sendable {
    case notFound = "not_found"
    case ambiguous
    case invalid
    case unsupported
    case conflict
    case busy
    case unavailable
    case expired
    case notUndoable = "not_undoable"
    case alreadyUndone = "already_undone"
}

/// 一行错误：`{"error": "ambiguous", "message": "本周有 2 张星巴克", "candidates": [ …最多 3 行… ]}`（规格 §5.1）。
struct AssistantToolError: Error, Hashable, Sendable {
    var code: AssistantToolErrorCode
    /// 给模型看的一句（用用户的语言；⛔ 不带内部类型名、不带堆栈）。
    var message: String
    /// 候选，最多 3 个（多的截掉）。
    var candidates: [AssistantJSON]
    /// `unsupported` 时最接近的替代接口名（例：周回顾 → `show_trend`）。
    var instead: String?

    init(_ code: AssistantToolErrorCode, _ message: String, candidates: [AssistantJSON] = [], instead: String? = nil) {
        self.code = code
        self.message = message
        self.candidates = Array(candidates.prefix(3))
        self.instead = instead
    }

    var json: AssistantJSON {
        .compact([("error", .string(code.rawValue)),
                  ("message", .string(message)),
                  ("candidates", .array(candidates)),
                  ("instead", instead.map(AssistantJSON.string))])
    }
}

// MARK: - 返回

/// 一次工具调用的返回。两种都会变成发给模型的 `tool_result`（出错时 `is_error: true`）。
enum AssistantToolResult: Hashable, Sendable {
    case ok(AssistantJSON)
    case failed(AssistantToolError)

    var json: AssistantJSON {
        switch self {
        case .ok(let value): return value
        case .failed(let error): return error.json
        }
    }

    var isError: Bool {
        if case .failed = self { return true }
        return false
    }

    var error: AssistantToolError? {
        if case .failed(let e) = self { return e }
        return nil
    }
}

// MARK: - 调用现场

/// 屏幕现在什么样（上下文头的 `screen`、`ref: on_screen`、「手上有活不打断」的判据，规格 §4.1 / §7.4）。
struct AssistantScreenState: Hashable {
    var channel: STChannel
    /// 当前频道栈顶那一页的名字（`STRoute.debugName` 去掉编号；根页 = 频道名）。
    var screen: String
    /// 开着一张弹层（`router.sheet != nil`）。
    var hasSheet: Bool
    /// 栈顶是进店页（`.shopPay`：用户可能填到一半）。
    var isPaying: Bool
    /// 用户正停在哪张小票页（`ref: on_screen`）。
    var onScreenReceiptID: UUID?

    /// 要跳页面的三类在这时候不跳，回 `busy`（规格 §4.1「用户手上有活时不打断」）。
    var isBusy: Bool { hasSheet || isPaying }

    static let idle = AssistantScreenState(channel: .keeper, screen: "keeper", hasSheet: false, isPaying: false, onScreenReceiptID: nil)
}

/// 工具实现拿到的一切。每次调用新建一份（值类型，里面的服务是引用）。
@MainActor
struct AssistantToolContext {
    let modelContext: ModelContext
    let now: Date
    let lang: String
    /// 用户这一句原话（确认小票上「你说：『…』」、回执的 detail）。
    let utterance: String
    /// 这一轮（卡往这里摆）。nil = 无界面入口（评测 / 单测），展示类照样记展示日志、只是不画。
    let turn: KeeperChatTurn?
    let screen: AssistantScreenState
    let services: AssistantServices
    /// 工具循环的这一步（模型一次回来的那几个工具共用一张；第四轮 W7b）。nil = 不在工具循环里调（评测入口直接调、单测）。
    var step: AssistantToolStep?

    /// `now` / `lang` / `services` 没给就用现在的时钟、现在的语言、全 App 那一套服务。
    init(modelContext: ModelContext, now: Date? = nil, lang: String? = nil,
         utterance: String = "", turn: KeeperChatTurn? = nil, screen: AssistantScreenState = .idle,
         services: AssistantServices? = nil) {
        self.modelContext = modelContext
        self.now = now ?? StreetClock.now()
        self.lang = lang ?? AppLanguage.current
        self.utterance = utterance
        self.turn = turn
        self.screen = screen
        self.services = services ?? .shared
    }
}

/// 工具层共用的几件服务（一个会话一套；单测各建各的）。
@MainActor
final class AssistantServices {
    static let shared = AssistantServices()

    let presenter: AssistantPresenter
    let previews: AssistantPreviewStore
    let handles: AssistantHandleStore
    /// 注入了帮助索引（单测）就用注入的；没注入就每次取 `AssistantHelpIndex.current`：非内地是随 App 打包的那一份，内地那一路是套过覆盖的那一份。
    private let injectedHelp: AssistantHelpIndex?
    var help: AssistantHelpIndex { injectedHelp ?? .current }
    let eval: AssistantEvalState

    /// 没给的那几件各建一份新的（帮助索引默认用 `AssistantHelpIndex.current`，每次取时才看是哪一区）。
    /// ⚠️ 参数是可选型而不是带默认值：Swift 5 语言模式下默认参数不在主 actor 上求值，直接写 `= AssistantPresenter()` 编不过。
    init(presenter: AssistantPresenter? = nil, previews: AssistantPreviewStore? = nil, handles: AssistantHandleStore? = nil,
         help: AssistantHelpIndex? = nil, eval: AssistantEvalState? = nil) {
        let presenter = presenter ?? AssistantPresenter()
        let previews = previews ?? AssistantPreviewStore()
        let eval = eval ?? AssistantEvalState()
        self.presenter = presenter
        self.previews = previews
        self.handles = handles ?? AssistantHandleStore()
        self.injectedHelp = help
        self.eval = eval
        presenter.eval = eval
        previews.eval = eval
    }
}

/// 工具循环一步里几个工具共用的草稿纸（`AssistantToolContext.step`）。一步一张，下一步换新的。
/// 第四轮 W7b：W5 留的「同一步里并行两次 help_search 不重复返回同一节」要知道「这一步」是哪一步 —— 步的边界只有工具循环知道。
@MainActor
final class AssistantToolStep {
    /// 这一步里 help_search 已经回过的节。
    var helpSections: Set<String> = []
    /// 这一步里摆出来、停着等用户按的草稿卡（预览 id）：同一步里并排提的几张是不同的几笔，互不顶掉（W7 之后那一件：一句话两笔）。
    var parkedDrafts: Set<String> = []
}

// MARK: - 协议

/// 一个接口的实现。入参已经是解析好的 JSON；校验（类型、取值、互斥）由实现自己做，不合规回 `invalid`
/// —— 工具定义没开 `strict`（40 个工具的可选参数远超严格模式的额度），模型给的入参不保证合规。
@MainActor
protocol AssistantTool {
    var name: AssistantToolName { get }
    /// 展示 / 读取立即返回；`propose_*` 画在聊天里的那几种会等用户按（最多 4 分钟，规格 §6.2）。
    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult
}

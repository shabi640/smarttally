//
//  ScreenshotEvalDriver.swift
//  finance · v7 · 截图记账「Apple 智能用不了时交给掌柜 AI 读」的评测入口（跑题入口）
//  （所有者 2026-12-06 点头开工（题 466，`docs/v7/ai/RULINGS.md`）；评测怎么量在仓库外 `1.1-材料/截图识别发Claude/评测/出题说明.md` §5，
//   这份入口每一行交什么照 §5.1，三道不花钱的自检照 §5.12）
//
//  ⛔ 只在调试构建里（整份在 `#if DEBUG` 里）。⛔ 生产代码不许引用它：入口是单测 target 里一条带开关的测试
//  （`ShotEvalDriverTests`，给了 `ST_SHOT_EVAL_DIR` 才跑，平常整套单测里它是「跳过」），没有任何从 App 外面触发它的口子。
//
//  ## 它做什么
//
//  读一个题目文件夹里的全部 `*.jsonl`（按文件名、行序），每题：
//   · 环境 = 一个全新的内存账本（每题一个）、没有商家规则、按题里的 `shops` 一家一家开店（顺序也照题里的），
//     开完用生产那个 `ScreenshotCloudReader.shopNames(context:)` 读回来，和题里的 `shops` 一模一样才往下走（不一样 ⇒ `errors.jsonl`、跳过这题）。
//   · 字 = `ocr_text` 先过 `DraftAudit.normalizeSuperscriptPrices`（和 `SmartLedgerImageIntent.perform` 第 1.5 步同一个调用，还原上标便士）；
//     `rawText` 原样给落点（落点要用它造上标便士的反向候选）；没有图，所以 `glyphVote` 是 nil。
//   · 3 次「掌柜 AI」：`ScreenshotCloudReader.read` → 一份 `Attempt`；用上了（`accepted`）⇒ 落点收那份结果（`readBy: .keeperAI`）；
//     别的（作废 / 没发）⇒ 落点走本机草稿（`aiResult: nil`、`readBy: .heuristic`），这就是生产上用户看到的。
//     传输出错 / 超时（`failed`）⇒ 不进 `results.jsonl`，进 `errors.jsonl`（出题说明 §5.1：它们不是模型的错，不能算成 0 分，修好重跑）。
//   · 1 次「本机草稿」：不问任何人，`status: "local"`，`sent` 写「本来会发」的（`ScreenshotCloudReader.prepare`，抹信息的门槛靠它不花钱就能量）。
//   · 每一次一行，字段照出题说明 §5.1；`landed` 是生产的落点函数（`SmartLedgerImageIntent.land`）算出来的草稿，判分脚本只比对、不重算。
//   · 每跑完一题就把行追加写进文件（中途崩了前面的还在）；输出文件夹里另写 `run.json`（开始 / 结束时刻 UTC、档位、题数、清单）。
//
//  ## 环境（全由测试进程的环境变量给；`scripts/v7/ai/shot-eval-run.sh` 经 `TEST_RUNNER_` 前缀交进来）
//
//   · 同意、卡版本、订阅：一律不碰真存储 —— `ScreenshotCloudReader` 的 `permitted` 注入成 `{ true }`，传输是假的 / 文件桥的，不走 `RelayTransport`。
//   · 主币种：只经 `land(homeCurrency:)` 这一个参数进去。核过 `land` 的整条调用链（`DraftAudit.heuristicDraft` / `decideCurrency` / `audit`、
//     `TransactionManager.recentCurrencies` / `merchantCurrencyHistory` / `getAllCategoryNames`、`ruleDefaultCategory`）：没有一处读全局 `HomeCurrency.current`
//     （读它的是写库那几条路，`land` 不走），所以不用在测试期间临时改全局设置。
//   · 店面：`land` 和 `ScreenshotCloudReader.read` 都不看店面（内地那道门在 `perform` 里、`covers` 之前），入口也不用设。
//   · 面包屑：`land` 会写 `LedgerDiagnostics`；整趟用 `LedgerDiagnostics.$isMuted.withValue(true)` 包住，不污染模拟器里的诊断记录。
//   · 题目文件夹 / 输出文件夹路径里带 `held-out` / `heldout`（或 `held_out`、`held out`）的直接拒绝；题里 `split` 是 `heldout`（或题号 `ho-` 开头）的也拒绝，
//     整趟一题都不跑（这一轮不跑留出那份）。
//
//  ## 上游两档（`ST_SHOT_EVAL_UPSTREAM`）
//
//   · `sheet`（默认）：假传输按「答卷」回话（`ST_SHOT_EVAL_SHEET` = `perfect` / `blank` / `wrong`），照出题说明 §5.12 从题里的期望拼。
//     回话里的 `model` 写 `sheet-<perfect|blank|wrong>`，入口核它；`stop_reason` = `end_turn`，`usage` 全 0。
//     金额按**数值**去「这一次真发出去的候选」里找那一串（候选的写法是 `DraftAudit.formatAmount` 出的 `%.2f`）；找不到就照 `%.2f` 写，
//     这一行会作废成 `amount_not_listed` —— 这正是满分自检要抓的东西，这几题记进 `run.json` 的 `perfect_amount_not_listed`。
//   · `bridge`：复用 `KeeperHeadlessBridgeTransport`（对面那台 `scripts/v7/ai/shot-bridge.py` 代发，令牌只在对面）。
//     截止时间用桥的超时（`ST_SHOT_EVAL_BRIDGE_TIMEOUT`，默认 120 秒）再加 30 秒（给「许不许 → 抹信息 → 握手」留余地；30 是工程取值），
//     不是生产的 10 秒：评测要量真实时延，超过 10 秒的照样判分，只由判分脚本报比例。回话里的 `model` 必须是 `claude-haiku-5-5`，不是的整行进 `errors.jsonl`。
//   · ⛔ 没有直连转发服务那一档：环境里有名字像令牌的变量就停（照 `KeeperHeadlessEval.tokenLikeNames`，只报变量名）。
//
//  ## `attempts`
//
//  = 这一次读实际交给上游的请求数。先用一层包着的传输数 `send` 被调了几次（`ScreenshotCloudReader` 一次读只发一回，所以是 1）；
//  文件桥那一档另看桥目录里最大的请求编号这一次涨了几个（`KeeperHeadlessBridgeTransport.highestNumber`）——
//  `upstream_bad_output` 的重发发生在桥传输里面、`send` 数不到，编号涨得多就是重发过。取两者较大的。
//  ⚠️ 编号只有在对面把办完的请求留在 `requests/` 或 `done/` 里时才数得到；数不到时 `attempts` 偏小（只会偏小、不会偏大）。
//

#if DEBUG

import Foundation
import SwiftData

@MainActor
enum ScreenshotEvalDriver {

    /// 评测要的模型（出题说明 §5.1）。
    static let modelWanted = "claude-haiku-5-5"

    /// 文件桥那一档里，整段截止 = 桥的超时 + 这一点余量（秒）。
    static let bridgeDeadlineMargin: TimeInterval = 30
    /// 答卷那一档的整段截止（秒）：假传输立刻回话，这里只防抹信息之类意外卡住。
    static let sheetDeadline: TimeInterval = 120

    /// 一道题跑几次掌柜 AI（出题说明 §5.1：3 次，`rep` 写 `"1"` / `"2"` / `"3"`）。
    static let repetitions = 3

    // MARK: - 配置

    enum Tier: String {
        case sheet, bridge
    }

    /// 答卷的种类（出题说明 §5.12）。
    enum AnswerSheet: String, CaseIterable {
        /// 把期望当成回话喂进去。
        case perfect
        /// 每题都回 `amount: "none"`（其余格照满分）。
        case blank
        /// 金额取候选里数值最大的、商家取文字第一行、店取名单第一家、日期 none、币种照满分、付款方式 none。
        case wrong
    }

    struct Config {
        var questions: URL
        var out: URL
        var tier: Tier
        var sheet: AnswerSheet?
        var bridge: KeeperHeadlessBridge.Config?
        /// App 的提交号（`shot-eval-run.sh` 经 `ST_SHOT_EVAL_APP_COMMIT` 传进来；拿不到就不写进 `run.json`）。
        var appCommit: String?
        /// 一次读的整段截止（秒）。
        var deadline: TimeInterval
    }

    enum SetupError: Error, CustomStringConvertible {
        case tokenInEnvironment(String)
        case missing(String)
        case unknownUpstream(String)
        case unknownSheet(String)
        case bridgeNotConfigured(String)
        case heldOut(String)
        case unreadableQuestions(String)
        case outputNotEmpty(String)

        var description: String {
            switch self {
            case .tokenInEnvironment(let names):
                return "测试进程的环境里有令牌类变量（\(names)）：经 TEST_RUNNER_ 传进来的变量会被写进 xcresult。"
                    + "先删掉这些变量、把这次的结果包当作已泄露处理；跑题入口不需要任何令牌"
            case .missing(let what): return "没给 \(what)"
            case .unknownUpstream(let s): return "ST_SHOT_EVAL_UPSTREAM 不认识：\(s)（sheet | bridge；没有直连转发服务那一档）"
            case .unknownSheet(let s): return "ST_SHOT_EVAL_SHEET 不认识：\(s)（perfect | blank | wrong）"
            case .bridgeNotConfigured(let s): return "文件桥没配好：\(s)"
            case .heldOut(let s): return "这一轮不跑留出那份，拒绝：\(s)"
            case .unreadableQuestions(let s): return "题目文件夹读不了：\(s)"
            case .outputNotEmpty(let s): return "输出文件夹里已经有 \(s)：不覆盖，换一个新文件夹"
            }
        }
    }

    /// 从环境变量定配置。名字像令牌的变量在 ⇒ 抛错、一题不跑。
    static func config(environment env: [String: String]) throws -> Config {
        let tokens = KeeperHeadlessEval.tokenLikeNames(env)
        guard tokens.isEmpty else { throw SetupError.tokenInEnvironment(tokens.joined(separator: ", ")) }
        guard let dir = env["ST_SHOT_EVAL_DIR"], !dir.isEmpty else { throw SetupError.missing("ST_SHOT_EVAL_DIR（题目文件夹）") }
        guard let out = env["ST_SHOT_EVAL_OUT"], !out.isEmpty else { throw SetupError.missing("ST_SHOT_EVAL_OUT（输出文件夹）") }
        let commit = env["ST_SHOT_EVAL_APP_COMMIT"].flatMap { (value: String) -> String? in value.isEmpty ? nil : value }
        let questions = URL(fileURLWithPath: dir, isDirectory: true)
        let outURL = URL(fileURLWithPath: out, isDirectory: true)

        switch env["ST_SHOT_EVAL_UPSTREAM"] ?? "sheet" {
        case "sheet", "":
            let raw = env["ST_SHOT_EVAL_SHEET"] ?? ""
            guard !raw.isEmpty else { throw SetupError.missing("ST_SHOT_EVAL_SHEET（perfect | blank | wrong）") }
            guard let sheet = AnswerSheet(rawValue: raw) else { throw SetupError.unknownSheet(raw) }
            return Config(questions: questions, out: outURL, tier: .sheet, sheet: sheet, bridge: nil,
                          appCommit: commit, deadline: sheetDeadline)
        case "bridge":
            guard let path = env["ST_SHOT_EVAL_BRIDGE_DIR"], !path.isEmpty else {
                throw SetupError.bridgeNotConfigured("没给 ST_SHOT_EVAL_BRIDGE_DIR")
            }
            var bridge = KeeperHeadlessBridge.Config(dir: URL(fileURLWithPath: path, isDirectory: true))
            if let raw = env["ST_SHOT_EVAL_BRIDGE_TIMEOUT"] {
                guard let s = TimeInterval(raw), s > 0 else { throw SetupError.bridgeNotConfigured("ST_SHOT_EVAL_BRIDGE_TIMEOUT 要大于 0 的秒数") }
                bridge.timeout = s
            }
            if let raw = env["ST_SHOT_EVAL_BRIDGE_ALIVE_WAIT"] {
                guard let s = TimeInterval(raw), s >= 0 else { throw SetupError.bridgeNotConfigured("ST_SHOT_EVAL_BRIDGE_ALIVE_WAIT 要不小于 0 的秒数") }
                bridge.aliveWait = s
            }
            if let raw = env["ST_SHOT_EVAL_BRIDGE_STALE_AFTER"] {
                guard let s = TimeInterval(raw), s > 0 else { throw SetupError.bridgeNotConfigured("ST_SHOT_EVAL_BRIDGE_STALE_AFTER 要大于 0 的秒数") }
                bridge.staleAfter = s
            }
            return Config(questions: questions, out: outURL, tier: .bridge, sheet: nil, bridge: bridge,
                          appCommit: commit, deadline: bridge.timeout + bridgeDeadlineMargin)
        case let other:
            throw SetupError.unknownUpstream(other)
        }
    }

    // MARK: - 留出那份：路径和题里都拒绝

    /// 路径（原样、解开符号链接、规范化三种写法任一种）里带 `held-out` / `heldout` / `held_out` / `held out`（不分大小写）。
    static func isHeldOutPath(_ url: URL) -> Bool {
        let spellings = [url.path, url.resolvingSymlinksInPath().path, url.standardizedFileURL.path]
        for spelling in spellings {
            if spelling.lowercased().range(of: "held[-_ ]?out", options: .regularExpression) != nil { return true }
        }
        return false
    }

    // MARK: - 题

    /// 题里入口要用的那几格（字段说明见 `出题说明.md` §4.2）。
    struct Question: Equatable {
        var id: String
        var split: String
        var homeCurrency: String
        var shops: [String]
        var ocrText: String
        var expectAmount: String
        var merchantOK: [String]
        var shopsOK: [String]
        var dateTrue: String?
        var currencyOK: [String]
        var cardOK: [[String]]?
    }

    /// 读一个文件夹里的全部 `*.jsonl`（按文件名排、行按先后）。按字节 0x0A 切行（题里的 `ocr_text` 可能带原样的 U+2028 之类，不能用 `.newlines` 切）。
    /// 读不懂的行、缺格的行、重号的题 ⇒ 记在 `issues`（`文件名:行号 原因`），不进 `questions`。
    static func loadQuestions(in folder: URL) throws -> (questions: [Question], issues: [String]) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw SetupError.unreadableQuestions("不是一个文件夹")
        }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".jsonl") }.sorted()
        } catch {
            throw SetupError.unreadableQuestions("列不出文件")
        }
        guard !names.isEmpty else { throw SetupError.unreadableQuestions("里面没有 *.jsonl") }

        var questions: [Question] = []
        var issues: [String] = []
        var seen: Set<String> = []
        for name in names {
            guard let data = try? Data(contentsOf: folder.appending(path: name)) else {
                issues.append("\(name) 读不了")
                continue
            }
            let lines = data.split(separator: 0x0A, omittingEmptySubsequences: false)
            for (index, slice) in lines.enumerated() {
                var bytes = Data(slice)
                if bytes.last == 0x0D { bytes.removeLast() }
                if bytes.allSatisfy({ $0 == 0x20 || $0 == 0x09 }) { continue }
                let place = "\(name):\(index + 1)"
                guard let json = try? AssistantJSON.parse(bytes), json.objectValue != nil else {
                    issues.append("\(place) 不是 JSON 对象")
                    continue
                }
                guard let parsed = parseQuestion(from: json) else {
                    issues.append("\(place) 缺格或格的类型不对")
                    continue
                }
                guard seen.insert(parsed.id).inserted else {
                    issues.append("\(place) 题号重复 \(parsed.id)")
                    continue
                }
                questions.append(parsed)
            }
        }
        return (questions, issues)
    }

    private static func parseQuestion(from json: AssistantJSON) -> Question? {
        guard let id = json["id"]?.stringValue,
              let home = json["home_currency"]?.stringValue,
              let shopsJSON = json["shops"]?.arrayValue,
              let ocr = json["ocr_text"]?.stringValue,
              let expect = json["expect"],
              let amount = expect["amount"]?.stringValue else { return nil }
        let shops = shopsJSON.compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        guard shops.count == shopsJSON.count else { return nil }
        let merchantOK = (expect["merchant_ok"]?.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        let shopsOK = (expect["shops_ok"]?.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        let currencyOK = (expect["currency_ok"]?.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        var cardOK: [[String]]?
        if let groups = expect["card_ok"]?.arrayValue {
            cardOK = groups.map { (group: AssistantJSON) -> [String] in
                (group.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
            }
        }
        return Question(id: id,
                        split: json["split"]?.stringValue ?? "",
                        homeCurrency: home,
                        shops: shops,
                        ocrText: ocr,
                        expectAmount: amount,
                        merchantOK: merchantOK,
                        shopsOK: shopsOK,
                        dateTrue: expect["date_true"]?.stringValue,
                        currencyOK: currencyOK,
                        cardOK: cardOK)
    }

    // MARK: - 一题的世界

    private struct World {
        let container: ModelContainer
        let context: ModelContext
        let manager: TransactionManager
    }

    /// 全新的内存账本：没有一笔账、没有商家规则；店 = 题里的 `shops`（顺序照题里的），再加一行「其他」（和真账本一样：它永远在，只是不进店名单）。
    /// 内置店的规范名用内置的图标和 `systemKey`（改过名的内置店在这里看起来就是自己开的店——店名单只看名字，不影响发出去的字）；别的当用户自己开的店。
    private static func makeWorld(shops: [String]) throws -> World {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let now = Date()
        for (index, name) in shops.enumerated() {
            if let builtIn = DefaultShops.shop(canonicalName: name), builtIn.systemKey != "other" {
                context.insert(TransactionCategory(name: builtIn.canonicalName, systemKey: builtIn.systemKey,
                                                   iconName: builtIn.iconName, sortOrder: index, createdAt: now))
            } else {
                context.insert(TransactionCategory(name: name, iconName: "unfiled", sortOrder: index,
                                                   isUserCreated: true, createdAt: now))
            }
        }
        if let other = DefaultShops.shop(systemKey: "other") {
            context.insert(TransactionCategory(name: other.canonicalName, systemKey: other.systemKey,
                                               iconName: other.iconName, sortOrder: shops.count, createdAt: now))
        }
        try context.save()
        return World(container: container, context: context, manager: TransactionManager(context: context))
    }

    // MARK: - 跑

    struct Summary: Equatable {
        /// 题目文件夹里读到的题数。
        var questions = 0
        /// 真正开跑的题数（读得懂、店名单对得上）。
        var questionsRun = 0
        /// 写进 `results.jsonl` 的行数。
        var rows = 0
        /// 写进 `errors.jsonl` 的条数（含读不懂的题行）。
        var errors = 0
        /// `status/reason` → 次数（AI 那几次；本机那一行记作 `local`）。
        var statusCounts: [String: Int] = [:]
    }

    /// 跑一个题目文件夹。整趟静音面包屑。拒绝的情形（留出那份 / 输出文件夹不空 / 桥不在）⇒ 抛错、一题不跑（桥中途停了：抛错，前面的行和 `run.json` 都已写好）。
    static func run(config: Config) async throws -> Summary {
        try await LedgerDiagnostics.$isMuted.withValue(true) {
            try await Self.runMuted(config: config)
        }
    }

    private static func runMuted(config: Config) async throws -> Summary {
        guard !isHeldOutPath(config.questions) else { throw SetupError.heldOut("题目文件夹路径里带 held-out（\(config.questions.lastPathComponent)）") }
        guard !isHeldOutPath(config.out) else { throw SetupError.heldOut("输出文件夹路径里带 held-out") }
        let loaded = try loadQuestions(in: config.questions)
        if let bad = loaded.questions.first(where: { $0.split == "heldout" || $0.id.hasPrefix("ho-") }) {
            throw SetupError.heldOut("题 \(bad.id) 是留出那份的")
        }

        let fm = FileManager.default
        try fm.createDirectory(at: config.out, withIntermediateDirectories: true)
        for name in ["results.jsonl", "errors.jsonl", "run.json"] where fm.fileExists(atPath: config.out.appending(path: name).path) {
            throw SetupError.outputNotEmpty(name)
        }

        let link = try await connectBridge(config)

        let session = Session(config: config, bridge: link.bridge, alive: link.alive, totalQuestions: loaded.questions.count)
        defer { session.close() }
        fm.createFile(atPath: session.resultsURL.path, contents: nil)
        for issue in loaded.issues {
            session.logError(id: nil, rep: nil, reason: "bad_question_line", detail: issue)
        }
        session.writeRunInfo(finished: nil, aborted: nil)

        do {
            for question in loaded.questions {
                try link.monitor?.check()
                await runQuestion(question, session: session)
            }
        } catch {
            session.writeRunInfo(finished: Date(), aborted: String(describing: error))
            throw error
        }
        session.writeRunInfo(finished: Date(), aborted: nil)
        return session.summary
    }

    /// 文件桥那一档：先等心跳新了再碰 requests/（对面每次启动桥会把里面剩下的文件都挪走）；心跳不新 / 桥停着 / 目录不对 ⇒ 抛错、一题不跑。
    /// sheet 档什么都不连，三样都是 nil。
    private static func connectBridge(_ config: Config) async throws
    -> (bridge: KeeperHeadlessBridgeTransport?, monitor: KeeperHeadlessBridge.Monitor?, alive: KeeperHeadlessBridge.Alive?) {
        guard let bridgeConfig = config.bridge else { return (nil, nil, nil) }
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: bridgeConfig.dir.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw SetupError.bridgeNotConfigured("ST_SHOT_EVAL_BRIDGE_DIR 不是一个目录")
        }
        let alive = try await KeeperHeadlessBridge.waitAlive(bridgeConfig)
        for sub in ["requests", "responses"] {
            var subIsDirectory: ObjCBool = false
            guard fm.fileExists(atPath: bridgeConfig.dir.appending(path: sub).path, isDirectory: &subIsDirectory), subIsDirectory.boolValue else {
                throw SetupError.bridgeNotConfigured("ST_SHOT_EVAL_BRIDGE_DIR 下面没有 \(sub)/（对面的桥建的；不是对的目录？）")
            }
        }
        return (KeeperHeadlessBridgeTransport(config: bridgeConfig), KeeperHeadlessBridge.Monitor(config: bridgeConfig), alive)
    }

    // MARK: 一题

    private static func runQuestion(_ q: Question, session: Session) async {
        do {
            try await runQuestionThrowing(q, session: session)
        } catch {
            session.logError(id: q.id, rep: nil, reason: "driver_error", detail: String(describing: error))
        }
    }

    private static func runQuestionThrowing(_ q: Question, session: Session) async throws {
        let world = try makeWorld(shops: q.shops)
        let names = ScreenshotCloudReader.shopNames(context: world.context)
        guard names == q.shops else {
            session.logError(id: q.id, rep: nil, reason: "shops_mismatch",
                             detail: "题里的店名单 \(q.shops)；发出去的会是 \(names)")
            return
        }
        session.tally.questionsRun += 1

        // 和 `perform` 第 1.5 步同一个调用（还原上标便士）。
        let (text, restored) = DraftAudit.normalizeSuperscriptPrices(q.ocrText)
        // 生产里 `perform` 在问 AI 之前还有一道拒绝闸门（第 1.6 步）；这里不拦（题照跑），只把会被它拦住的题记进 `run.json`，好让出题的人看。
        if DraftAudit.nonPaymentCaptureReason(ocrText: text) != nil {
            session.tally.rejectGateHits.append(q.id)
        }
        session.bridge?.resetForTask()

        // 本机那一次「本来会发」的（三次掌柜 AI 发出去的应当和它一样）。
        let localPrepared = await ScreenshotCloudReader.prepare(ocrText: text, shops: names)

        // 3 次掌柜 AI。
        var skippedReps: [String] = []
        for rep in 1...repetitions {
            if session.bridge?.failed == true {
                skippedReps.append(String(rep))
                continue
            }
            await runRep(rep, q: q, text: text, restored: restored, names: names, world: world,
                         localPrepared: localPrepared, session: session)
        }
        if !skippedReps.isEmpty {
            session.logError(id: q.id, rep: nil, reason: "bridge_failed_reps_skipped",
                             detail: "文件桥这一题没办成（等回复超时 / 对面回 bridge_error），第 \(skippedReps.joined(separator: "、")) 次没跑")
        }

        // 1 次本机草稿。
        let landing = await SmartLedgerImageIntent.land(aiResult: nil, aiFailure: .appleIntelligenceNotEnabled, readBy: .heuristic,
                                                        text: text, rawText: q.ocrText, superscriptRestored: restored,
                                                        glyphVote: nil, manager: world.manager, homeCurrency: q.homeCurrency)
        let row = resultRow(q: q, rep: "local", runDate: ymd(Date()), status: "local", reason: nil,
                            prepared: localPrepared, raw: nil, landing: landing,
                            model: nil, stopReason: nil, usage: nil, latencyMs: nil, attempts: 0)
        session.logResult(row, key: "local")
        withExtendedLifetime(world.container) {}   // 内存库的容器撑到这一题收尾
    }

    private static func runRep(_ rep: Int, q: Question, text: String, restored: Bool, names: [String], world: World,
                               localPrepared: ScreenshotCloudReader.Prepared, session: Session) async {
        let repName = String(rep)
        let inner: any AssistantTransport
        var sheetTransport: ShotEvalSheetTransport?
        if let bridge = session.bridge {
            inner = bridge
        } else {
            let sheet = ShotEvalSheetTransport(sheet: session.config.sheet ?? .perfect, question: q)
            sheetTransport = sheet
            inner = sheet
        }
        let counting = ShotEvalCountingTransport(inner: inner)
        // permitted = 一律许：同意、卡版本、订阅都不碰真存储（只有这一处决定「许不许」）。
        let reader = ScreenshotCloudReader(transport: counting, permitted: { true }, deadline: session.config.deadline)

        let exchangesBefore = session.bridgeExchangeNumber()
        let attempt = await reader.read(ocrText: text, shops: names)
        let exchanges = max(0, session.bridgeExchangeNumber() - exchangesBefore)
        let attempts = max(counting.sendCount, exchanges)

        if sheetTransport?.amountNotListed == true, !session.tally.perfectNotListed.contains(q.id) {
            session.tally.perfectNotListed.append(q.id)
        }

        // 没办成的：进 errors.jsonl，不进 results.jsonl。
        switch attempt.status {
        case .failed:
            var detail = "attempts=\(attempts)"
            let failure = failureWords(attempt.failure)
            if let notes = session.bridge?.bridgeErrors, !notes.isEmpty {
                detail += "；对面回的 bridge_error：" + String(notes.joined(separator: " | ").prefix(200))
            }
            if let name = failure.detail { detail += "；" + name }
            session.logError(id: q.id, rep: repName, reason: failure.reason, detail: detail, latencyMs: attempt.latencyMs)
            return
        case .notSent where attempt.notSent == .notAllowed:
            session.logError(id: q.id, rep: repName, reason: "not_allowed", detail: "permitted 注入成了 { true }，不该走到这里")
            return
        default:
            break
        }

        // 答题的模型要核（出题说明 §5.1）：bridge 档必须是 claude-haiku-5-5，sheet 档是 sheet-<答卷>。
        if attempt.status == .accepted || attempt.status == .void {
            let wanted = session.wantedModel
            if attempt.model != wanted {
                session.logError(id: q.id, rep: repName, reason: "model_not_wanted",
                                 detail: "要的是 \(wanted)，回话里是 \(attempt.model ?? "（没有）")", latencyMs: attempt.latencyMs)
                return
            }
        }

        guard let prepared = attempt.prepared else {
            session.logError(id: q.id, rep: repName, reason: "no_prepared", detail: "status=\(attempt.status.rawValue) 却没有「本来会发」的那份")
            return
        }
        if prepared.text != localPrepared.text || prepared.amounts != localPrepared.amounts || prepared.shops != localPrepared.shops {
            if !session.tally.sentDiffersFromLocal.contains(q.id) { session.tally.sentDiffersFromLocal.append(q.id) }
        }

        let landing: ScreenshotLanding
        if attempt.status == .accepted, let fields = attempt.fields {
            landing = await SmartLedgerImageIntent.land(aiResult: fields.asResult, aiFailure: nil, readBy: .keeperAI,
                                                        text: text, rawText: q.ocrText, superscriptRestored: restored,
                                                        glyphVote: nil, manager: world.manager, homeCurrency: q.homeCurrency)
        } else {
            // 生产上「没读成」就落回本机草稿；`aiFailure` 用哪一种不影响落点（只决定确认框第一行印哪句原因，草稿和审计只看「有没有失败」），这里随手用一种。
            landing = await SmartLedgerImageIntent.land(aiResult: nil, aiFailure: .appleIntelligenceNotEnabled, readBy: .heuristic,
                                                        text: text, rawText: q.ocrText, superscriptRestored: restored,
                                                        glyphVote: nil, manager: world.manager, homeCurrency: q.homeCurrency)
        }
        let runDate = ymd(Date())

        var reason: String?
        switch attempt.status {
        case .void: reason = attempt.void?.rawValue
        case .notSent: reason = attempt.notSent?.rawValue
        default: reason = nil
        }
        let row = resultRow(q: q, rep: repName, runDate: runDate, status: attempt.status.rawValue, reason: reason,
                            prepared: prepared, raw: attempt.raw, landing: landing,
                            model: attempt.model, stopReason: attempt.stopReason?.rawValue, usage: attempt.usage,
                            latencyMs: attempt.latencyMs, attempts: attempts)
        var key = attempt.status.rawValue
        if let reason { key += "/" + reason }
        session.logResult(row, key: key)
    }

    private static func failureWords(_ failure: ScreenshotCloudReader.FailReason?) -> (reason: String, detail: String?) {
        switch failure {
        case .timeout?: return ("timeout", nil)
        case .transport(let typeName)?: return ("transport_error", "错误类型 \(typeName)")
        case nil: return ("failed", nil)
        }
    }

    // MARK: 一行

    /// 出题说明 §5.1 的一行（`rep` 本机那次写 `"local"`；没有的格写 null）。
    private static func resultRow(q: Question, rep: String, runDate: String, status: String, reason: String?,
                                  prepared: ScreenshotCloudReader.Prepared?, raw: ScreenshotCloudPrompt.RawFields?,
                                  landing: ScreenshotLanding, model: String?, stopReason: String?,
                                  usage: AssistantUsage?, latencyMs: Int?, attempts: Int) -> AssistantJSON {
        var row: [String: AssistantJSON] = [:]
        row["id"] = .string(q.id)
        row["rep"] = .string(rep)
        row["run_date"] = .string(runDate)
        row["status"] = .string(status)
        row["reason"] = ShotEvalJSON.string(reason)
        row["sent"] = sentJSON(prepared)
        row["raw"] = rawJSON(raw)
        row["landed"] = landedJSON(landing.draft)
        row["read_by"] = .string(landing.readBy.rawValue)
        row["model"] = ShotEvalJSON.string(model)
        row["stop_reason"] = ShotEvalJSON.string(stopReason)
        row["usage"] = usageJSON(usage)
        row["latency_ms"] = ShotEvalJSON.int(latencyMs)
        row["attempts"] = ShotEvalJSON.int(attempts)
        row["scrub"] = scrubJSON(prepared?.scrub)
        return .object(row)
    }

    private static func sentJSON(_ prepared: ScreenshotCloudReader.Prepared?) -> AssistantJSON {
        guard let prepared else { return .null }
        var sent: [String: AssistantJSON] = [:]
        sent["text"] = .string(prepared.text)
        sent["amounts"] = .array(prepared.amounts.map { (item: String) -> AssistantJSON in .string(item) })
        sent["shops"] = .array(prepared.shops.map { (item: String) -> AssistantJSON in .string(item) })
        return .object(sent)
    }

    private static func rawJSON(_ raw: ScreenshotCloudPrompt.RawFields?) -> AssistantJSON {
        guard let raw else { return .null }
        var out: [String: AssistantJSON] = [:]
        out["merchant"] = .string(raw.merchant)
        out["amount"] = .string(raw.amount)
        out["currency"] = .string(raw.currency)
        out["category"] = .string(raw.category)
        out["date"] = .string(raw.date)
        out["cardName"] = .string(raw.cardName)
        return .object(out)
    }

    /// 落点算出来的草稿六格。`category` 原样（「没分类」时就是 `Uncategorized`，判分脚本认 `""` / `Uncategorized` / `Other`）；
    /// `card` 没有（nil 或空白）写 null；`date` 是手机本地时区的 `yyyy-MM-dd`。
    private static func landedJSON(_ draft: TransactionDraft) -> AssistantJSON {
        var out: [String: AssistantJSON] = [:]
        out["amount"] = .number(draft.amount)
        out["merchant"] = .string(draft.merchant)
        out["category"] = .string(draft.categoryName)
        out["date"] = .string(ymd(draft.date))
        out["currency"] = .string(draft.currency)
        var card: String?
        if let name = draft.cardName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { card = name }
        out["card"] = ShotEvalJSON.string(card)
        return .object(out)
    }

    private static func usageJSON(_ usage: AssistantUsage?) -> AssistantJSON {
        guard let usage else { return .null }
        var out: [String: AssistantJSON] = [:]
        out["input_tokens"] = ShotEvalJSON.int(usage.inputTokens)
        out["output_tokens"] = ShotEvalJSON.int(usage.outputTokens)
        out["cache_creation_input_tokens"] = ShotEvalJSON.int(usage.cacheWriteTokens)
        out["cache_read_input_tokens"] = ShotEvalJSON.int(usage.cacheReadTokens)
        return .object(out)
    }

    /// 抹信息各类抹了几处（只给数，不给字）。`number` 里含按标签抹的短号码（`labeled_short` 是其中按标签抹的）。
    private static func scrubJSON(_ outcome: ScreenshotTextScrubber.Outcome?) -> AssistantJSON {
        guard let outcome else { return .null }
        var out: [String: AssistantJSON] = [:]
        out["email"] = ShotEvalJSON.int(outcome.counts[.email] ?? 0)
        out["phone"] = ShotEvalJSON.int(outcome.counts[.phone] ?? 0)
        out["address"] = ShotEvalJSON.int(outcome.counts[.address] ?? 0)
        out["number"] = ShotEvalJSON.int(outcome.counts[.number] ?? 0)
        out["labeled_short"] = ShotEvalJSON.int(outcome.labeledShortNumbers)
        out["omitted"] = ShotEvalJSON.int(outcome.omittedCharacters)
        return .object(out)
    }

    /// 手机本地时区的 `yyyy-MM-dd`（和 `TransactionDraft.parseAIDate` 解析时用的时区一致）。
    static func ymd(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    // MARK: - 一趟的现场（写文件、记数）

    /// 一趟里会变的东西。
    struct Tally {
        var questionsRun = 0
        var rows = 0
        var errors = 0
        var statusCounts: [String: Int] = [:]
        var perfectNotListed: [String] = []
        var rejectGateHits: [String] = []
        var sentDiffersFromLocal: [String] = []
    }

    @MainActor
    final class Session {
        let config: Config
        let bridge: KeeperHeadlessBridgeTransport?
        private let alive: KeeperHeadlessBridge.Alive?
        private let totalQuestions: Int
        private let started = Date()
        private let results: ShotEvalLineWriter
        private let errorsOut: ShotEvalLineWriter
        var tally = Tally()

        init(config: Config, bridge: KeeperHeadlessBridgeTransport?, alive: KeeperHeadlessBridge.Alive?, totalQuestions: Int) {
            self.config = config
            self.bridge = bridge
            self.alive = alive
            self.totalQuestions = totalQuestions
            results = ShotEvalLineWriter(url: config.out.appending(path: "results.jsonl"))
            errorsOut = ShotEvalLineWriter(url: config.out.appending(path: "errors.jsonl"))
        }

        var resultsURL: URL { config.out.appending(path: "results.jsonl") }

        /// 回话里的 `model` 应当是什么：bridge 档 = 评测要的那个；sheet 档 = `sheet-<答卷>`。
        var wantedModel: String {
            switch config.tier {
            case .bridge: return ScreenshotEvalDriver.modelWanted
            case .sheet: return "sheet-" + (config.sheet?.rawValue ?? "perfect")
            }
        }

        var summary: Summary {
            Summary(questions: totalQuestions, questionsRun: tally.questionsRun, rows: tally.rows,
                    errors: tally.errors, statusCounts: tally.statusCounts)
        }

        /// 桥目录里现在最大的请求编号（没有桥 = 0）。
        func bridgeExchangeNumber() -> Int {
            guard let bridgeConfig = config.bridge else { return 0 }
            return KeeperHeadlessBridgeTransport.highestNumber(in: bridgeConfig.dir)
        }

        func logResult(_ row: AssistantJSON, key: String) {
            do {
                try results.append(row)
                tally.rows += 1
                tally.statusCounts[key, default: 0] += 1
            } catch {
                logError(id: row["id"]?.stringValue, rep: row["rep"]?.stringValue, reason: "write_failed", detail: "results.jsonl 写不进去")
            }
        }

        func logError(id: String?, rep: String?, reason: String, detail: String, latencyMs: Int? = nil) {
            var row: [String: AssistantJSON] = [:]
            row["id"] = ShotEvalJSON.string(id)
            row["rep"] = ShotEvalJSON.string(rep)
            row["reason"] = .string(reason)
            row["detail"] = .string(detail)
            row["latency_ms"] = ShotEvalJSON.int(latencyMs)
            tally.errors += 1
            try? errorsOut.append(.object(row))
        }

        func close() {
            results.close()
            errorsOut.close()
        }

        /// `run.json`：开始 / 结束时刻（UTC）、档位、答卷、题目文件夹、题数、几张清单。每次整份重写（先写开跑那一刻的，跑完再写完整的）。
        func writeRunInfo(finished: Date?, aborted: String?) {
            var info: [String: AssistantJSON] = [:]
            info["tier"] = .string(config.tier.rawValue)
            info["sheet"] = ShotEvalJSON.string(config.sheet?.rawValue)
            info["questions_dir"] = .string(config.questions.path)
            info["out_dir"] = .string(config.out.path)
            info["started_at"] = .string(ShotEvalJSON.utc(started))
            info["finished_at"] = ShotEvalJSON.string(finished.map { ShotEvalJSON.utc($0) })
            info["questions"] = ShotEvalJSON.int(totalQuestions)
            info["questions_run"] = ShotEvalJSON.int(tally.questionsRun)
            info["rows"] = ShotEvalJSON.int(tally.rows)
            info["errors"] = ShotEvalJSON.int(tally.errors)
            if let commit = config.appCommit { info["app_commit"] = .string(commit) }
            info["model_wanted"] = .string(wantedModel)
            info["deadline_s"] = .number(config.deadline)
            if let bridgeConfig = config.bridge {
                var bridgeInfo: [String: AssistantJSON] = [:]
                bridgeInfo["timeout_s"] = .number(bridgeConfig.timeout)
                bridgeInfo["stale_after_s"] = .number(bridgeConfig.staleAfter)
                if let skew = alive?.skew { bridgeInfo["heartbeat_skew_s"] = .number((skew * 10).rounded() / 10) }
                if let relayOK = alive?.relayOK { bridgeInfo["relay_ok"] = .bool(relayOK) }
                info["bridge"] = .object(bridgeInfo)
            }
            info["perfect_amount_not_listed"] = ShotEvalJSON.strings(tally.perfectNotListed)
            info["reject_gate_hits"] = ShotEvalJSON.strings(tally.rejectGateHits)
            info["sent_differs_from_local"] = ShotEvalJSON.strings(tally.sentDiffersFromLocal)
            var counts: [String: AssistantJSON] = [:]
            for (key, value) in tally.statusCounts { counts[key] = ShotEvalJSON.int(value) }
            info["status_counts"] = .object(counts)
            info["aborted"] = ShotEvalJSON.string(aborted)
            let url = config.out.appending(path: "run.json")
            try? Data((AssistantJSON.object(info).rendered() + "\n").utf8).write(to: url, options: .atomic)
        }
    }
}

// MARK: - 小工具

private enum ShotEvalJSON {
    static func string(_ value: String?) -> AssistantJSON {
        guard let value else { return .null }
        return .string(value)
    }

    static func int(_ value: Int?) -> AssistantJSON {
        guard let value else { return .null }
        return .number(Double(value))
    }

    static func strings(_ values: [String]) -> AssistantJSON {
        .array(values.map { (item: String) -> AssistantJSON in .string(item) })
    }

    /// `2026-12-10T13:05:00Z`（UTC）。
    static func utc(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }
}

/// 一行一行追加写（每写一行就落到文件里，中途崩了前面的还在）。第一次写才建文件。
private final class ShotEvalLineWriter {
    private let url: URL
    private var handle: FileHandle?

    init(url: URL) {
        self.url = url
    }

    func append(_ json: AssistantJSON) throws {
        if handle == nil {
            if !FileManager.default.fileExists(atPath: url.path) { FileManager.default.createFile(atPath: url.path, contents: nil) }
            let opened = try FileHandle(forWritingTo: url)
            try opened.seekToEnd()
            handle = opened
        }
        try handle?.write(contentsOf: Data((json.rendered() + "\n").utf8))
    }

    func close() {
        try? handle?.close()
        handle = nil
    }
}

/// 包一层数 `send` 被调了几次（`attempts` 的底数）。
private final class ShotEvalCountingTransport: AssistantTransport, @unchecked Sendable {
    private let inner: any AssistantTransport
    private let lock = NSLock()
    private var sends = 0

    init(inner: any AssistantTransport) {
        self.inner = inner
    }

    var sendCount: Int { lock.withLock { sends } }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        lock.withLock { sends += 1 }
        return try await inner.send(request)
    }
}

/// 这一次真发出去的那条 user 消息里的三样（`ScreenshotCloudPrompt.userText` 的 `{"amounts","shops","text"}`）。
private struct ShotEvalSentPayload {
    var amounts: [String]
    var shops: [String]
    var text: String

    init?(request: AssistantCloudRequest) {
        guard let user = request.messages.first,
              let block = user["content"]?.arrayValue?.first,
              let raw = block["text"]?.stringValue,
              let json = try? AssistantJSON.parse(raw) else { return nil }
        amounts = (json["amounts"]?.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        shops = (json["shops"]?.arrayValue ?? []).compactMap { (item: AssistantJSON) -> String? in item.stringValue }
        text = json["text"]?.stringValue ?? ""
    }
}

/// 「答卷」那一档的假传输（出题说明 §5.12）：按答卷从题里的期望拼回话，不连网。
private final class ShotEvalSheetTransport: AssistantTransport, @unchecked Sendable {
    private let sheet: ScreenshotEvalDriver.AnswerSheet
    private let question: ScreenshotEvalDriver.Question
    private let lock = NSLock()
    private var notListed = false

    init(sheet: ScreenshotEvalDriver.AnswerSheet, question: ScreenshotEvalDriver.Question) {
        self.sheet = sheet
        self.question = question
    }

    /// 满分答卷里：期望金额在这一次发出去的候选里按数值找不到。
    var amountNotListed: Bool { lock.withLock { notListed } }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        guard let sent = ShotEvalSentPayload(request: request) else { throw AssistantTransportError.malformed }
        var cells: [String: AssistantJSON] = [:]
        let answer = compose(sent)
        cells["merchant"] = .string(answer.merchant)
        cells["amount"] = .string(answer.amount)
        cells["currency"] = .string(answer.currency)
        cells["category"] = .string(answer.category)
        cells["date"] = .string(answer.date)
        cells["cardName"] = .string(answer.cardName)
        let body = AssistantJSON.object(cells).rendered()
        return AssistantCloudResponse(content: [["type": "text", "text": .string(body)]],
                                      stopReason: .endTurn, usage: AssistantUsage(), model: "sheet-" + sheet.rawValue)
    }

    private struct Answer {
        var merchant: String
        var amount: String
        var currency: String
        var category: String
        var date: String
        var cardName: String
    }

    private func compose(_ sent: ShotEvalSentPayload) -> Answer {
        let merchantOK = question.merchantOK.first ?? ""
        var card = "none"
        if let group = question.cardOK?.first, !group.isEmpty { card = group.joined(separator: " ") }
        var answer = Answer(merchant: merchantOK.isEmpty ? "none" : merchantOK,
                            amount: "none",
                            currency: question.currencyOK.first ?? "none",
                            category: question.shopsOK.first ?? "",
                            date: question.dateTrue ?? "none",
                            cardName: card)
        switch sheet {
        case .perfect:
            answer.amount = perfectAmount(sent)
        case .blank:
            break
        case .wrong:
            answer.amount = largestAmount(sent)
            let firstLine = sent.text.components(separatedBy: "\n").first ?? ""
            answer.merchant = firstLine.isEmpty ? "none" : firstLine
            answer.category = sent.shops.first ?? ""
            answer.date = "none"
            answer.cardName = "none"
        }
        return answer
    }

    /// 满分：期望金额按数值去这一次发出去的候选里找那一串；找不到 ⇒ 照 `%.2f` 写（这一行会作废成 `amount_not_listed`），并记下来。
    private func perfectAmount(_ sent: ShotEvalSentPayload) -> String {
        if question.expectAmount == "none" { return "none" }
        guard let want = Double(question.expectAmount) else {
            lock.withLock { notListed = true }
            return question.expectAmount
        }
        for candidate in sent.amounts {
            if let value = Double(candidate), abs(value - want) < 0.005 { return candidate }
        }
        lock.withLock { notListed = true }
        return String(format: "%.2f", want)
    }

    /// 错答：候选里数值最大的那一串。
    private func largestAmount(_ sent: ShotEvalSentPayload) -> String {
        let best = sent.amounts.max { (a: String, b: String) -> Bool in
            (Double(a) ?? -Double.infinity) < (Double(b) ?? -Double.infinity)
        }
        return best ?? "none"
    }
}

#endif

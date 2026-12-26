//
//  KeeperHeadlessEval.swift
//  finance · v7 AI 接口批 · 第四轮 W9 / W9b：评测驱动 —— 读任务文件、一题一题跑、结果写 JSONL（审查清单 F1 第 5 条；对方 WIN-019）
//
//  一行一题（JSONL）。每题：内存库 + 底子（稿图夹具 / 刚装好的空账本）+ 种子（`seed`）、设置置回、全 App 的钟钉在这一题的「现在」，
//  再用 `KeeperHeadlessSession` 按 `steps` 一步步办，办完写一行结果。任务与结果的形状见 docs/v7/ai/W9-NOTES.md（接口第二版）。
//  结果文件：第一行（每跑一次追加一行）是运行信息 `{"run": {…}}`；已经有结果的 `id` 跳过（续跑）；文件桥没办成的题（超时 / 对面回 `bridge_error`）不进结果文件、
//  进 `<out>.unfinished.jsonl`（重跑时补）。`ST_EVAL_SHARED_WORLD=1`：不带种子、不带变体的题共用一个世界（见 `SharedWorld`）。
//
//  上游从哪来（`upstream(environment:)`，只认环境变量，⛔ 任务文件里不放地址和令牌）：
//    · `ST_EVAL_UPSTREAM=script`（默认）：每题自己带 `upstream_script`（形状同界面冒烟的 `ST_DEBUG_ASSISTANT_SCRIPT`，经 App 真正的解码器）；
//    · `refuse`：每次模型调用立刻回「连不上」—— 只过闸的一趟（对方请求一）；
//    · `bridge`（+ `ST_EVAL_BRIDGE_DIR`）：文件桥，请求体写进共享目录、对面代发（对方 Q4 选 b；见 `KeeperHeadlessUpstreams.swift`）。
//    · ⛔ 第一批的 `relay`（直连转发服务的开发旁路）**已去掉**：令牌经 `TEST_RUNNER_` 环境变量交给测试进程，会被 xcodebuild 写进 xcresult
//      （总控 11-13 核实）；对方已选文件桥，直连不是必须的。环境里出现令牌类变量 ⇒ 一题不跑、报清楚（只报变量名）。
//  ⛔ 只在 DEBUG 构建里；入口是单测 target 里的一条测试（`W9EvalDriverTests.runTaskFile`，给了 `ST_EVAL_TASKS` 才跑）。
//

#if DEBUG

import CryptoKit
import Foundation
import SwiftData

@MainActor
enum KeeperHeadlessEval {

    // MARK: - 上游

    enum Upstream {
        /// 每题自己带的脚本（`upstream_script`）。
        case script
        /// 立刻回错的替身（只过闸）。
        case refuse
        /// 文件桥。
        case bridge(KeeperHeadlessBridge.Config)
        /// 单测注入（所有题共用这一个传输）。
        case transport(any AssistantTransport)

        var name: String {
            switch self {
            case .script: return "script"
            case .refuse: return "refuse"
            case .bridge: return "bridge"
            case .transport: return "transport"
            }
        }
    }

    enum SetupError: Error, CustomStringConvertible {
        case relayRemoved
        case tokenInEnvironment(String)
        case unknownUpstream(String)
        case unreadableTasks(String)
        case bridgeNotConfigured(String)
        case bridgeNotAlive(String)
        case bridgeStopped(String)

        var description: String {
            switch self {
            case .relayRemoved:
                return "ST_EVAL_UPSTREAM=relay 已去掉：令牌经 TEST_RUNNER_ 环境变量交给测试进程会被 xcodebuild 写进 xcresult。"
                    + "要接真上游请用文件桥（ST_EVAL_UPSTREAM=bridge + ST_EVAL_BRIDGE_DIR，令牌只在对面那台机器上）"
            case .tokenInEnvironment(let names):
                return "测试进程的环境里有令牌类变量（\(names)）：经 TEST_RUNNER_ 传进来的变量会被写进 xcresult。"
                    + "先删掉这些变量、把这次的结果包当作已泄露处理；评测驱动不需要任何令牌"
            case .unknownUpstream(let s): return "ST_EVAL_UPSTREAM 不认识：\(s)（script | refuse | bridge）"
            case .unreadableTasks(let s): return "任务文件读不了：\(s)"
            case .bridgeNotConfigured(let s): return "文件桥没配好：\(s)"
            case .bridgeNotAlive(let s): return "文件桥对面不在（一题都没开始）：\(s)"
            case .bridgeStopped(let s): return "文件桥对面停了，跑到一半停下：\(s)"
            }
        }
    }

    static let upstreamEnvironment = "ST_EVAL_UPSTREAM"

    /// 环境里看着像令牌的变量名（只看名字、不读值；名字报出来，值不碰）。
    static func tokenLikeNames(_ env: [String: String]) -> [String] {
        env.keys.filter { key in
            guard !(env[key] ?? "").isEmpty else { return false }
            let k = key.uppercased()
            if k == RelayConfig.debugBypassEnvironment { return true }
            guard k.hasPrefix("ST_") else { return false }
            return k.contains("TOKEN") || k.contains("SECRET") || k.contains("API_KEY") || k.contains("BEARER")
        }.sorted()
    }

    /// 从环境变量定上游（见文件头）。令牌类变量在 / 选了已去掉的 `relay` / 文件桥缺目录 ⇒ 抛错，一题都不跑。
    static func upstream(environment env: [String: String]) throws -> Upstream {
        let tokens = tokenLikeNames(env)
        guard tokens.isEmpty else { throw SetupError.tokenInEnvironment(tokens.joined(separator: ", ")) }
        switch env[upstreamEnvironment] ?? "script" {
        case "script", "":
            return .script
        case "refuse":
            return .refuse
        case "bridge":
            guard let path = env["ST_EVAL_BRIDGE_DIR"], !path.isEmpty else { throw SetupError.bridgeNotConfigured("没给 ST_EVAL_BRIDGE_DIR") }
            var config = KeeperHeadlessBridge.Config(dir: URL(fileURLWithPath: path, isDirectory: true))
            if let raw = env["ST_EVAL_BRIDGE_TIMEOUT"] {
                guard let s = TimeInterval(raw), s > 0 else { throw SetupError.bridgeNotConfigured("ST_EVAL_BRIDGE_TIMEOUT 要大于 0 的秒数") }
                config.timeout = s
            }
            if let raw = env["ST_EVAL_BRIDGE_ALIVE_WAIT"] {
                guard let s = TimeInterval(raw), s >= 0 else { throw SetupError.bridgeNotConfigured("ST_EVAL_BRIDGE_ALIVE_WAIT 要不小于 0 的秒数") }
                config.aliveWait = s
            }
            if let raw = env["ST_EVAL_BRIDGE_STALE_AFTER"] {
                guard let s = TimeInterval(raw), s > 0 else { throw SetupError.bridgeNotConfigured("ST_EVAL_BRIDGE_STALE_AFTER 要大于 0 的秒数") }
                config.staleAfter = s
            }
            return .bridge(config)
        case "relay":
            throw SetupError.relayRemoved
        case let other:
            throw SetupError.unknownUpstream(other)
        }
    }

    // MARK: - 一题

    struct EvalTask {
        var id: String
        var raw: AssistantJSON
        var fixture = "mockup"
        var variants: [String] = []
        var seed: AssistantJSON?
        var now: Date
        var lang = "zh-Hans"
        var homeCurrency: String?
        var billingDay: Int?
        var consent: AssistantConsent = .granted
        var subscribed = true
        var onDevice = false
        var route: KeeperHeadlessSession.Route = .app
        var lastReceipt: UUID?
        var upstreamScript: AssistantJSON?
        var steps: [AssistantJSON] = []
        /// W9 跟进（WIN-028）：每一句照 App 走之前，另起一只云端引擎问一次它会怎么办（`engine_probe`；看升级的原因用）。
        var explainEngine = false
    }

    struct TaskError: Error, CustomStringConvertible {
        var message: String
        var description: String { message }
    }

    /// 一行任务 → 一题。认不得的顶层键算错（免得拼错的键被悄悄忽略）。`note` / `tags` / `expect` 驱动不读、原样带进结果。
    static func parseTask(_ json: AssistantJSON) throws -> EvalTask {
        guard let object = json.objectValue else { throw TaskError(message: "一题必须是 JSON 对象") }
        let known: Set<String> = ["id", "fixture", "variants", "seed", "now", "lang", "home_currency", "billing_day", "consent", "subscribed",
                                  "on_device", "route", "last_receipt", "upstream_script", "steps", "note", "tags", "expect", "explain_engine"]
        let unknown = Set(object.keys).subtracting(known)
        guard unknown.isEmpty else { throw TaskError(message: "不认识的键：" + unknown.sorted().joined(separator: ", ")) }
        guard let id = json["id"]?.stringValue, !id.isEmpty else { throw TaskError(message: "缺 id") }
        var task = EvalTask(id: id, raw: json, now: MockupFixture.now)
        if let f = json["fixture"]?.stringValue {
            guard f == "mockup" else { throw TaskError(message: "fixture 只认 mockup（\(f)）；空账本写 seed: {\"base\": \"empty\"}") }
            task.fixture = f
        }
        task.variants = (json["variants"]?.arrayValue ?? []).compactMap(\.stringValue)
        for v in task.variants where !variantNames.contains(v) {
            throw TaskError(message: "variants 不认识：\(v)（\(variantNames.sorted().joined(separator: " / "))）")
        }
        if let seed = json["seed"] {
            guard seed.objectValue != nil else { throw TaskError(message: "seed 要一个对象") }
            task.seed = seed
        }
        if let text = json["now"]?.stringValue {
            guard let d = parseTime(text) else { throw TaskError(message: "now 读不了：\(text)（写本地时间 YYYY-MM-DDTHH:MM）") }
            task.now = d
        }
        if let lang = json["lang"]?.stringValue { task.lang = lang }
        if let cur = json["home_currency"]?.stringValue { task.homeCurrency = cur.uppercased() }
        if let day = json["billing_day"] {
            guard let n = day.intValue, (1...28).contains(n) else { throw TaskError(message: "billing_day 要 1–28") }
            task.billingDay = n
        }
        if let c = json["consent"]?.stringValue {
            guard let consent = AssistantConsent(rawValue: c) else { throw TaskError(message: "consent 只认 granted / declined / undecided") }
            task.consent = consent
        }
        if let s = json["subscribed"]?.boolValue { task.subscribed = s }
        if let d = json["on_device"]?.boolValue { task.onDevice = d }
        if let r = json["route"]?.stringValue {
            guard let route = KeeperHeadlessSession.Route(rawValue: r) else { throw TaskError(message: "route 只认 app / tools") }
            task.route = route
        }
        if let r = json["last_receipt"]?.stringValue {
            guard let id = UUID(uuidString: r) ?? fixtureReceipts[r] else { throw TaskError(message: "last_receipt 认不得：\(r)") }
            task.lastReceipt = id
        }
        task.upstreamScript = json["upstream_script"]
        if let e = json["explain_engine"] {
            guard let flag = e.boolValue else { throw TaskError(message: "explain_engine 要 true / false") }
            task.explainEngine = flag
        }
        guard let steps = json["steps"]?.arrayValue, !steps.isEmpty else { throw TaskError(message: "steps 不能是空的") }
        task.steps = steps
        return task
    }

    /// 稿图夹具的变体（`MockupFixture` 现成的入口）。
    static let variantNames: Set<String> = ["after_keeper_entry", "power_on", "bill_due", "billing_day_20"]

    /// `last_receipt` 可以写夹具里那几张的名字（`MockupFixture.IDs`）。
    static let fixtureReceipts: [String: UUID] = [
        "todayStarbucks": MockupFixture.IDs.todayStarbucks, "todayTesco": MockupFixture.IDs.todayTesco,
        "todayTfL": MockupFixture.IDs.todayTfL, "yesterdayNandos": MockupFixture.IDs.yesterdayNandos,
        "yesterdayAmazon": MockupFixture.IDs.yesterdayAmazon, "yesterdayZara": MockupFixture.IDs.yesterdayZara,
        "aaMine": MockupFixture.IDs.aaMine, "afterStarbucks": MockupFixture.IDs.afterStarbucks,
    ]

    /// 一步 JSON → (先把钟推到哪一刻, 那一步)。
    static func parseStep(_ raw: AssistantJSON) throws -> (at: Date?, step: KeeperHeadlessSession.Step) {
        guard let object = raw.objectValue else { throw TaskError(message: "一步必须是 JSON 对象") }
        var at: Date?
        if let text = raw["at"]?.stringValue {
            guard let d = parseTime(text) else { throw TaskError(message: "at 读不了：\(text)") }
            at = d
        }
        let verbs = Set(object.keys).intersection(["say", "choose", "press", "wait", "settle"])
        guard verbs.count == 1, let verb = verbs.first else { throw TaskError(message: "一步只能是 say / choose / press / wait / settle 之一") }
        let allowed: [String: Set<String>] = ["say": ["say", "route", "at", "note"], "choose": ["choose", "at", "note"],
                                              "press": ["press", "card", "set", "shop", "at", "note"], "wait": ["wait", "note"],
                                              "settle": ["settle", "at", "note"]]
        let extra = Set(object.keys).subtracting(allowed[verb] ?? [])
        guard extra.isEmpty else { throw TaskError(message: "\(verb) 这一步不认识：" + extra.sorted().joined(separator: ", ")) }
        switch verb {
        case "say":
            guard let text = raw["say"]?.stringValue else { throw TaskError(message: "say 要一句字") }
            var route: KeeperHeadlessSession.Route?
            if let r = raw["route"]?.stringValue {
                guard let parsed = KeeperHeadlessSession.Route(rawValue: r) else { throw TaskError(message: "route 只认 app / tools") }
                route = parsed
            }
            return (at, .say(text, route: route))
        case "choose":
            if let n = raw["choose"]?.intValue { return (at, .chooseIndex(n)) }
            guard let text = raw["choose"]?.stringValue else { throw TaskError(message: "choose 要贴纸上的字或第几颗（1 起）") }
            return (at, .choose(text))
        case "press":
            guard let name = raw["press"]?.stringValue, let button = buttonAliases[name] else {
                throw TaskError(message: "press 不认识：\(raw["press"]?.stringValue ?? "?")（" + buttonAliases.keys.sorted().joined(separator: " / ") + "）")
            }
            var shop: [KeeperHeadlessSession.ChoicePick] = []
            if let wanted = raw["shop"] {
                guard button == .approve else { throw TaskError(message: "shop 只配 approve（pay / confirm / ok）：缺店的草稿卡先点一家候选店再付") }
                shop = try picks(wanted, what: "shop", item: "店名或第几家（1 起）")
            }
            return (at, .press(button, card: try cardRef(raw["card"]), edit: try draftEdit(raw["set"]), shop: shop))
        case "settle":
            return (at, .settle(try settlePolicy(raw["settle"])))
        default:
            if let s = raw["wait"]?.doubleValue { return (nil, .wait(.seconds(s))) }
            switch raw["wait"]?.stringValue {
            case "nudge": return (nil, .wait(.nudge))
            case "expire": return (nil, .wait(.expire))
            default: throw TaskError(message: "wait 只认 nudge / expire / 秒数")
            }
        }
    }

    /// 钮的写法（规格 §8.3 的三种动作：好 / 付款、算了、改一下；外加撤销、再试一次、同意卡两颗）。
    static let buttonAliases: [String: KeeperHeadlessSession.Button] = [
        "approve": .approve, "pay": .approve, "confirm": .approve, "ok": .approve,
        "decline": .decline, "cancel": .decline,
        "edit": .edit, "undo": .undo, "retry": .retry,
        "consent_yes": .consentYes, "consent_no": .consentNo,
    ]

    /// `{"on_card": "approve" | "decline", "on_choice": ["字", 1, …] | "字" | 1, "on_shop": ["店名", 1, …] | "店名" | 1,
    ///   "on_question": "…", "max_rounds": 1–10（默认 3）}`。
    private static func settlePolicy(_ raw: AssistantJSON?) throws -> KeeperHeadlessSession.SettlePolicy {
        guard let raw, let object = raw.objectValue else { throw TaskError(message: "settle 要一个对象") }
        let extra = Set(object.keys).subtracting(["on_card", "on_choice", "on_shop", "on_question", "max_rounds"])
        guard extra.isEmpty else { throw TaskError(message: "settle 不认识：" + extra.sorted().joined(separator: ", ")) }
        var policy = KeeperHeadlessSession.SettlePolicy()
        if let card = raw["on_card"] {
            guard let name = card.stringValue, let button = buttonAliases[name], button == .approve || button == .decline else {
                throw TaskError(message: "settle.on_card 只认 approve / decline（及 pay / confirm / ok / cancel）")
            }
            policy.onCard = button
        }
        if let choice = raw["on_choice"] {
            policy.onChoice = try picks(choice, what: "settle.on_choice", item: "贴纸上的字或第几颗（1 起）")
        }
        if let shop = raw["on_shop"] {
            policy.onShop = try picks(shop, what: "settle.on_shop", item: "店名或第几家（1 起）")
        }
        if let q = raw["on_question"] {
            guard let s = q.stringValue, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw TaskError(message: "settle.on_question 要一句字")
            }
            policy.onQuestion = s
        }
        if let m = raw["max_rounds"] {
            guard let n = m.intValue, (1...10).contains(n) else { throw TaskError(message: "settle.max_rounds 要 1–10") }
            policy.maxRounds = n
        }
        return policy
    }

    /// 挑一样的写法（`on_choice` / `on_shop` / `press` 的 `shop` 共用）：一个字符串、一个数（1 起），或它们排成的数组（空数组 = 没写）。
    private static func picks(_ raw: AssistantJSON, what: String, item: String) throws -> [KeeperHeadlessSession.ChoicePick] {
        var out: [KeeperHeadlessSession.ChoicePick] = []
        for entry in raw.arrayValue ?? [raw] {
            if let n = entry.intValue, n >= 1 {
                out.append(.index(n))
            } else if let s = entry.stringValue, !s.isEmpty {
                out.append(.text(s))
            } else {
                throw TaskError(message: "\(what) 每一项要\(item)")
            }
        }
        return out
    }

    private static func cardRef(_ raw: AssistantJSON?) throws -> KeeperHeadlessSession.CardRef {
        guard let raw else { return .latest }
        if let n = raw.intValue { return .ordinal(n) }
        if let s = raw.stringValue {
            if s == "latest" { return .latest }
            if s.hasPrefix("p_") { return .preview(s) }
            throw TaskError(message: "card 只认 latest / 第几张（1 起）/ p_xx / {\"tool\": …}")
        }
        if let tool = raw["tool"]?.stringValue { return .tool(tool) }
        throw TaskError(message: "card 只认 latest / 第几张（1 起）/ p_xx / {\"tool\": …}")
    }

    private static func draftEdit(_ raw: AssistantJSON?) throws -> KeeperHeadlessSession.DraftEdit? {
        guard let raw else { return nil }
        guard let object = raw.objectValue else { throw TaskError(message: "set 要一个对象") }
        let extra = Set(object.keys).subtracting(["amount", "merchant", "note", "shop", "date", "currency"])
        guard extra.isEmpty else { throw TaskError(message: "set 不认识：" + extra.sorted().joined(separator: ", ")) }
        return KeeperHeadlessSession.DraftEdit(amount: raw["amount"]?.doubleValue, merchant: raw["merchant"]?.stringValue,
                                               note: raw["note"]?.stringValue, shop: raw["shop"]?.stringValue,
                                               date: raw["date"]?.stringValue, currency: raw["currency"]?.stringValue)
    }

    /// 本地时间（`StreetClock.calendar` 的时区）：`2026-11-24T14:03`、`2026-11-24T14:03:00`、`2026-11-24 14:03`。
    static func parseTime(_ text: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = StreetClock.calendar
        formatter.timeZone = StreetClock.calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"] {
            formatter.dateFormat = format
            if let d = formatter.date(from: text) { return d }
        }
        return nil
    }

    // MARK: - 共用一个世界（只过闸那一趟提速用）

    /// `ST_EVAL_SHARED_WORLD=1`：不带 `seed`、不带 `variants` 的题，**每种语言**共用一个内存库 + 稿图夹具（稿图里的商户名分中英），
    /// 每题只换会话（设置、预填槽、事件处理器、钟照样每题重来）。按语言各留一个：对方 2,901 句的文件中英交替（相邻两题换语言 1,801 次），
    /// 只留一个就几乎每题重建。**只对不写库的题安全**（只说一句、不按卡的那种）：每题办完拿整本账和那个世界建好时的那份比，变了 ⇒
    /// 这一行带 `world.dirty: true`、那种语言下一题重建（这一题自己的结果仍然可信：它开始时世界是干净的）。
    /// 「刚才那笔」（`KeeperLastReceipt`）每题开头都清（第五批合流时接的），与这个开关无关。
    @MainActor
    final class SharedWorld {
        private struct World {
            let container: ModelContainer
            let context: ModelContext
            let baseline: KeeperHeadlessLedger.Snapshot
        }
        private var worlds: [String: World] = [:]

        /// 这种语言的世界建好时那份快照（每题第一步开办前的账本就是它：上一题办完已经核过没变）。
        func snapshot(lang: String) -> KeeperHeadlessLedger.Snapshot? { worlds[lang]?.baseline }

        func context(lang: String, now: Date) throws -> (context: ModelContext, reused: Bool) {
            if let world = worlds[lang] { return (world.context, true) }
            let container = try SharedModelContainer.makeInMemoryContainer()
            let context = ModelContext(container)
            _ = try KeeperHeadlessSeed.base(nil, variants: [], lang: lang, now: now, context: context)
            worlds[lang] = World(container: container, context: context, baseline: KeeperHeadlessLedger.snapshot(context))
            return (context, false)
        }

        /// 这一题办完，账本还和建好时一样吗？不一样 ⇒ 扔掉这种语言的世界（下一题重建）。
        func stillClean(lang: String, _ now: KeeperHeadlessLedger.Snapshot) -> Bool {
            let clean = now == worlds[lang]?.baseline
            if !clean { worlds[lang] = nil }
            return clean
        }
    }

    // MARK: - 跑一题

    /// 跑一题，回结果那一行（见 W9-NOTES 的结果文件）。题本身写错了也回一行（`harness_ok: false` + `errors`），不抛。
    static func run(_ json: AssistantJSON, upstream: Upstream) async -> AssistantJSON {
        await run(json, upstream: upstream, world: nil, bridge: nil).line
    }

    struct Outcome {
        var line: AssistantJSON
        /// 文件桥没办成（等回复超时 / 对面回 `status: 0` 的 `bridge_error`）：这一题不进结果文件，进 `<out>.unfinished.jsonl`（续跑时补）。
        var unfinished = false
    }

    private static func run(_ json: AssistantJSON, upstream: Upstream, world: SharedWorld?,
                            bridge sharedBridge: KeeperHeadlessBridgeTransport?) async -> Outcome {
        let started = ContinuousClock.now
        let task: EvalTask
        do {
            task = try parseTask(json)
        } catch {
            return Outcome(line: failedLine(id: json["id"]?.stringValue, error: "bad_task", detail: String(describing: error), started: started))
        }
        // 全局状态：事件处理器先清空（种的时候不发章、不动告示）、设置置回稿图状态、预填槽清空、全 App 的钟钉在这一题的「现在」。
        StreetEvents.reset()
        MockupFixture.apply(settings: ())
        AssistantPrefill.reset()
        // 「刚才那笔」第五批 W16 起落盘、当天有效（`KeeperLastReceipt`）：上一题记下的那张不许带进这一题（每题一本新账，那张也不在这本账里）。
        KeeperLastReceipt.resetForTests()
        let previousClock = StreetClock.now
        StreetClock.now = { task.now }
        defer { StreetClock.now = previousClock }

        let context: ModelContext
        var container: ModelContainer?
        var keys: [UUID: String] = [:]
        var base = "mockup"
        var worldInfo: AssistantJSON?
        let useWorld = world != nil && task.seed == nil && task.variants.isEmpty
        do {
            if useWorld, let world {
                let got = try world.context(lang: task.lang, now: task.now)
                context = got.context
                worldInfo = ["shared": true, "reused": .bool(got.reused)]
            } else {
                let made = try SharedModelContainer.makeInMemoryContainer()
                container = made
                context = ModelContext(made)
                base = try KeeperHeadlessSeed.base(task.seed, variants: task.variants, lang: task.lang, now: task.now, context: context)
            }
            if let cur = task.homeCurrency { StreetSettings.homeCurrency = cur }
            if let day = task.billingDay { StreetSettings.billingDay = day }
            keys = try KeeperHeadlessSeed.rows(task.seed, now: task.now, context: context)
        } catch let error as KeeperHeadlessSeed.SeedError {
            return Outcome(line: failedLine(id: task.id, error: "bad_seed", detail: error.message, started: started, task: task))
        } catch {
            return Outcome(line: failedLine(id: task.id, error: "fixture_failed", detail: String(describing: error), started: started, task: task))
        }
        installEngines()
        let setupMs = KeeperHeadlessRecorder.milliseconds(since: started)

        let transport: any AssistantTransport
        var scripted: AssistantDebugScriptTransport?
        var bridge: KeeperHeadlessBridgeTransport?
        switch upstream {
        case .script:
            let script = AssistantDebugScript.parse(AssistantJSON.object(["steps": task.upstreamScript ?? .array([])]).rendered())
            let t = AssistantDebugScriptTransport(script: script, allowed: { true })
            scripted = t
            transport = t
        case .refuse:
            transport = KeeperHeadlessRefusingTransport()
        case .bridge(let config):
            let t = sharedBridge ?? KeeperHeadlessBridgeTransport(config: config)
            t.resetForTask()
            bridge = t
            transport = t
        case .transport(let t):
            transport = t
        }

        var config = KeeperHeadlessSession.Config(lang: task.lang, now: task.now)
        config.consent = task.consent
        config.subscribed = task.subscribed
        config.onDeviceReady = task.onDevice
        config.route = task.route
        config.lastReceiptID = task.lastReceipt
        config.keys = keys
        if useWorld { config.initialSnapshot = world?.snapshot(lang: task.lang) }
        if let bridge { config.stepTimeout = max(config.stepTimeout, bridge.config.timeout * 6 + 60) }   // 一步最多 6 次调用，桥的时限先到
        let session = KeeperHeadlessSession(context: context, transport: transport, config: config)
        var dos: [AssistantJSON] = []
        var errors: [AssistantJSON] = []
        var probes: [Int: AssistantJSON] = [:]
        for (i, raw) in task.steps.enumerated() {
            if session.hasTimedOut {
                errors.append(["step": .number(Double(i)), "code": "skipped_after_timeout"])
                continue
            }
            if bridge?.failed == true {
                errors.append(["step": .number(Double(i)), "code": "skipped_after_bridge_failure"])
                continue
            }
            let parsed: (at: Date?, step: KeeperHeadlessSession.Step)
            do {
                parsed = try parseStep(raw)
            } catch {
                errors.append(["step": .number(Double(i)), "code": "bad_step", "detail": .string(String(describing: error))])
                continue
            }
            if let at = parsed.at, at > session.now {
                dos.append(["wait": .number(at.timeIntervalSince(session.now)), "from_at_of_step": .number(Double(i))])
                await session.perform(.wait(.seconds(at.timeIntervalSince(session.now))))
            }
            if case .settle(let policy) = parsed.step {
                let rounds = await session.settle(policy)
                for _ in rounds { dos.append(raw) }                // settle 的每一轮都配上同一句原文（`settle.round` 分第几轮）
            } else {
                dos.append(raw)
                if task.explainEngine, case .say(let text, let route) = parsed.step, (route ?? task.route) == .app,
                   let probe = probeTransport(upstream, task: task, taken: scripted?.tally.taken ?? 0) {
                    probes[session.stepCount] = await session.probeCloudEngine(text, transport: probe)
                }
                await session.perform(parsed.step)
            }
        }
        let result = await session.finish()
        session.close()

        // 每一步配上它的原文（`at` 推钟的那一步、题末走开的那一步是驱动加的）。
        var steps = result["steps"]?.arrayValue ?? []
        for i in steps.indices {
            guard case .object(var object) = steps[i] else { continue }
            object["do"] = i < dos.count ? dos[i] : ["end": "nudge"]
            if let probe = probes[i] { object["engine_probe"] = probe }
            steps[i] = .object(object)
        }
        var final = result["final"]?.objectValue ?? [:]
        if !keys.isEmpty { final["keyed"] = keyed(keys, context: context) }
        if useWorld, let world, case .object(var info) = worldInfo ?? .null {
            info["dirty"] = .bool(!world.stillClean(lang: task.lang, session.lastSnapshot ?? KeeperHeadlessLedger.snapshot(context)))
            worldInfo = .object(info)
        }
        _ = container      // 库活到这一题办完

        let timedOut = session.hasTimedOut
        let bridgeFailed = bridge?.failed == true
        for text in bridge?.bridgeErrors ?? [] {
            errors.append(["code": "bridge_error", "detail": .string(text)])     // 对面回的原文
        }
        if bridge?.timedOut == true {
            errors.append(["code": "bridge_timeout",
                           "detail": .string("文件桥等回复超过 \(Int(bridge?.config.timeout ?? 0)) 秒")])
        }
        if let problem = scriptProblems(scripted) { errors.append(["code": "script", "detail": .string(problem)]) }
        var line: [String: AssistantJSON] = [
            "id": .string(task.id),
            "harness_ok": .bool(errors.isEmpty && !timedOut),
            "config": configJSON(task, base: base, keys: keys),
            "steps": .array(steps),
            "final": .object(final),
            "totals": result["totals"] ?? .null,
            "errors": .array(errors),
            "ms": .number(Double(KeeperHeadlessRecorder.milliseconds(since: started))),
            "setup_ms": .number(Double(setupMs)),
        ]
        if let tally = scripted?.tally {
            line["script"] = .compact([("taken", .number(Double(tally.taken))), ("left", .number(Double(tally.left))),
                                       ("mismatch", .number(Double(tally.mismatched))), ("bad", tally.broken.map(AssistantJSON.string))])
        }
        if let worldInfo { line["world"] = worldInfo }
        for key in ["note", "tags", "expect"] { if let v = json[key] { line[key] = v } }
        return Outcome(line: .object(line), unfinished: bridgeFailed)
    }

    /// `explain_engine` 的旁路用的传输：脚本上游 = 从主传输下一份还没取的回话起的一份新脚本（不动主传输的计数）；只过闸 = 一样立刻回错；
    /// 文件桥 / 注入的传输 = 不问（⛔ 不为旁路多发一份真请求）。
    private static func probeTransport(_ upstream: Upstream, task: EvalTask, taken: Int) -> (any AssistantTransport)? {
        switch upstream {
        case .script:
            let rest = Array((task.upstreamScript?.arrayValue ?? []).dropFirst(taken))
            let script = AssistantDebugScript.parse(AssistantJSON.object(["steps": .array(rest)]).rendered())
            return AssistantDebugScriptTransport(script: script, allowed: { true })
        case .refuse:
            return KeeperHeadlessRefusingTransport()
        case .bridge, .transport:
            return nil
        }
    }

    /// 种子里起了名字的那几行，办完之后是什么样：`{key: {type, id, row}}`；已经删掉的 `{id, deleted: true}`。
    private static func keyed(_ keys: [UUID: String], context: ModelContext) -> AssistantJSON {
        let snapshot = KeeperHeadlessLedger.snapshot(context)
        var out: [String: AssistantJSON] = [:]
        for (id, key) in keys {
            if let hit = KeeperHeadlessLedger.find(id, in: snapshot) {
                out[key] = ["type": .string(hit.type), "id": .string(id.uuidString), "row": hit.row]
            } else {
                out[key] = ["id": .string(id.uuidString), "deleted": true]
            }
        }
        return .object(out)
    }

    /// 脚本化上游的毛病（脚本坏了 / 取的路不对 / 没取完）；没毛病 = nil。真上游不查。
    private static func scriptProblems(_ scripted: AssistantDebugScriptTransport?) -> String? {
        guard let tally = scripted?.tally else { return nil }
        if let broken = tally.broken { return "脚本坏了：\(broken)" }
        if tally.mismatched > 0 { return "有 \(tally.mismatched) 步取的路与脚本写的不一样" }
        if tally.left > 0 { return "脚本还剩 \(tally.left) 步没被取走" }
        return nil
    }

    private static func failedLine(id: String?, error: String, detail: String, started: ContinuousClock.Instant,
                                   task: EvalTask? = nil) -> AssistantJSON {
        var line: [String: AssistantJSON] = [
            "id": id.map(AssistantJSON.string) ?? .null, "harness_ok": false,
            "errors": [["code": .string(error), "detail": .string(detail)]],
            "ms": .number(Double(KeeperHeadlessRecorder.milliseconds(since: started)))]
        if let task { for key in ["note", "tags", "expect"] { if let v = task.raw[key] { line[key] = v } } }
        return .object(line)
    }

    private static func configJSON(_ t: EvalTask, base: String, keys: [UUID: String]) -> AssistantJSON {
        .compact([("fixture", .string(t.fixture)), ("base", .string(base)), ("variants", .array(t.variants.map(AssistantJSON.string))),
                  ("seed_keys", .array(keys.values.sorted().map(AssistantJSON.string))),
                  ("now", .string(KeeperHeadlessLedger.stamp(t.now))), ("tz", .string(StreetClock.calendar.timeZone.identifier)),
                  ("lang", .string(t.lang)), ("home_currency", .string(StreetSettings.homeCurrency)),
                  ("billing_day", .number(Double(StreetSettings.billingDay))), ("consent", .string(t.consent.rawValue)),
                  ("subscribed", .bool(t.subscribed)), ("on_device", .bool(t.onDevice)), ("route", .string(t.route.rawValue)),
                  ("last_receipt", t.lastReceipt.map { .string($0.uuidString) }), ("explain_engine", t.explainEngine ? .bool(true) : nil)])
    }

    /// 事件处理器：照 `EngineRegistry.installAll` 装写库 / 记内存的那几只（章、月结单、「刚才那笔」、告示、街上的东西、保修件），
    /// 不装两只往 App 外面写东西的（`NotificationEngine` 排本地通知、`StreetWidgetSnapshotWriter` 写小组件快照）。先清空处理器表。
    static func installEngines() {
        StreetEvents.reset()
        StampEngine.install()
        StatementEngine.install()
        KeeperEngine.install()
        BulletinEngine.install()
        ItemsEngine.install()
        StickerEngine.install()
    }

    // MARK: - 一个文件

    struct Summary {
        /// 这一次真跑了几题（续跑跳过的不算）。
        var tasks = 0
        var harnessFailures = 0
        /// 结果文件里已经有、这次跳过的。
        var skipped = 0
        /// 文件桥超时、进了 `<out>.unfinished.jsonl` 的。
        var unfinished = 0
    }

    /// 读 `tasks`（JSONL，一行一题；空行和 `#` 开头的行跳过），一题一行**追加**进 `out`：先追加一行运行信息 `{"run": {…}}`，
    /// `out` 里已经有结果的 `id` 跳过（续跑；对所有上游都生效）。每办完一题就写一行，中途停了前面的还在。
    /// 文件桥：开跑前看心跳（不新 / 停着 ⇒ 抛错、一题不跑），每题开始前再看一眼（停了 / 60 秒没更新 ⇒ 抛错停下整批）；
    /// 没办成的题（等回复超时 / 对面回 `bridge_error`）写进 `<out>.unfinished.jsonl`。
    static func runFile(tasks: URL, out: URL, upstream: Upstream,
                        environment env: [String: String] = ProcessInfo.processInfo.environment) async throws -> Summary {
        let text: String
        do {
            text = try String(contentsOf: tasks, encoding: .utf8)
        } catch {
            throw SetupError.unreadableTasks(tasks.lastPathComponent)
        }
        var bridge: KeeperHeadlessBridgeTransport?
        var monitor: KeeperHeadlessBridge.Monitor?
        var alive: KeeperHeadlessBridge.Alive?
        if case .bridge(let config) = upstream {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: config.dir.path, isDirectory: &isDir), isDir.boolValue else {
                throw SetupError.bridgeNotConfigured("ST_EVAL_BRIDGE_DIR 不是一个目录")
            }
            // 先等心跳新了再碰 requests/（对面每次启动桥会把 requests/、responses/ 里剩下的文件都挪走）。
            alive = try await KeeperHeadlessBridge.waitAlive(config)
            for sub in ["requests", "responses"] {
                var subDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: config.dir.appending(path: sub).path, isDirectory: &subDir), subDir.boolValue else {
                    throw SetupError.bridgeNotConfigured("ST_EVAL_BRIDGE_DIR 下面没有 \(sub)/（对面的桥建的；不是对的目录？）")
                }
            }
            bridge = KeeperHeadlessBridgeTransport(config: config)
            monitor = KeeperHeadlessBridge.Monitor(config: config)
        }
        let lines: [(text: String, json: AssistantJSON?)] = text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            return (line, try? AssistantJSON.parse(line))
        }
        let previous = existingIDs(out)
        var done = previous
        let planned = lines.filter { $0.json?["id"]?.stringValue.map(previous.contains) == true }.count

        let handle = try appendHandle(out)
        defer { try? handle.close() }
        let sidecar = URL(fileURLWithPath: out.path + ".unfinished.jsonl")
        try? FileManager.default.removeItem(at: sidecar)
        var sidecarHandle: FileHandle?
        defer { try? sidecarHandle?.close() }

        let shared = env["ST_EVAL_SHARED_WORLD"] == "1"
        let info = runLine(upstream: upstream, env: env, tasks: tasks, text: text, count: lines.count, previous: previous.count,
                          skipping: planned, shared: shared, alive: alive)
        try handle.write(contentsOf: Data((info.rendered() + "\n").utf8))
        let world = shared ? SharedWorld() : nil
        var summary = Summary()
        for entry in lines {
            if let id = entry.json?["id"]?.stringValue, done.contains(id) {
                summary.skipped += 1
                continue
            }
            try monitor?.check()
            let outcome: Outcome
            if let json = entry.json {
                outcome = await run(json, upstream: upstream, world: world, bridge: bridge)
            } else {
                outcome = Outcome(line: failedLine(id: nil, error: "bad_json", detail: String(entry.text.prefix(80)), started: ContinuousClock.now))
            }
            let data = Data((outcome.line.rendered() + "\n").utf8)
            if outcome.unfinished {
                if sidecarHandle == nil {
                    FileManager.default.createFile(atPath: sidecar.path, contents: nil)
                    sidecarHandle = try FileHandle(forWritingTo: sidecar)
                }
                try sidecarHandle?.write(contentsOf: data)
                summary.unfinished += 1
                continue
            }
            try handle.write(contentsOf: data)
            if let id = outcome.line["id"]?.stringValue { done.insert(id) }
            summary.tasks += 1
            if outcome.line["harness_ok"]?.boolValue != true { summary.harnessFailures += 1 }
        }
        return summary
    }

    /// 结果文件里已经有的题（有 `id` 的行；运行信息行、读不了的行不算）。
    static func existingIDs(_ out: URL) -> Set<String> {
        guard let text = try? String(contentsOf: out, encoding: .utf8) else { return [] }
        var ids: Set<String> = []
        for raw in text.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let json = try? AssistantJSON.parse(String(raw)), json["run"] == nil, let id = json["id"]?.stringValue else { continue }
            ids.insert(id)
        }
        return ids
    }

    /// 追加写的句柄；文件最后一个字节不是换行（上次写到半截被打断）⇒ 先补一个换行，免得新行接在半行后面。
    private static func appendHandle(_ out: URL) throws -> FileHandle {
        let fm = FileManager.default
        if !fm.fileExists(atPath: out.path) { fm.createFile(atPath: out.path, contents: nil) }
        let handle = try FileHandle(forUpdating: out)
        let end = try handle.seekToEnd()
        if end > 0 {
            try handle.seek(toOffset: end - 1)
            let last = try handle.read(upToCount: 1)
            try handle.seekToEnd()
            if last != Data("\n".utf8) { try handle.write(contentsOf: Data("\n".utf8)) }
        }
        return handle
    }

    /// 运行信息（对方 WIN-019 Q3）：App 的提交号（`eval-run.sh` 经 `ST_EVAL_APP_COMMIT` 传进来）、静态规则与工具定义两份资源的 sha256
    /// （App 包里那两份文件的字节）、夹具版本（`ST_EVAL_FIXTURE_VERSION` = 夹具目录最后一次提交）、上游、开始时刻（UTC）、任务文件。
    /// ⛔ 不写任何路径（任务文件只写文件名）、不写令牌。
    private static func runLine(upstream: Upstream, env: [String: String], tasks: URL, text: String, count: Int, previous: Int,
                                skipping: Int, shared: Bool, alive: KeeperHeadlessBridge.Alive?) -> AssistantJSON {
        let bundle = Bundle(for: AssistantServices.self)
        func resourceHash(_ name: String, _ ext: String) -> AssistantJSON {
            guard let url = bundle.url(forResource: name, withExtension: ext), let data = try? Data(contentsOf: url) else { return "missing" }
            return .string(sha256(data))
        }
        var bridgeInfo: AssistantJSON?
        if case .bridge(let config) = upstream {
            bridgeInfo = .compact([("timeout_s", .number(config.timeout)), ("stale_after_s", .number(config.staleAfter)),
                                   ("fresh_within_s", .number(KeeperHeadlessBridge.freshness)),
                                   ("heartbeat_skew_s", alive?.skew.map { .number(($0 * 10).rounded() / 10) }),
                                   ("relay_ok", alive?.relayOK.map(AssistantJSON.bool))])
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let run: AssistantJSON = .compact([
            ("interface", .number(2)),
            ("app_commit", .string(env["ST_EVAL_APP_COMMIT"] ?? "unknown")),
            ("rules_sha256", resourceHash(AssistantPrompt.rulesResourceName, "txt")),
            ("tools_sha256", resourceHash(AssistantToolCatalog.resourceName, "json")),
            ("fixture", .compact([("version", .string(env["ST_EVAL_FIXTURE_VERSION"] ?? "unknown")),
                                  ("now", .string(KeeperHeadlessLedger.stamp(MockupFixture.now))),
                                  ("tz", .string(StreetClock.calendar.timeZone.identifier))])),
            ("upstream", .string(upstream.name)),
            ("usage_raw", .bool(upstream.name == "bridge")),
            ("started_at", .string(iso.string(from: Date()))),
            ("tasks_file", ["name": .string(tasks.lastPathComponent), "sha256": .string(sha256(Data(text.utf8))),
                            "count": .number(Double(count))]),
            ("shared_world", .bool(shared)),
            ("bridge", bridgeInfo),
            ("resumed", previous > 0 ? ["results_before": .number(Double(previous)), "skipped": .number(Double(skipping))] : nil),
            ("os", .string(ProcessInfo.processInfo.operatingSystemVersionString)),
        ])
        return ["run": run]
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

#endif

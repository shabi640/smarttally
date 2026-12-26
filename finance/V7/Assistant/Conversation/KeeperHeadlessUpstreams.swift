//
//  KeeperHeadlessUpstreams.swift
//  finance · v7 AI 接口批 · 第四轮 W9b：评测驱动的两种上游 —— 只过闸的替身、文件桥（对方 WIN-019 的请求一、Q4 选 b）
//
//  · `KeeperHeadlessRefusingTransport`（`ST_EVAL_UPSTREAM=refuse`）：每次模型调用立刻回「连不上」（`AssistantTransportError.offline`，
//    与 `RelayTransport` 没网时同一个错）。一个字节都不发；闸、路由照常走，结果里的 `route.decision / reason / path` 照实记。
//    ⚠️ 只看得到**第一跳**：「抽取 → 工具循环」那一类，抽取那一次就回错了，走不到升级（落点是 App 自己的「连不上」）。
//  · `KeeperHeadlessBridgeTransport`（`ST_EVAL_UPSTREAM=bridge` + `ST_EVAL_BRIDGE_DIR`），照对面实际搭好的格式（总控 11-13 转述）：
//    - 请求：`requests/req-NNNNNN.json` = App 会 POST 给转发服务 `/v1/keeper/messages` 的那一份请求体原样（`RelayWire.body(for:)`，
//      与 `RelayTransport` 同一个函数；顶层 `route`、`request`、工具路线还有 `conversation_id`）。先写 `requests/.req-NNNNNN.json.tmp` 再改名。
//    - 回复：`responses/resp-NNNNNN.json` = `{"status": <HTTP 状态码>, "headers": {"retry-after"?, "content-type"?}, "body": <转发服务回的 JSON>}`，
//      对面先写 `.tmp` 再改名；**读完由我们删掉**。2xx ⇒ `RelayWire.response(from:)`；别的状态码 ⇒ `RelayWire.error(status:code:…)`
//      （`retry_after` 先看 `body.error.retry_after`、再看 `headers["retry-after"]`，同 `RelayHTTP`）；`upstream_bad_output` 原样重发一次（同
//      `RelayTransport`）。`status: 0` + `body.bridge_error` = 对面没办成（请求体不合法 / 超过 4 MiB / 它本机的转发服务连不上）⇒ 当「连不上」
//      （`.offline`，与 App 断网同一个落点），原文记进结果。
//    - 一次只有一个请求在等（对面按文件名先后一个一个办）。等回复的时限默认 120 秒：超时 ⇒ 这一次当「连不上」，那份请求留在原地（对面会办掉、
//      或下次启动时挪走）。编号 = 这几个目录里出现过的最大号 + 1（对面说从几开始都行；这样不会和没挪走的旧文件撞号）。
//    ⛔ 请求文件里没有任何令牌：请求体本来就不带鉴权（鉴权在 HTTP 头里，这里没有 HTTP），旁路令牌只在对面那台机器上。
//  · 心跳 `bridge-alive.json`（对面每 10 秒重写一次 `{"time", "started", "relay_ok", "served", "failed", "last_request"}`；
//    桥停了是 `{"time", "stopped": true}`）：开跑前看一眼（`KeeperHeadlessBridge.waitAlive`）、每题开始前再看一眼（`Monitor`）。
//    ⚠️ 对面每次启动桥会把 `requests/`、`responses/` 里剩下的文件都挪走 ⇒ 驱动一定先等心跳新了再写第一个请求。
//  ⛔ 只在 DEBUG 构建里。
//

#if DEBUG

import Foundation

// MARK: - 只过闸的替身

final class KeeperHeadlessRefusingTransport: AssistantTransport, @unchecked Sendable {
    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        throw AssistantTransportError.offline
    }
}

// MARK: - 文件桥

/// 刚办完的这一次调用另外记的两样（录制器每次调用之后取一次）：上游原样的 `usage`（成功时；只有文件桥拿得到原样回复，
/// 转发服务那条路要等 S5）、对面回的 `bridge_error` 原文（`status: 0` 时）。
protocol KeeperHeadlessCallNotes: AnyObject {
    func takeCallNotes() -> (usageRaw: AssistantJSON?, bridgeError: String?)
}

enum KeeperHeadlessBridge {

    struct Config: Equatable, Sendable {
        var dir: URL
        /// 一次请求等回复最多几秒（`ST_EVAL_BRIDGE_TIMEOUT`，默认 120）。
        var timeout: TimeInterval = 120
        /// 开跑前心跳不新的话，最多再等几秒看它变新 / 动一下（`ST_EVAL_BRIDGE_ALIVE_WAIT`，默认 15 = 对面写心跳的间隔 10 秒 + 余量）。
        var aliveWait: TimeInterval = 15
        /// 跑着跑着心跳多久没动就停下整批（`ST_EVAL_BRIDGE_STALE_AFTER`，默认 60，总控给的数）。
        var staleAfter: TimeInterval = 60
    }

    /// 心跳「新」= `time` 离这台 Mac 的钟不超过 20 秒：对面每 10 秒写一次，再留 10 秒给共享盘同步与两台机器的钟差。
    static let freshness: TimeInterval = 20

    struct Heartbeat: Equatable {
        var content: String
        var time: Date?
        var stopped: Bool
        var relayOK: Bool?
    }

    /// 开跑前那一眼看到的：`time` 与本机钟差几秒（有 `time` 才有）、对面报的 `relay_ok`。
    struct Alive: Equatable {
        var skew: Double?
        var relayOK: Bool?
    }

    static func heartbeatURL(_ dir: URL) -> URL { dir.appending(path: "bridge-alive.json") }

    /// 报错里的秒数：整数照印，带零头的留一位（`0.5`）。
    static func seconds(_ s: TimeInterval) -> String {
        s == s.rounded() ? String(Int(s)) : String(format: "%.1f", s)
    }

    static func readHeartbeat(_ dir: URL) -> Heartbeat? {
        guard let data = try? Data(contentsOf: heartbeatURL(dir)), let text = String(data: data, encoding: .utf8) else { return nil }
        let json = try? AssistantJSON.parse(data)
        return Heartbeat(content: text, time: json?["time"].flatMap(parseTime), stopped: json?["stopped"]?.boolValue == true,
                         relayOK: json?["relay_ok"]?.boolValue)
    }

    /// `time`：ISO 8601（带不带毫秒、`Z` 或时差都认）；或 Unix 秒 / 毫秒数。
    static func parseTime(_ json: AssistantJSON) -> Date? {
        if let n = json.doubleValue, n > 0 { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        guard let text = json.stringValue?.trimmingCharacters(in: .whitespaces) else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: text) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text)
    }

    static func isFresh(_ beat: Heartbeat?) -> Bool {
        guard let beat, !beat.stopped, let time = beat.time else { return false }
        return abs(Date().timeIntervalSince(time)) <= freshness
    }

    /// 开跑前的那一眼：心跳新（20 秒内）、而且没有 `stopped` ⇒ 开跑。不是 ⇒ 最多再等 `aliveWait` 秒：其间变新了、或者文件内容变了
    /// （对面又写了一次，且不是 `stopped`）也算活着 —— 对面每 10 秒才写一次，刚好卡在两次之间、或两台机器的钟差得多，不该就此不开跑。
    /// 都不满足 ⇒ 抛错、一题不跑（报清楚是没有心跳、心跳旧了几秒、还是桥停着）。
    static func waitAlive(_ config: Config) async throws -> Alive {
        func alive(_ beat: Heartbeat?) -> Alive {
            Alive(skew: beat?.time.map { Date().timeIntervalSince($0) }, relayOK: beat?.relayOK)
        }
        let first = readHeartbeat(config.dir)
        if isFresh(first) { return alive(first) }
        let deadline = Date().addingTimeInterval(max(0, config.aliveWait))
        var last = first
        while Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
            let now = readHeartbeat(config.dir)
            if isFresh(now) { return alive(now) }
            if let now, !now.stopped, now.content != (first?.content ?? "") { return alive(now) }
            last = now
        }
        let detail: String
        if let last {
            if last.stopped {
                detail = "桥停着（心跳里 stopped: true）"
            } else if let time = last.time {
                detail = "心跳是 \(Int(Date().timeIntervalSince(time))) 秒以前的（要 \(Int(freshness)) 秒内）"
            } else {
                detail = "心跳文件里没有读得懂的 time"
            }
        } else {
            detail = "没有 bridge-alive.json"
        }
        throw KeeperHeadlessEval.SetupError.bridgeNotAlive(detail + "；又等了 \(seconds(config.aliveWait)) 秒也没变新")
    }

    /// 跑着跑着看心跳：每题开始前看一眼。`stopped` ⇒ 停；文件动过 ⇒ 记下这一刻；`time` 在 `staleAfter`（60）秒内、或这么久之内看见它动过
    /// ⇒ 接着跑（后一条管两台机器的钟差）；否则 ⇒ 停下整批（不把后面的题全记成连不上）。
    final class Monitor {
        let config: Config
        private var last: Heartbeat?
        private var lastChange = Date()

        init(config: Config) {
            self.config = config
            last = readHeartbeat(config.dir)
        }

        func check() throws {
            let now = readHeartbeat(config.dir)
            if now?.stopped == true { throw KeeperHeadlessEval.SetupError.bridgeStopped("对面把桥停了（心跳里 stopped: true）") }
            if now != last {
                last = now
                lastChange = Date()
            }
            if let time = now?.time, abs(Date().timeIntervalSince(time)) <= config.staleAfter { return }
            let quiet = Date().timeIntervalSince(lastChange)
            if quiet <= config.staleAfter { return }
            throw KeeperHeadlessEval.SetupError.bridgeStopped("心跳 \(seconds(quiet)) 秒没更新了（超过 \(seconds(config.staleAfter)) 秒）")
        }
    }
}

final class KeeperHeadlessBridgeTransport: AssistantTransport, KeeperHeadlessCallNotes, @unchecked Sendable {

    let config: KeeperHeadlessBridge.Config
    private let lock = NSLock()
    private var nextNumber: Int
    private var timedOutValue = false
    private var bridgeErrorsValue: [String] = []
    private var noteUsage: AssistantJSON?
    private var noteBridgeError: String?

    init(config: KeeperHeadlessBridge.Config) {
        self.config = config
        nextNumber = KeeperHeadlessBridgeTransport.highestNumber(in: config.dir) + 1
    }

    /// 这一题里有没有哪次请求等满了时限。
    var timedOut: Bool { lock.withLock { timedOutValue } }

    /// 这一题里对面回的 `bridge_error` 原文（一次一条）。
    var bridgeErrors: [String] { lock.withLock { bridgeErrorsValue } }

    /// 这一题没办成（超时 / 对面没办成）：驱动把这一题记进 `<out>.unfinished.jsonl`，剩下的步不再办。
    var failed: Bool { lock.withLock { timedOutValue || !bridgeErrorsValue.isEmpty } }

    func resetForTask() {
        lock.withLock {
            timedOutValue = false
            bridgeErrorsValue = []
            noteUsage = nil
            noteBridgeError = nil
        }
    }

    func takeCallNotes() -> (usageRaw: AssistantJSON?, bridgeError: String?) {
        lock.withLock {
            defer {
                noteUsage = nil
                noteBridgeError = nil
            }
            return (noteUsage, noteBridgeError)
        }
    }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        let body = RelayWire.body(for: request).renderedData()
        var resent = false
        while true {
            let reply = try await exchange(body)
            if reply.status == 0 {
                let text = reply.body["bridge_error"]?.stringValue ?? reply.body.rendered()
                lock.withLock {
                    bridgeErrorsValue.append(text)
                    noteBridgeError = text
                }
                throw AssistantTransportError.offline                   // 对面没办成 = 连不上（同 App 断网）
            }
            if (200..<300).contains(reply.status) {
                let response = try RelayWire.response(from: reply.body.renderedData())
                lock.withLock { noteUsage = reply.body["usage"] }
                return response
            }
            let error = reply.body["error"]
            let code = error?["code"]?.stringValue
            if code == "upstream_bad_output", !resent {               // 同 `RelayTransport`：原样重发一次
                resent = true
                continue
            }
            let retryAfter = error?["retry_after"]?.intValue ?? KeeperHeadlessBridgeTransport.header(reply.headers, "retry-after")
            throw RelayWire.error(status: reply.status, code: code, retryAfter: retryAfter,
                                  limit: error?["limit"]?.intValue, resetsAt: RelayWire.resetsAt(error?["resets_at"]))
        }
    }

    // MARK: 一来一回

    private func exchange(_ body: Data) async throws -> (status: Int, headers: AssistantJSON?, body: AssistantJSON) {
        let number: Int = lock.withLock {
            let n = nextNumber
            nextNumber += 1
            return n
        }
        let name = String(format: "%06d", number)
        let fm = FileManager.default
        let requests = config.dir.appending(path: "requests", directoryHint: .isDirectory)
        let request = requests.appending(path: "req-\(name).json")
        let temp = requests.appending(path: ".req-\(name).json.tmp")
        do {
            try body.write(to: temp)
            try fm.moveItem(at: temp, to: request)
        } catch {
            try? fm.removeItem(at: temp)
            throw AssistantTransportError.offline                     // 写不进共享目录 = 连不上
        }
        let response = config.dir.appending(path: "responses/resp-\(name).json")
        let deadline = Date().addingTimeInterval(config.timeout)
        while Date() < deadline {
            if Task.isCancelled { throw AssistantTransportError.cancelled }
            if let data = try? Data(contentsOf: response), let json = try? AssistantJSON.parse(data) {
                try? fm.removeItem(at: response)                       // 读完由我们删（对面不删）
                guard let status = json["status"]?.intValue else { throw AssistantTransportError.malformed }
                var replyBody = json["body"] ?? .null
                if let text = replyBody.stringValue, let parsed = try? AssistantJSON.parse(text) { replyBody = parsed }
                return (status, json["headers"], replyBody)
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
        // 等满了：这一次当「连不上」；那份请求留在原地（对面会办掉，或下次启动时挪走）。
        lock.withLock { timedOutValue = true }
        throw AssistantTransportError.offline
    }

    /// 回复头里的一格（键不分大小写；值是数或数字串）。
    static func header(_ headers: AssistantJSON?, _ name: String) -> Int? {
        guard let object = headers?.objectValue else { return nil }
        for (key, value) in object where key.lowercased() == name {
            if let n = value.intValue { return n }
            if let s = value.stringValue, let n = Int(s.trimmingCharacters(in: .whitespaces)) { return n }
        }
        return nil
    }

    /// 这几个目录里出现过的最大编号（`req-N…` / `resp-N…` / `.req-N….tmp`）。
    static func highestNumber(in dir: URL) -> Int {
        var best = 0
        for sub in ["requests", "responses", "done"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.appending(path: sub).path)) ?? []
            for name in names {
                var rest = Substring(name)
                if rest.hasPrefix(".") { rest = rest.dropFirst() }
                if rest.hasPrefix("req-") { rest = rest.dropFirst(4) } else if rest.hasPrefix("resp-") { rest = rest.dropFirst(5) } else { continue }
                if let n = Int(rest.prefix(while: \.isNumber)) { best = max(best, n) }
            }
        }
        return best
    }
}

#endif

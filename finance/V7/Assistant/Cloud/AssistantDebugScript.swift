//
//  AssistantDebugScript.swift
//  finance · v7 AI 接口批 · 界面冒烟用的「脚本化的假上游」口子（SMOKE2；说明见 docs/v7/ai/SMOKE2-NOTES.md）
//
//  ⛔ 整个文件只在 DEBUG 构建里：Release 构建里这些类型、这个环境变量名都不存在（`RootComposition.wire` 那几行同样包在 `#if DEBUG` 里）。
//
//  干什么：XCUITest 在真的 App 里点「掌柜联网之后带工具的那条路」时，上游的每一步由测试写死 —— 不跑真 Claude、不连网、不碰任何 key。
//  · 只在**夹具模式**（`-v7Fixture mockup`）下、并且启动环境里带了 `ST_DEBUG_ASSISTANT_SCRIPT`（一份 JSON）时生效；
//    两样缺一样 ⇒ `wire` 照旧用真的 `RelayTransport`。
//  · 脚本 = 一串上游回复 / 传输错误，按先后回放（底下就是 `ScriptedAssistantTransport`）。回复写的是**上游原样的 message JSON**，
//    经 App 真正的解码器 `RelayWire.response(from:)` 变成回复；错误写 `{status, code}`，经 `RelayWire.error(status:code:retryAfter:)`
//    映射 —— 与转发服务回来的东西走同一条解码路。
//  · 联网同意照旧：每一发之前现读同意（与 `RelayTransport.allowed` 同一道闸），不是「同意」⇒ 抛 `consentWithdrawn`、不取脚本。
//    同意卡照样要在界面上点「好，可以」—— 这个口子不碰同意。
//  · 每一步可以写明它该被哪条路取走（`route`: extract / tools）；取的那一次请求走的路不对 ⇒ 记一次错位、这一步按 `malformed` 落
//    （界面落「现在连不上」，测试会因此红）。
//  · 一共被取了几步、被要了几次、各走哪条路、错位几次、还剩几步，写在一个只读的无障碍标签里（左下角一行小字，
//    标识 `smoke2.transport`），XCUITest 读它断言「App 有没有多发 / 少发」。
//  · 脚本 JSON 坏了：⛔ 不崩、⛔ 不退回真的转发服务；每一次请求都按 `malformed` 落（界面落「现在连不上」），标签里写 `bad`。
//
//  脚本的形状：
//    {"steps": [
//      {"route": "extract", "message": {…上游原样的 message…}},
//      {"route": "tools",   "message": {…}},
//      {"route": "tools",   "error": {"status": 504, "code": "upstream_timeout"}}
//    ]}
//

#if DEBUG

import Foundation
import UIKit

enum AssistantDebugScript {

    /// 启动环境变量：脚本 JSON 原文。
    static let environmentKey = "ST_DEBUG_ASSISTANT_SCRIPT"
    /// 标签的无障碍标识。
    static let labelIdentifier = "smoke2.transport"

    /// `RootComposition.wire` 调：夹具模式 + 带了脚本 ⇒ 脚本化的假上游；否则原样交回 `fallback`（真的 `RelayTransport`）。
    @MainActor
    static func transport(or fallback: any AssistantTransport,
                          allowed: @escaping @Sendable () -> Bool,
                          environment: [String: String] = ProcessInfo.processInfo.environment,
                          mockupFixture: Bool = V7LaunchOptions.isMockupFixture,
                          showsLabel: Bool = true) -> any AssistantTransport {
        guard mockupFixture, let text = environment[environmentKey], !text.isEmpty else { return fallback }
        let scripted = AssistantDebugScriptTransport(script: parse(text), allowed: allowed)
        if showsLabel { AssistantDebugScriptLabel.shared.attach(to: scripted) }
        return scripted
    }

    /// 一步：回复 / 错误，外加它该被哪条路取走（nil = 不查）。
    struct Step {
        var route: AssistantCloudRequest.Route?
        var step: ScriptedAssistantTransport.Step
    }

    /// 解析结果：几步，或者为什么坏了。
    enum Script {
        case steps([Step])
        case broken(String)
    }

    /// 纯函数（单测直接喂）：脚本 JSON → 几步。哪一步写得不对，整份当坏的（宁可每次都落「连不上」，也不悄悄跳过一步让后面错位）。
    static func parse(_ text: String) -> Script {
        guard let json = try? AssistantJSON.parse(Data(text.utf8)), let raw = json["steps"]?.arrayValue else {
            return .broken("not-json")
        }
        var steps: [Step] = []
        for (index, item) in raw.enumerated() {
            var route: AssistantCloudRequest.Route?
            if let name = item["route"]?.stringValue {
                guard let r = AssistantCloudRequest.Route(rawValue: name) else { return .broken("route@\(index)") }
                route = r
            }
            if let message = item["message"], message.objectValue != nil {
                // 上游原样的 message → App 真正的解码路径。
                guard let response = try? RelayWire.response(from: message.renderedData()) else { return .broken("message@\(index)") }
                steps.append(Step(route: route, step: .reply(response)))
            } else if let error = item["error"], error.objectValue != nil {
                guard let status = error["status"]?.intValue else { return .broken("error@\(index)") }
                let mapped = RelayWire.error(status: status, code: error["code"]?.stringValue, retryAfter: error["retry_after"]?.intValue)
                steps.append(Step(route: route, step: .fail(mapped)))
            } else {
                return .broken("step@\(index)")
            }
        }
        return .steps(steps)
    }
}

/// 脚本化的假上游：同意闸 + 路线核对 + 计数，回放交给 `ScriptedAssistantTransport`。
final class AssistantDebugScriptTransport: AssistantTransport, @unchecked Sendable {

    /// 此刻的计数（标签与单测读）。
    struct Tally: Equatable, Sendable {
        /// `send` 被调了几次（含被同意闸挡下的）。
        var asked = 0
        /// 被同意闸挡下几次（一个字节都没发、没取脚本）。
        var blocked = 0
        /// 取走了几步脚本。
        var taken = 0
        var extract = 0
        var tools = 0
        /// 取的那一次走的路与脚本写的不一样。
        var mismatched = 0
        /// 还剩几步。
        var left = 0
        /// 脚本坏了的原因（nil = 好的）。
        var broken: String?

        var line: String {
            "SMOKE2 taken=\(taken) asked=\(asked) blocked=\(blocked) extract=\(extract) tools=\(tools) "
                + "mismatch=\(mismatched) left=\(left) bad=\(broken ?? "-")"
        }
    }

    private let lock = NSLock()
    private let inner: ScriptedAssistantTransport
    private var routes: [AssistantCloudRequest.Route?]
    private var tallyValue: Tally
    private let allowed: @Sendable () -> Bool
    /// 每次计数变了调（标签挂在这里；在主线程上调）。
    var onChange: (@Sendable (Tally) -> Void)?

    init(script: AssistantDebugScript.Script, allowed: @escaping @Sendable () -> Bool) {
        self.allowed = allowed
        switch script {
        case .steps(let steps):
            inner = ScriptedAssistantTransport(steps.map(\.step))
            routes = steps.map(\.route)
            tallyValue = Tally(left: steps.count)
        case .broken(let why):
            inner = ScriptedAssistantTransport([])
            routes = []
            tallyValue = Tally(broken: why)
        }
    }

    var tally: Tally {
        lock.lock(); defer { lock.unlock() }
        return tallyValue
    }

    /// 脚本之外收到的请求（单测看）。
    var requests: [AssistantCloudRequest] { inner.requests }

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        // 与 `RelayTransport.send` 同一道闸：不是「同意」⇒ 一个字节都不发（这里 = 不取脚本）。
        guard allowed() else {
            update { $0.asked += 1; $0.blocked += 1 }
            throw AssistantTransportError.consentWithdrawn
        }
        let (broken, expected): (Bool, AssistantCloudRequest.Route?) = {
            lock.lock(); defer { lock.unlock() }
            let index = tallyValue.taken
            return (tallyValue.broken != nil, index < routes.count ? routes[index] : nil)
        }()
        if broken {
            update { $0.asked += 1 }
            throw AssistantTransportError.malformed
        }
        let mismatch = expected.map { $0 != request.route } ?? false
        update { t in
            t.asked += 1
            if t.left > 0 { t.taken += 1; t.left -= 1 }
            if request.route == .extract { t.extract += 1 } else { t.tools += 1 }
            if mismatch { t.mismatched += 1 }
        }
        let response = try await inner.send(request)     // 脚本用完了 ⇒ 它自己抛 `malformed`
        if mismatch { throw AssistantTransportError.malformed }
        return response
    }

    private func update(_ change: (inout Tally) -> Void) {
        let snapshot: Tally = {
            lock.lock(); defer { lock.unlock() }
            change(&tallyValue)
            return tallyValue
        }()
        if let onChange { DispatchQueue.main.async { onChange(snapshot) } }
    }
}

/// 左下角一行只读小字：计数的无障碍标签（XCUITest 按标识 `smoke2.transport` 读）。挂在一个不收触摸的小窗上，不碰任何视图文件。
@MainActor
final class AssistantDebugScriptLabel {

    static let shared = AssistantDebugScriptLabel()

    private var window: UIWindow?
    private let label = UILabel()
    private var observer: NSObjectProtocol?
    private var text = ""

    func attach(to transport: AssistantDebugScriptTransport) {
        text = transport.tally.line
        transport.onChange = { tally in
            MainActor.assumeIsolated { AssistantDebugScriptLabel.shared.show(tally.line) }
        }
        // `wire` 在 App 的 init 里调，那时还没有窗口场景：等第一个场景进前台再挂。
        observer = NotificationCenter.default.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let scene = note.object as? UIWindowScene else { return }
                AssistantDebugScriptLabel.shared.install(on: scene)
            }
        }
    }

    private func install(on scene: UIWindowScene) {
        guard window == nil else { return }
        let height: CGFloat = 12
        let bounds = scene.screen.bounds
        let w = UIWindow(windowScene: scene)
        w.frame = CGRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
        w.windowLevel = .normal + 1
        w.isUserInteractionEnabled = false
        w.backgroundColor = .clear
        let root = UIViewController()
        root.view.backgroundColor = .clear
        root.view.isUserInteractionEnabled = false
        label.frame = root.view.bounds
        label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        label.font = .monospacedSystemFont(ofSize: 7, weight: .regular)
        label.textColor = UIColor.systemGray
        label.alpha = 0.7
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = AssistantDebugScript.labelIdentifier
        root.view.addSubview(label)
        w.rootViewController = root
        w.isHidden = false          // ⛔ 不 makeKey：键盘、焦点、弹层都留给 App 的主窗口
        window = w
        show(text)
    }

    private func show(_ line: String) {
        text = line
        label.text = line
        label.accessibilityLabel = line
    }
}

#endif

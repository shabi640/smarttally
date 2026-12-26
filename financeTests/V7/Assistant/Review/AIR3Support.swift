//
//  AIR3Support.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R3（通往云端的那条路）的测试件
//
//  · `AIR3.reply(_:)`：把一条「上游原样的 message JSON」经 `RelayWire.response(from:)`（App 真正的解码路径）变成脚本里的一步。
//    这样回放的 `thinking` / `compaction` / `tool_use` 块走的是与线上相同的「解析 → 进历史 → 规范写法 → 请求体」那一圈。
//  · `AIR3.write(_:_:)`：把请求体样本写到宿主机上的一个目录（默认 `/tmp/air3-fixtures`，可用环境变量 `AIR3_FIXTURE_DIR` 改；
//    经 xcodebuild 传给模拟器里的测试进程要写成 `TEST_RUNNER_AIR3_FIXTURE_DIR=…`）。
//    仓库里的 `relay/test/review2/fixtures/` 就是从那里拷进来的；重新生成的办法见 `relay/test/review2/fixtures/README.md`。
//  ⛔ 不连网络、不出现任何 key、不跑真模型：上游的回复全是手写的样本，签名之类一律是能认出来的假串。
//

import Foundation
@testable import finance

enum AIR3 {

    // MARK: 上游样本

    /// 一条上游原样的 message（`relay/PROTOCOL.md` §8.3 的形状）。`content` 是块数组的 JSON 文本，原样嵌进去。
    static func upstream(content: String, stop: String, input: Int = 900, output: Int = 120) -> String {
        """
        {"id":"msg_r3_sample","type":"message","role":"assistant","model":"claude-haiku-5-5","content":\(content),\
        "stop_reason":"\(stop)","stop_sequence":null,"stop_details":null,\
        "usage":{"input_tokens":\(input),"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":\(output)}}
        """
    }

    /// 经 App 真正的解码路径变成脚本里的一步；解析不了就让那一步报 `malformed`（测试会因此红）。
    static func reply(_ rawUpstreamMessage: String) -> ScriptedAssistantTransport.Step {
        guard let response = try? RelayWire.response(from: Data(rawUpstreamMessage.utf8)) else { return .fail(.malformed) }
        return .reply(response)
    }

    /// 发给转发服务的请求体，逐字节（`RelayTransport.send` 发的就是这一串）。
    static func wireBody(_ request: AssistantCloudRequest) -> Data {
        RelayWire.body(for: request).renderedData()
    }

    // MARK: 样本落盘

    static var fixtureDirectory: URL {
        let custom = ProcessInfo.processInfo.environment["AIR3_FIXTURE_DIR"] ?? ""
        return URL(fileURLWithPath: custom.isEmpty ? "/tmp/air3-fixtures" : custom, isDirectory: true)
    }

    /// 写一份样本（覆盖）。目录不在就建。
    static func write(_ name: String, _ data: Data) throws {
        let directory = fixtureDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    static func write(_ name: String, _ text: String) throws {
        try write(name, Data(text.utf8))
    }

    // MARK: 读消息

    static func blocks(_ message: AssistantJSON?) -> [AssistantJSON] { message?["content"]?.arrayValue ?? [] }
    static func types(_ message: AssistantJSON?) -> [String] { blocks(message).map { $0["type"]?.stringValue ?? "?" } }
    static func role(_ message: AssistantJSON?) -> String { message?["role"]?.stringValue ?? "" }
}

/// 一个假工具：被调的时候先做一件事（比如「用户此刻在设置里把联网关了」），再回一行结果。
@MainActor
final class AIR3Hook {
    var onCall: (() -> Void)?
    private(set) var calls = 0
    func fire() {
        calls += 1
        onCall?()
    }
}

@MainActor
struct AIR3HookTool: AssistantTool {
    let name: AssistantToolName
    let hook: AIR3Hook
    var result: AssistantJSON = ["count": 1, "rows": [["id": "a1b2", "date": "2026-11-24", "merchant": "Maple Cafe", "amount": 4.6, "cur": "GBP"]]]

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        hook.fire()
        return .ok(result)
    }
}

//
//  STDeepLink.swift
//  finance · v7 导航壳（P1-N，契约 §3「深链」）
//
//  `paylog://…` → 壳要做的事（纯解析，不碰路由；`AppRouter.open(url:)` 负责执行）。
//  契约列的 11 条：street  board  ledger  keeper?say=<text>  shop/<uuid>  pay/<uuid>  close（回街区根页，⛔ 不收：AI 接口批 fix10）
//                  receipt/<uuid>  bank/<ious|income|vault>  settings/power  mock/<screen-id>
//  壳补的三条（N-NOTES ③）：`pay`（不带 id = 空的进店页）、`settings`（只开设置页）、`add`（1.0 的「手记一笔」深链，
//  OpenQuickAddIntent 文件头说过它「没有删」，老用户的快捷指令里可能还在 —— 当 `pay` 处理）。
//  其余一律不认（返回 nil ⇒ `open(url:)` 返回 false）。
//  形状：scheme 不分大小写；`paylog://shop/<id>` 与 `paylog:///shop/<id>` 都认（后者 host 为空、全在 path 里）；
//  第一节（频道 / 动作名）不分大小写，`mock/` 后面的屏 id 原样保留。
//

import Foundation

enum STDeepLink: Equatable {
    case channel(STChannel)           // street / board / ledger（keeper 走下面那档）
    case keeper(say: String?, mic: Bool)   // keeper?say=<text>&mic=1（mic=1 = 开麦，小组件「说一句」用）
    case shop(UUID)                   // shop/<uuid> → 12 / 13
    case pay(shopID: UUID?)           // pay/<uuid> → 06（不带 id / add → 空的 06）
    case closeToday                   // close → 街区根页（⛔ 不写库；收摊由用户自己按，小组件钮走 App Intent）
    case receipt(UUID)                // receipt/<uuid> → 14
    case bank(BankCounter)            // bank/<ious|income|vault> → 20 / 42 / 43
    case settings(power: Bool)        // settings / settings/power → 16（+ 61 电力弹层）
    case mock(String)                 // mock/<screen-id> → MockupScreenRegistry

    static let scheme = "paylog"

    static func parse(_ url: URL) -> STDeepLink? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        var parts: [String] = []
        if let host = url.host(percentEncoded: false), !host.isEmpty { parts.append(host) }
        parts += url.path(percentEncoded: false).split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard let head = parts.first?.lowercased() else { return nil }
        let rest = Array(parts.dropFirst())

        switch head {
        case "street": return rest.isEmpty ? .channel(.street) : nil
        case "board": return rest.isEmpty ? .channel(.board) : nil
        case "ledger": return rest.isEmpty ? .channel(.ledger) : nil
        case "keeper":
            guard rest.isEmpty else { return nil }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            let say = items?.last(where: { $0.name == "say" })?.value?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let micRaw = items?.last(where: { $0.name == "mic" })?.value?.lowercased()
            let mic = micRaw == "1" || micRaw == "true"
            return .keeper(say: (say?.isEmpty ?? true) ? nil : say, mic: mic)
        case "shop":
            guard rest.count == 1, let id = UUID(uuidString: rest[0]) else { return nil }
            return .shop(id)
        case "pay":
            if rest.isEmpty { return .pay(shopID: nil) }
            guard rest.count == 1, let id = UUID(uuidString: rest[0]) else { return nil }
            return .pay(shopID: id)
        case "add":
            return rest.isEmpty ? .pay(shopID: nil) : nil
        case "close":
            return rest.isEmpty ? .closeToday : nil
        case "receipt":
            guard rest.count == 1, let id = UUID(uuidString: rest[0]) else { return nil }
            return .receipt(id)
        case "bank":
            guard rest.count == 1, let counter = BankCounter(rawValue: rest[0].lowercased()) else { return nil }
            return .bank(counter)
        case "settings":
            if rest.isEmpty { return .settings(power: false) }
            guard rest.count == 1, rest[0].lowercased() == "power" else { return nil }
            return .settings(power: true)
        case "mock":
            guard rest.count == 1 else { return nil }
            return .mock(rest[0])
        default:
            return nil
        }
    }

    /// 反过来拼链接（小组件 `widgetURL`、通知 userInfo 用同一份口径）。
    var url: URL {
        var c = URLComponents()
        c.scheme = Self.scheme
        switch self {
        case .channel(let ch): c.host = ch.rawValue
        case .keeper(let say, let mic):
            c.host = "keeper"
            var q: [URLQueryItem] = []
            if let say { q.append(URLQueryItem(name: "say", value: say)) }
            if mic { q.append(URLQueryItem(name: "mic", value: "1")) }
            if !q.isEmpty { c.queryItems = q }
        case .shop(let id): c.host = "shop"; c.path = "/\(id.uuidString)"
        case .pay(let id):
            c.host = "pay"
            if let id { c.path = "/\(id.uuidString)" }
        case .closeToday: c.host = "close"
        case .receipt(let id): c.host = "receipt"; c.path = "/\(id.uuidString)"
        case .bank(let counter): c.host = "bank"; c.path = "/\(counter.rawValue)"
        case .settings(let power):
            c.host = "settings"
            if power { c.path = "/power" }
        case .mock(let id): c.host = "mock"; c.path = "/\(id)"
        }
        return c.url ?? URL(string: "\(Self.scheme)://street")!
    }
}

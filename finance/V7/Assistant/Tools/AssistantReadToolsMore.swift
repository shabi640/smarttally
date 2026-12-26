//
//  AssistantReadToolsMore.swift
//  finance · v7 AI 接口批 · 读取：其余九个（单元 B4；规格 §5.2）
//
//  get_bank · get_bills · get_shops · get_history · get_settings（P1）/ get_rules · get_tax_box · get_warranties · get_rewards（P2）
//  —— 九个接口按领域拆在 `AssistantReadToolsMore+<领域>.swift` 里，这里是名单和共用的零件。
//
//  ⭐ 一个数只有一个出处（同 B3）：每个数、每份名单都直接调界面上那一页用的同一个引擎函数 / 页面模型的取数口
//    （钱庄页 `IOUEngine` / `VaultEngine` / `IncomeEngine`、固定账单页 `BillsEngine`、店的管理 `StreetEngine.shops`、规则页 `RulesEngine.groups`、
//    回执页 `HistoryEngine.filter`、设置页 `StreetSettings`、鞋盒 `StickerEngine.shoebox*`、保修柜 `StickerEngine.warranties`、
//    告示 `BulletinEngine.posters`、街上的东西 `ItemsEngine`），⛔ 不在接口里另写求和 / 排序 / 口径。
//  ⭐ 读口自己读全局时钟的，整次调用包在 `AssistantNumbers.reading(at: ctx.now)` 里（B3 的零件）。
//  ⭐ 九个接口全部只读：⛔ 不写库、不发事件、不调 `renewIfNeeded` / `runDue` / `generateIfDue` 这类会写的函数。
//  ⭐ 隐私：这九个接口的返回里没有地点名、付款卡名（这两样只由 `get_receipt` / `find_receipts.fields` 给，RULINGS F2-7），
//    也没有经纬度（任何接口都不出）；`get_settings` 只给 v7 设置页上有的键，外加联网同意的当前状态。
//

import Foundation
import SwiftData

@MainActor
enum AssistantReadToolsMore {
    static var tools: [any AssistantTool] {
        AssistantReadGate.wrap([AssistantToolGetBank(), AssistantToolGetBills(), AssistantToolGetShops(), AssistantToolGetHistory(),
                                AssistantToolGetSettings(), AssistantToolGetRules(), AssistantToolGetTaxBox(), AssistantToolGetWarranties(),
                                AssistantToolGetRewards()])
    }
}

// MARK: - 共用零件

@MainActor
enum AssistantMore {

    /// `limit`：整数、≥ 0，超过 `maxRows` 按 `maxRows`（同 `find_receipts`）；没给 = `defaultRows`；负数 / 小数 / 不是数字 ⇒ `invalid`。
    static func limit(_ input: AssistantJSON, defaultRows: Int, maxRows: Int, lang: String) -> Result<Int, AssistantToolError> {
        guard let raw = input["limit"] else { return .success(defaultRows) }
        guard let n = raw.intValue, n >= 0 else {
            return .failure(AssistantToolError(.invalid, L("limit 要是 0 到 \(maxRows) 的整数。", "limit must be a whole number from 0 to \(maxRows).", lang)))
        }
        return .success(min(n, maxRows))
    }

    /// 枚举参数：没给 = nil；给了就必须是那几个取值之一。
    static func choice<T: RawRepresentable>(_ input: AssistantJSON, _ key: String, _ type: T.Type,
                                            lang: String) -> Result<T?, AssistantToolError> where T.RawValue == String {
        guard let raw = input[key] else { return .success(nil) }
        guard let s = raw.stringValue, let value = T(rawValue: s) else {
            return .failure(AssistantToolError(.invalid, L("\(key) 的取值不对。", "\(key) isn't one of the allowed values.", lang)))
        }
        return .success(value)
    }

    /// 字符串参数：没给 / 全是空白 = nil；不是字符串 ⇒ `invalid`。
    static func text(_ input: AssistantJSON, _ key: String, lang: String) -> Result<String?, AssistantToolError> {
        guard let raw = input[key] else { return .success(nil) }
        guard let s = raw.stringValue else {
            return .failure(AssistantToolError(.invalid, L("\(key) 要是一串字。", "\(key) must be a string.", lang)))
        }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return .success(trimmed.isEmpty ? nil : trimmed)
    }

    /// 本地日历日 `YYYY-MM-DD` → 那天 00:00；写法不对 / 日子不存在（2 月 30 日）⇒ nil。
    static func date(_ text: String) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let day = StreetClock.date(fromDayKey: text), StreetClock.dayKey(day) == text else { return nil }
        return StreetClock.startOfDay(day)
    }

    /// 币种码的排法：主币种在前，其余按币种码（全 App 一个写法：`StreetEngine` / 钱庄页 / 鞋盒都这么排）。
    static func orderedCurrencies(_ codes: some Sequence<String>, home: String) -> [String] {
        let homeCode = E2Ledger.code(home)
        return Array(Set(codes.map(E2Ledger.code))).sorted { a, b in
            if (a == homeCode) != (b == homeCode) { return a == homeCode }
            return a < b
        }
    }

    /// 日期进 JSON（本地日历日）。
    static func day(_ date: Date) -> AssistantJSON { .string(StreetClock.dayKey(date)) }

    /// 一串字截到 `limit` 个字（同行里的商户 / 备注，`AssistantRow.clip`）。
    static func clip(_ text: String?, _ limit: Int? = nil) -> String {
        AssistantRow.clip(text, limit ?? AssistantRow.merchantLimit)
    }

    /// 一组对象当 JSON 数组。
    static func array(_ items: [AssistantJSON]) -> AssistantJSON { .array(items) }

    /// `[{cur, total}]`（`count` 不为 nil 时多一格 `n`）：币种已经分好、排好，金额按币种最小单位取整。
    static func totals(_ pairs: [(cur: String, total: Double, n: Int?)]) -> AssistantJSON {
        .array(pairs.map { p in
            .compact([("cur", .string(p.cur)), ("total", AssistantNumbers.money(p.total, p.cur)), ("n", p.n.map { .number(Double($0)) })])
        })
    }

    /// 一组 id 各自的短 id：先都取 8 位，在 `universe`（这一类对象的全部 id）里撞了的加长。契约 §2.3 的写法，银行 / 账单 / 保修件 / 金库目标 / 店 / 规则共用。
    static func shortIDs(_ ids: [UUID], among universe: [UUID]) -> [UUID: String] {
        AssistantShortID.short(ids, among: universe)
    }

    /// 模型给的 id（≥ 8 位十六进制前缀或完整 UUID，大小写不论）是不是 `id` 的前缀（`AssistantShortID.matches`）。
    static func matches(_ text: String, _ id: UUID) -> Bool { AssistantShortID.matches(text, id) }

    /// 一句 `invalid`。
    static func invalid(_ zh: String, _ en: String, _ lang: String) -> AssistantToolResult {
        AssistantNumbers.invalid(zh, en, lang)
    }
}

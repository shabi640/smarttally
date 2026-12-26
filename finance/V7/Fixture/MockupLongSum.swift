//
//  MockupLongSum.swift —— 调试工具：把夹具里的钱整体放大，看位数多的钱会不会把版面撑坏（只在 DEBUG 构建里有；Release 里下面全是原样返回的空壳）
//
//  用法（拍图）：bash scripts/v7/shots/shoot-all.sh <out> <屏号…> -- -STLongSum KRW
//  四套（`-STLongSum <名字>`，只在夹具模式 `-v7Fixture mockup` 下认）：
//    KRW   主币种换成韩元，× 2,000、取到 100（订阅价、每日一刷等不乘）
//    VND   主币种换成越南盾，× 35,000、取到 1,000
//    JPY   主币种换成日元，× 200、取到 10（夹具里那条日元街 25 屏不动、也不要拍它）
//    GBPP  主币种还是英镑，× 1.37、留两位小数（看带零头的英镑）
//  另有两个只给「拍位数」用的口子：`-STDraftAmt <数>` 把每张草稿卡的金额钉成这个数；`-STPrefillDigits <数字串>` 把金额键盘的初始输入钉成这串（9 位键盘）。
//
//  怎么乘（一处说清）：
//   · 夹具种完之后 `scaleAll` 把库里每个金额乘一遍（交易、定期、金库目标、电力计划、保修价、月结单、日结单、各店额度、变更记录里的「£数」）；
//   · 屏幕组 `prepare` 里写死的小数（草稿卡 / AA 分账 / 还钱 / 改额度）在源头用 `ls` 乘；`prepare` 之后再 `scaleAll(afterPrepare: true)` 补乘 prepare 新写进库的行 ——
//     这一遍只乘「看起来还没乘过」的数（`ls` 吐出来的数记在 `produced` 里；整数三套里 ≥ 1000 的数一定是乘过的），所以 94 的欠条行、11 / 51 的部分行不再乘两遍。
//   · GBPP 没有「≥ 1000」这条判据，靠 `produced`；AA 的各人份额也记进去（`noteDerived`）。有漏的话只会是某一行少乘一遍（数偏小），不会偏大。
//

import Foundation
import SwiftData

enum MockupLongSum {

    #if DEBUG

    struct Spec {
        let code: String
        let factor: Double
        let step: Double
    }

    /// 单测里指定哪一套（单测起不了带参数的 App；只在 DEBUG 里有）。nil = 看启动参数。
    static var testSpecName: String?

    static var spec: Spec? {
        let fromTest = testSpecName
        guard fromTest != nil || V7LaunchOptions.isMockupFixture, let name = fromTest ?? argValue("-STLongSum") else { return nil }
        switch name.uppercased() {
        case "KRW": return Spec(code: "KRW", factor: 2000, step: 100)
        case "VND": return Spec(code: "VND", factor: 35000, step: 1000)
        case "JPY": return Spec(code: "JPY", factor: 200, step: 10)
        case "GBPP": return Spec(code: "GBP", factor: 1.37, step: 0.01)
        default: return nil
        }
    }

    static var currencyCode: String { spec?.code ?? "GBP" }

    static func argValue(_ key: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.lastIndex(of: key), args.indices.contains(i + 1) else { return nil }
        return args[i + 1]
    }

    /// 草稿卡金额钉死（`-STDraftAmt`）。
    static var draftAmountOverride: Double? { argValue("-STDraftAmt").flatMap { Double($0) } }
    /// 金额键盘初始输入钉死（`-STPrefillDigits`）。
    static var prefillDigits: String? { argValue("-STPrefillDigits") }

    /// 已经乘过的数（`ls` 的输出 + 各人份额）；每次种库时清空。
    private static var produced = Set<Double>()
    /// 种库 / prepare 里已经乘过的实体。
    private static var scaled = Set<PersistentIdentifier>()

    /// 不放大的小票（日元那套里 10 月的日元街：它们本来就写成日元，放大会让 10 月比别的月大几十倍、「比上月同期」写成负一千多万）。
    private static var untouched = Set<UUID>()

    static func keepAsIs(_ id: UUID) {
        guard spec != nil else { return }
        untouched.insert(id)
    }

    static func reset() {
        produced.removeAll()
        scaled.removeAll()
        untouched.removeAll()
    }

    static func conv(_ v: Double, _ s: Spec) -> Double {
        let q = (v * s.factor / s.step).rounded()
        return s.step < 1 ? q / (1 / s.step).rounded() : q * s.step
    }

    /// 「这个数看起来已经乘过了」：吐出来过的，或整数三套里 ≥ 1000。
    private static func looksScaled(_ v: Double, _ s: Spec) -> Bool {
        produced.contains(v) || (s.factor >= 200 && abs(v) >= 1000)
    }

    /// 写死的小数在源头乘一遍（幂等：已经乘过的原样返回）。
    static func ls(_ v: Double) -> Double {
        guard let s = spec, !looksScaled(v, s) else { return v }
        let r = conv(v, s)
        produced.insert(r)
        return r
    }
    static func ls(_ v: Double, code: String) -> Double { code == spec?.code ? ls(v) : v }
    static func ls(_ v: Double?, code: String) -> Double? { v.map { ls($0, code: code) } }

    /// 算出来的数（AA 各人份额等）也记成「乘过的」，`afterPrepare` 那一遍不再碰。
    static func noteDerived(_ values: [Double]) {
        guard spec != nil else { return }
        for v in values { produced.insert(v) }
    }

    /// 文字里的 £数 换成新币种的数（变更记录的标题 / 说明）。
    private static func text(_ str: String, _ s: Spec) -> String {
        guard str.contains("£"), let re = try? NSRegularExpression(pattern: "£([0-9][0-9,]*)(\\.[0-9]+)?") else { return str }
        let ns = str as NSString
        var out = ""; var last = 0
        for m in re.matches(in: str, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            let whole = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")
            let frac = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
            let v = conv(Double(whole + frac) ?? 0, s)
            out += s.step < 1 ? STMoney.compact(v, s.code) : STMoney.whole(v, s.code)
            last = m.range.location + m.range.length
        }
        out += ns.substring(from: last)
        return out
    }

    /// 种库那一遍（`afterPrepare == false`）：库里没乘过的实体全乘；`prepare` 之后那一遍（`true`）只乘「看起来还没乘过」的数。
    static func scaleAll(_ c: ModelContext, afterPrepare: Bool = false, dayCloses: Bool = true) throws {
        guard let s = spec else { return }
        try c.save()   // 先存盘：临时 id 变成永久 id 之后才认得出「乘过了」
        func once(_ id: PersistentIdentifier) -> Bool { scaled.insert(id).inserted }
        func f(_ v: Double) -> Double { afterPrepare && looksScaled(v, s) ? v : conv(v, s) }
        for t in try c.fetch(FetchDescriptor<Transaction>()) where t.currencyCode == s.code && !untouched.contains(t.id) && once(t.persistentModelID) {
            t.amount = f(t.amount)
            if let x = t.splitTotal { t.splitTotal = f(x) }
        }
        for t in try c.fetch(FetchDescriptor<RecurringTemplate>()) where t.currency == s.code && once(t.persistentModelID) {
            t.amount = f(t.amount)
        }
        for t in try c.fetch(FetchDescriptor<VaultGoal>()) where t.currencyCode == s.code && once(t.persistentModelID) {
            t.target = f(t.target)
            if let x = t.autoSaveAmount { t.autoSaveAmount = f(x) }
        }
        for t in try c.fetch(FetchDescriptor<PowerPlan>()) where t.currencyCode == s.code && once(t.persistentModelID) {
            t.amount = f(t.amount)
        }
        for t in try c.fetch(FetchDescriptor<WarrantyItem>()) where t.currencyCode == s.code && once(t.persistentModelID) {
            if let x = t.price { t.price = f(x) }
        }
        for t in try c.fetch(FetchDescriptor<MonthStatement>()) where t.currencyCode == s.code && once(t.persistentModelID) {
            t.total = f(t.total)
            if let x = t.powerAmount { t.powerAmount = f(x) }
            t.lines = t.lines.map { var l = $0; l.total = f(l.total); return l }
            if let r = t.remark { t.remark = text(r, s) }
        }
        if dayCloses {
            for t in try c.fetch(FetchDescriptor<DayClose>()) where once(t.persistentModelID) {
                t.totals = t.totals.map { var x = $0; if x.currency == s.code { x.total = f(x.total) }; return x }
                if let x = t.powerLeft { t.powerLeft = f(x) }
            }
        }
        for t in try c.fetch(FetchDescriptor<TransactionCategory>()) where once(t.persistentModelID) {
            if let x = t.monthlyLimit { t.monthlyLimit = f(x) }
        }
        try c.save()
        for t in try c.fetch(FetchDescriptor<ChangeRecord>()) where once(t.persistentModelID) {
            t.titleZh = text(t.titleZh, s); t.titleEn = text(t.titleEn, s)
            t.detailZh = t.detailZh.map { text($0, s) }; t.detailEn = t.detailEn.map { text($0, s) }
        }
    }

    #else

    // Release：没有任何开关，全是原样返回（钩子留在调用点，编译后等于什么都没做）。
    static var currencyCode: String { "GBP" }
    static var draftAmountOverride: Double? { nil }
    static var prefillDigits: String? { nil }
    static func reset() {}
    static func keepAsIs(_ id: UUID) {}
    static func ls(_ v: Double) -> Double { v }
    static func ls(_ v: Double, code: String) -> Double { v }
    static func ls(_ v: Double?, code: String) -> Double? { v }
    static func noteDerived(_ values: [Double]) {}
    static func scaleAll(_ c: ModelContext, afterPrepare: Bool = false, dayCloses: Bool = true) throws {}

    #endif
}

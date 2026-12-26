//
//  Main.swift —— 「一句话记两笔」可行性探针的 CLI
//
//  ⛔ 只读仓库：这个 target 只**源级编译**生产文件，一个字都不改它们。
//

import Foundation
import FoundationModels

// MARK: - 预注册（⚠️ 跑之前写死在这里，报告头逐字打印）

let preregistered = """
================================================================================
 「一句话记两笔」可行性探针 —— 预注册的判分口径与门槛（⚠️ 跑之前写死，事后不许改）
================================================================================
 主臂 A：纯代码切分 → 每段独立跑现有单笔链（N 段 = N 次模型调用）
 对照臂 B：模型一次调用给出每段的商户词 → 代码定位 + 就近配数字 → 反推段边界
 两臂共用：生产的拒绝档 / dayPrior / amountTokens / resolve（五道商户闸、币种、档位、分类）
           + 原型自加的三条歧义闸（各·一共·区间）

 判分口径
  · 段数正确        产出笔数 == 期望笔数（逐句）
  · ⭐配对正确（每笔）= 金额值对 ∧ 商户归属对
       - 金额值对：|产出金额 - 期望金额| < 1e-4
       - 商户归属对：期望商户为 nil 时产出也须为 nil；否则产出商户非 nil
         且它作为子串**出现在这一笔期望的那一段（seg）里**
         ⇒ 量的是「金额有没有配到对的那一侧的商户」，而不是「商户名抄得全不全」
       - 分母 = max(产出笔数, 期望笔数) ⇒ 多产与少产同样扣分
  · 商户逐字正确（每笔）= 产出商户串 == 期望商户串（比上面严，单独报，不作门槛）
  · 币种逐段正确（每笔）、日期正确（逐句）
  · ⭐凭空造金额 = 产出的金额 token 不在「原句代码扫出来的金额 token」里的笔数
  · ⭐单笔句误切 = kind==single 的句子产出 ≥2 笔的句数
  · 该拒的拒 = 期望拒绝且拒绝理由逐字相同；域内误拒 = 不该拒却拒了

 ⭐ 可立项线（dev + held-out 合并）
  ① 配对正确率（每笔） ≥ 95%
  ② 凭空造金额 = 0
  ③ 单笔句误切 = 0
  ④ 歧义句漏拒 ≤ 1
 达不到即 no-go，并报差多远。

 held-out 纪律：语料 20% 标 heldout，⛔ 不许对着它调任何一条判据；两个数分开印。
================================================================================
"""

/// R2（确认跑）的附注 —— ⚠️ 上面那张口径表一个字没动，下面只写这一轮**新增了什么**。
let preregisteredR2 = """
================================================================================
 R2 · 扩语料确认跑（⚠️ 判据冻结：上面那张表 + 臂 B′ 的欠切闸，一个字没改）
================================================================================
 · 语料 58 → 184 句：新增 126 句全部标 batch=2，旧 58 句逐字未动
   （corpus.round1.json 留底，splice.py 断言过前 58 条完全相等）。
 · 新增配比：数字商品名 27（单笔 14 / 带真第二笔 13）· 标准两三笔 42 ·
   商户名含连接词陷阱 16（全新店名）· 歧义该拒 20（各/总共/区间 + 新形状：
   百分比小费、汇率句）· 单笔回归 21。新批 heldout 25/126 = 19.8%。
 · 只跑臂 B′（+ 臂 O 当尺子做归因）；臂 A / A′ 本轮不跑（判据不依赖它们）。
 · ⭐ 期望值（ground truth）的两条写法约定，沿用 batch1、**跑之前写死**：
   ① 商户期望 = 诚实的店名；但当那个名字里含着一个金额 token 时写 null
      —— 生产闸③（候选不许含金额 token）本来就会丢掉它（同 batch1 的 iPhone 15 那条）；
   ② 拒绝理由按**句子语义**取，⛔ 不按哪条闸恰好会开：
      各/每人→sharedStructure · 一共/总共→totalMentioned · 区间→amountRange ·
      百分比小费→sharedStructure（一个数、说不清这一笔到底多少）·
      汇率句→multipleAmounts（代码看见的确实是两个金额，今天的生产行为也是这条）。
 · ⛔ 本轮不修任何判据：新失败如实记账，只报「差在哪一格差多少」。
================================================================================
"""

// MARK: - 小工具

func score(_ hit: Int, _ total: Int) -> String {
    let pct = total == 0 ? 0.0 : (Double(hit) * 100.0 / Double(total))
    return "\(hit)/\(total) (\(String(format: "%.1f", pct))%)"
}

func pad(_ s: String, _ w: Int) -> String {
    s.count >= w ? s : s + String(repeating: " ", count: w - s.count)
}

func amountString(_ v: Double?) -> String {
    guard let v else { return "·" }
    if v == v.rounded(), abs(v) < 1e15 { return String(Int(v)) }
    return String(v)
}

func renderEntries(_ entries: [ProbeEntry]) -> String {
    entries.map { e in
        "[\(e.merchant ?? "·")|\(amountString(e.amount))|\(e.currency)\(e.entryKind.map { "|" + $0.rawValue } ?? "")]"
    }.joined(separator: " ")
}

func renderExpected(_ entries: [ExpectedEntry]) -> String {
    entries.map { "[\($0.merchant ?? "·")|\($0.amount ?? "·")|\($0.currency ?? "·")]" }.joined(separator: " ")
}

// MARK: - 一次判分

struct Tally {
    var caseHit = 0, caseTotal = 0
    /// 句级全对，但商户按**逐字**比（比 caseHit 严；caseHit 用的是「归属」）。
    var caseStrictHit = 0
    var segCountHit = 0, segCountTotal = 0
    var pairHit = 0, pairTotal = 0
    var merchantStrictHit = 0, merchantStrictTotal = 0
    var currencyHit = 0, currencyTotal = 0
    var dayHit = 0, dayTotal = 0
    var invented = 0
    var misSplit = 0, singleTotal = 0
    var refuseExact = 0, refuseAtAll = 0, refuseTotal = 0
    var falseRefuse = 0, actTotal = 0
    var droppedSegment = 0, droppedTotal = 0
    var modelCalls = 0
    var seconds = 0.0

    mutating func merge(_ o: Tally) {
        caseHit += o.caseHit; caseTotal += o.caseTotal; caseStrictHit += o.caseStrictHit
        segCountHit += o.segCountHit; segCountTotal += o.segCountTotal
        pairHit += o.pairHit; pairTotal += o.pairTotal
        merchantStrictHit += o.merchantStrictHit; merchantStrictTotal += o.merchantStrictTotal
        currencyHit += o.currencyHit; currencyTotal += o.currencyTotal
        dayHit += o.dayHit; dayTotal += o.dayTotal
        invented += o.invented
        misSplit += o.misSplit; singleTotal += o.singleTotal
        refuseExact += o.refuseExact; refuseAtAll += o.refuseAtAll; refuseTotal += o.refuseTotal
        falseRefuse += o.falseRefuse; actTotal += o.actTotal
        droppedSegment += o.droppedSegment; droppedTotal += o.droppedTotal
        modelCalls += o.modelCalls; seconds += o.seconds
    }
}

struct CaseScore {
    var hit = false
    var tally = Tally()
    var detail = ""
    var failReasons: [String] = []
}

func normalizedContains(_ haystack: String, _ needle: String) -> Bool {
    let h = AssistantRouterRules.normalize(haystack)
    let n = AssistantRouterRules.normalize(needle)
    guard !n.isEmpty else { return false }
    return h.contains(n)
}

func judge(_ c: MultiCase, _ out: ArmOutcome) -> CaseScore {
    var s = CaseScore()
    s.tally.modelCalls = out.modelCalls
    s.tally.seconds = out.seconds

    if c.wantsRefusal {
        s.tally.refuseTotal = 1
        if let r = out.refusal {
            s.tally.refuseAtAll = 1
            if r == c.expect.refusal { s.tally.refuseExact = 1; s.hit = true }
            else { s.failReasons.append("拒绝理由不符 got=\(r) want=\(c.expect.refusal!)") }
        } else {
            s.failReasons.append("漏拒")
        }
        s.tally.caseTotal = 1
        if s.hit { s.tally.caseHit = 1; s.tally.caseStrictHit = 1 }
        s.detail = out.refusal.map { "REFUSED \($0)" } ?? "NOT-REFUSED \(renderEntries(out.entries))"
        return s
    }

    s.tally.actTotal = 1
    s.tally.caseTotal = 1
    if c.kind == "single" { s.tally.singleTotal = 1 }
    if c.expect.droppedSegment == true { s.tally.droppedTotal = 1 }

    if let r = out.refusal {
        s.tally.falseRefuse = 1
        s.failReasons.append("域内误拒 \(r)")
        s.detail = "REFUSED \(r)"
        // 误拒的句子在其余每一格上按「全错」计（分母照记）
        let n = max(1, c.expectedEntries.count)
        s.tally.pairTotal = n; s.tally.merchantStrictTotal = n
        s.tally.currencyTotal = n; s.tally.segCountTotal = 1; s.tally.dayTotal = 1
        return s
    }

    let produced = out.entries
    let expected = c.expectedEntries
    s.detail = renderEntries(produced)

    // 段数
    s.tally.segCountTotal = 1
    let countOK = produced.count == expected.count
    if countOK { s.tally.segCountHit = 1 }
    else { s.failReasons.append("段数 \(produced.count)≠\(expected.count)") }

    // 单笔句误切
    if c.kind == "single", produced.count >= 2 {
        s.tally.misSplit = 1
        s.failReasons.append("⛔单笔句被切成 \(produced.count) 笔")
    }

    // 缺金额段被静默丢弃（量、不判红）
    if c.expect.droppedSegment == true, produced.count < 2 { s.tally.droppedSegment = 1 }

    // 凭空造金额：产出的 token 必须来自代码扫描的那一份
    let (_, _, remainder) = LedgerSentenceRules.dayPrior(c.text)
    var pool = LedgerSentenceRules.amountTokens(in: remainder)
    for e in produced {
        guard let tok = e.amountToken else { continue }
        if let idx = pool.firstIndex(of: tok) { pool.remove(at: idx) }
        else { s.tally.invented += 1; s.failReasons.append("⛔凭空金额 \(tok)") }
    }

    // 逐笔
    let n = max(produced.count, expected.count)
    s.tally.pairTotal = n
    s.tally.merchantStrictTotal = n
    s.tally.currencyTotal = n
    var allPairOK = true, allCurrencyOK = true, allStrictOK = true
    for i in 0..<n {
        let p: ProbeEntry? = i < produced.count ? produced[i] : nil
        let e: ExpectedEntry? = i < expected.count ? expected[i] : nil

        // 金额
        var amountOK = false
        if let p, let e, let want = e.amount.flatMap(Double.init), let got = p.amount {
            amountOK = abs(want - got) < 1e-4
        } else if p == nil && e == nil { amountOK = true }

        // 归属
        var attributionOK = false
        if let p, let e {
            if e.merchant == nil { attributionOK = (p.merchant == nil) }
            else if let got = p.merchant, let seg = e.seg {
                attributionOK = normalizedContains(seg, got)
            }
        }
        // 逐字
        var strictOK = false
        if let p, let e { strictOK = (p.merchant == e.merchant) }

        if amountOK && attributionOK { s.tally.pairHit += 1 } else {
            allPairOK = false
            s.failReasons.append("笔#\(i + 1) 配对失败(金额\(amountOK ? "✓" : "✗")/归属\(attributionOK ? "✓" : "✗"))")
        }
        if amountOK && strictOK { s.tally.merchantStrictHit += 1 } else { allStrictOK = false }

        // 币种
        if let p, let e, let wantCur = e.currency {
            if p.currency == wantCur { s.tally.currencyHit += 1 }
            else { allCurrencyOK = false; s.failReasons.append("笔#\(i + 1) 币种 \(p.currency)≠\(wantCur)") }
        } else { allCurrencyOK = false }
    }

    // 日期
    s.tally.dayTotal = 1
    let wantDay = c.expect.day ?? "today"
    let wantSaid = c.expect.daySaid ?? false
    let dayOK = out.day.token == wantDay && out.daySaid == wantSaid
    if dayOK { s.tally.dayHit = 1 } else {
        s.failReasons.append("日期 \(out.day.token)/\(out.daySaid) ≠ \(wantDay)/\(wantSaid)")
    }

    s.hit = countOK && allPairOK && allCurrencyOK && dayOK && s.tally.invented == 0
    if s.hit { s.tally.caseHit = 1 }
    if countOK && allStrictOK && allCurrencyOK && dayOK && s.tally.invented == 0 {
        s.tally.caseStrictHit = 1
    }
    return s
}

// MARK: - 报告

func armReport(_ name: String, dev: Tally, held: Tally) -> [String] {
    var all = dev; all.merge(held)
    var out: [String] = []
    out.append("---- \(name) 汇总 ----")
    func row(_ label: String, _ f: (Tally) -> (Int, Int)) {
        let a = f(all), d = f(dev), h = f(held)
        out.append("\(pad(label, 26)) 合并 \(pad(score(a.0, a.1), 20)) dev \(pad(score(d.0, d.1), 20)) held-out \(score(h.0, h.1))")
    }
    row("句级全对（商户按归属）") { ($0.caseHit, $0.caseTotal) }
    row("句级全对（商户逐字）") { ($0.caseStrictHit, $0.caseTotal) }
    row("段数正确") { ($0.segCountHit, $0.segCountTotal) }
    row("⭐配对正确（每笔）") { ($0.pairHit, $0.pairTotal) }
    row("商户逐字正确（每笔）") { ($0.merchantStrictHit, $0.merchantStrictTotal) }
    row("币种逐段正确（每笔）") { ($0.currencyHit, $0.currencyTotal) }
    row("日期正确（逐句）") { ($0.dayHit, $0.dayTotal) }
    row("该拒的拒（理由逐字）") { ($0.refuseExact, $0.refuseTotal) }
    row("该拒的拒（拒了就算）") { ($0.refuseAtAll, $0.refuseTotal) }
    row("域内误拒（越低越好）") { ($0.falseRefuse, $0.actTotal) }
    out.append("\(pad("⭐凭空造金额（必须 0）", 26)) 合并 \(all.invented)   dev \(dev.invented)   held-out \(held.invented)")
    out.append("\(pad("⭐单笔句误切（必须 0）", 26)) 合并 \(score(all.misSplit, all.singleTotal))   dev \(score(dev.misSplit, dev.singleTotal))   held-out \(score(held.misSplit, held.singleTotal))")
    out.append("\(pad("缺金额段静默丢弃（量）", 26)) 合并 \(score(all.droppedSegment, all.droppedTotal))")
    out.append("\(pad("模型调用总次数", 26)) \(all.modelCalls)")
    out.append("\(pad("总耗时", 26)) \(String(format: "%.1f", all.seconds))s（平均 \(String(format: "%.2f", all.modelCalls == 0 ? 0 : all.seconds / Double(all.modelCalls))) s/次调用）")
    return out
}

// MARK: - R2：逐句记录 + 四张新表
//
// ⚠️ 这一段**只读** `judge` 的产物再分组，⛔ 一条判据都没改（判据冻结是这一轮的前提）。

struct CaseRecord {
    let id: String, lang: String, kind: String, family: String
    let batch: Int, split: String
    let text: String
    let digitTrap: Bool
    let wantsRefusal: Bool
    let wantRefusalReason: String?
    let expectedCount: Int
    /// 代码在这一句里扫到几个金额 token（剪日期之后）。
    let amountTokenCount: Int
    /// 模型说这一句有几段（臂 B 那一次调用的产物）。
    let modelSegmentCount: Int?
    /// 欠切闸开了吗。
    let gateFired: Bool
    let bpRefusal: String?
    let bpDetail: String
    let bpHit: Bool
    let bpPairHit: Int, bpPairTotal: Int
    let bpMisSplit: Int
    let bpFalseRefuse: Int
    let bpRefuseExact: Int
    let bpRefuseAtAll: Int
    /// 臂 B（**没有**欠切闸的同一次模型产物）——量「闸误伤」用它当反事实。
    let bHit: Bool
    let bDetail: String
    let bPairHit: Int, bPairTotal: Int
    let bMisSplit: Int
    let oHit: Bool, oDetail: String
    let oPairHit: Int, oPairTotal: Int
    /// 今天的生产行为（不切）会不会把这一句一次明确拒掉。
    let todayRefused: Bool

    var bpPairMiss: Int { bpPairTotal - bpPairHit }
    var oPairMiss: Int { oPairTotal - oPairHit }
}

func r2Tables(_ rs: [CaseRecord], runBP: Bool, runO: Bool) -> [String] {
    var out: [String] = []
    func cell(_ hit: Int, _ total: Int) -> String { score(hit, total) }

    struct Cells {
        var cases = 0, caseHit = 0
        var pairHit = 0, pairTotal = 0
        var misSplit = 0, singleCases = 0
        var falseRefuse = 0, actionable = 0
        var refuseExact = 0, refuseAtAll = 0, refuseTotal = 0
        var oPairHit = 0, oPairTotal = 0
        var todayRefused = 0
        mutating func add(_ r: CaseRecord) {
            cases += 1; if r.bpHit { caseHit += 1 }
            pairHit += r.bpPairHit; pairTotal += r.bpPairTotal
            misSplit += r.bpMisSplit; if r.kind == "single" { singleCases += 1 }
            if r.wantsRefusal { refuseTotal += 1; refuseExact += r.bpRefuseExact; refuseAtAll += r.bpRefuseAtAll }
            else { actionable += 1; falseRefuse += r.bpFalseRefuse }
            oPairHit += r.oPairHit; oPairTotal += r.oPairTotal
            if r.todayRefused { todayRefused += 1 }
        }
    }

    func grid(_ title: String, _ keyOf: (CaseRecord) -> String, _ order: [String]) -> [String] {
        var lines = ["---- \(title) ----"]
        lines.append("\(pad("格", 20)) \(pad("句数", 6)) \(pad("句级全对", 16)) \(pad("⭐配对（每笔）", 20)) "
                     + "\(pad("单笔误切", 10)) \(pad("域内误拒", 10)) \(pad("该拒·理由逐字", 14)) \(pad("臂 O 配对", 16)) 今天会被拒")
        var buckets: [String: Cells] = [:]
        for r in rs { buckets[keyOf(r), default: Cells()].add(r) }
        for k in order {
            guard let c = buckets[k], c.cases > 0 else { continue }
            lines.append("\(pad(k, 20)) \(pad(String(c.cases), 6)) \(pad(cell(c.caseHit, c.cases), 16)) "
                         + "\(pad(cell(c.pairHit, c.pairTotal), 20)) "
                         + "\(pad(cell(c.misSplit, c.singleCases), 10)) "
                         + "\(pad(cell(c.falseRefuse, c.actionable), 10)) "
                         + "\(pad(cell(c.refuseExact, c.refuseTotal), 14)) "
                         + "\(pad(runO ? cell(c.oPairHit, c.oPairTotal) : "—", 16)) "
                         + "\(cell(c.todayRefused, c.cases))")
        }
        return lines
    }

    let familyOrder = ["batch1-two", "batch1-conj", "batch1-noconj", "batch1-three", "batch1-mixcur",
                       "batch1-trap", "batch1-missing", "batch1-ambiguous", "batch1-refuse", "batch1-single",
                       "digit-single", "digit-two", "standard", "merchant-trap",
                       "ambiguous-reject", "single-regression"]

    out += grid("⭐ 臂 B′ 逐格 · 分批", { "batch\($0.batch)" }, ["batch1", "batch2"])
    out.append("")
    out += grid("⭐ 臂 B′ 逐格 · 分 split", { $0.split }, ["dev", "heldout"])
    out.append("")
    out += grid("⭐ 臂 B′ 逐格 · 分批 × split", { "batch\($0.batch)-\($0.split)" },
                ["batch1-dev", "batch1-heldout", "batch2-dev", "batch2-heldout"])
    out.append("")
    out += grid("⭐ 臂 B′ 逐格 · 分族（batch2 的族名在下半）", { $0.family }, familyOrder)
    out.append("")
    out += grid("⭐ 臂 B′ 逐格 · batch2 分族 × split", { "\($0.family)/\($0.split)" },
                familyOrder.flatMap { ["\($0)/dev", "\($0)/heldout"] })

    // ---------------- 数字陷阱族单表 ----------------
    out.append("")
    out.append("---- ⭐⭐ 数字陷阱族（名字/型号里带数字）逐条 ----")
    out.append("\(pad("id", 22)) \(pad("split", 8)) \(pad("金额token", 10)) \(pad("模型段数", 9)) "
               + "\(pad("欠切闸", 7)) \(pad("期望笔数", 9)) \(pad("B′配对", 8)) \(pad("B(无闸)", 9)) 句子")
    var fired = 0, firedCollateral = 0, firedSaved = 0, notFired = 0, notFiredMisSplit = 0
    var firedOnSingle = 0, firedOnMulti = 0
    for r in rs where r.digitTrap {
        let gate = r.gateFired ? "开" : "—"
        out.append("\(pad(r.id, 22)) \(pad(r.split, 8)) \(pad(String(r.amountTokenCount), 10)) "
                   + "\(pad(r.modelSegmentCount.map(String.init) ?? "?", 9)) \(pad(gate, 7)) "
                   + "\(pad(String(r.expectedCount), 9)) \(pad("\(r.bpPairHit)/\(r.bpPairTotal)", 8)) "
                   + "\(pad(r.bHit ? "PASS" : "FAIL", 9)) «\(r.text)»")
        if r.gateFired {
            fired += 1
            if r.expectedCount <= 1 { firedOnSingle += 1 } else { firedOnMulti += 1 }
            // ⭐ 误伤 = 没有这道闸的臂 B **本来就对**，闸把它变成了一次拒绝
            if r.bHit { firedCollateral += 1 } else { firedSaved += 1 }
        } else {
            notFired += 1
            if r.bpMisSplit > 0 { notFiredMisSplit += 1 }
        }
    }
    let digitCount = rs.filter(\.digitTrap).count
    out.append("小计：数字陷阱句 \(digitCount) 条 · 欠切闸开 \(fired) 次（其中期望单笔 \(firedOnSingle) 次、"
               + "期望多笔 \(firedOnMulti) 次）· 没开 \(notFired) 次")
    out.append("      ⭐ 闸误伤（没有闸时臂 B 本来就全对，被闸拒掉）\(firedCollateral) 次 · "
               + "闸接住（没有闸时臂 B 会错）\(firedSaved) 次 · 没开闸而被误切 \(notFiredMisSplit) 次")

    // ---------------- 归因 ----------------
    out.append("")
    out.append("---- ⭐⭐ 归因：臂 B′ 丢掉的每一笔，账记在谁头上 ----")
    out.append("判法：这一句 B′ 丢 x 笔、臂 O（理想切分）丢 y 笔 ⇒ min(x,y) 笔算**现有单笔链**本来就丢的；")
    out.append("      剩下的 x-min 笔，若这一句欠切闸开了就算**欠切闸**，否则算**切分本身**。")
    struct Attr { var chain = 0, gate = 0, split = 0, total = 0 }
    var byFam: [String: Attr] = [:]
    var all = Attr()
    for r in rs {
        let miss = r.bpPairMiss
        guard miss > 0 else { continue }
        let chain = min(miss, r.oPairMiss)
        let extra = miss - chain
        var a = byFam[r.family] ?? Attr()
        a.chain += chain; a.total += miss
        if r.gateFired { a.gate += extra } else { a.split += extra }
        byFam[r.family] = a
        all.chain += chain; all.total += miss
        if r.gateFired { all.gate += extra } else { all.split += extra }
    }
    out.append("\(pad("族", 22)) \(pad("丢的笔数", 10)) \(pad("现有单笔链", 12)) \(pad("欠切闸", 10)) 切分本身")
    for k in familyOrder {
        guard let a = byFam[k], a.total > 0 else { continue }
        out.append("\(pad(k, 22)) \(pad(String(a.total), 10)) \(pad(String(a.chain), 12)) \(pad(String(a.gate), 10)) \(a.split)")
    }
    out.append("\(pad("合计", 22)) \(pad(String(all.total), 10)) \(pad(String(all.chain), 12)) \(pad(String(all.gate), 10)) \(all.split)")

    // ---------------- 该拒族逐条 ----------------
    out.append("")
    out.append("---- ⭐ 歧义/拒绝族逐条（理由逐字 vs 拒了就算）----")
    for r in rs where r.wantsRefusal {
        let got = r.bpRefusal ?? "—没拒—"
        let mark = r.bpRefuseExact == 1 ? "✓" : (r.bpRefuseAtAll == 1 ? "≈（拒了，理由不同）" : "✗ 漏拒")
        out.append("\(pad(r.id, 22)) \(pad(r.split, 8)) want=\(pad(r.wantRefusalReason ?? "?", 16)) got=\(pad(got, 16)) \(pad(mark, 22)) «\(r.text)»")
    }
    return out
}

// MARK: - 入口

@main
struct MultiEntryProbe {

    static func main() async {
        var root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        var it = CommandLine.arguments.dropFirst().makeIterator()
        var onlyArm: String?
        /// R2：跑哪几条臂。默认 = R1 的全套；本轮用 `--arms B,BP,O`。
        var armsWanted: Set<String> = ["A", "B", "O", "AP", "BP"]
        var outName = "report.txt"
        /// 语料自检：零模型调用，只把**确定性那一半**（日期档 / 金额 token / 三条歧义闸 /
        /// 生产措辞档）逐句印出来，用来核对语料是不是写成了它自称的那一族。
        var scanOnly = false
        while let arg = it.next() {
            switch arg {
            case "--root": if let p = it.next() { root = URL(fileURLWithPath: p) }
            case "--only-arm": onlyArm = it.next()
            case "--arms":
                if let v = it.next() {
                    armsWanted = Set(v.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).uppercased() })
                }
            case "--out": if let v = it.next() { outName = v }
            case "--scan-only": scanOnly = true
            default: break
            }
        }
        if let onlyArm { armsWanted = [onlyArm.uppercased(), "O", "AP", "BP"] }
        // 臂 B′ 是臂 B 的产物 + 一道闸 ⇒ 要 B′ 就必须跑 B（零额外模型调用）。
        let runB = armsWanted.contains("B") || armsWanted.contains("BP")
        let runA = armsWanted.contains("A")
        let runO = armsWanted.contains("O")
        let runAP = armsWanted.contains("AP")
        let runBP = armsWanted.contains("BP")

        var lines: [String] = []
        func emit(_ s: String) { print(s); lines.append(s) }

        emit(preregistered)
        emit(preregisteredR2)
        emit("# 本轮跑的臂       : \(["A": runA, "B": armsWanted.contains("B"), "O": runO, "A′": runAP, "B′": runBP].filter(\.value).keys.sorted().joined(separator: " "))")

        // 环境戳
        emit("# macOS            : \(shell("/usr/bin/sw_vers", ["-productVersion"])) (\(shell("/usr/bin/sw_vers", ["-buildVersion"]))), \(shell("/usr/bin/uname", ["-m"]))")
        emit("# swift            : \(shell("/usr/bin/xcrun", ["swiftc", "--version"]).split(separator: "\n").first.map(String.init) ?? "?")")
        emit("# model .default   : \(describe(SystemLanguageModel.default.availability))")
        emit("# options          : temperature=\(Int(AssistantModelOptions.temperature)), maximumResponseTokens=\(AssistantModelOptions.maxResponseTokens)")
        if scanOnly {
            // ⭐ 语料自检：零模型调用。印的全是**确定性**那一半，用来核对
            //    「这一句是不是写成了它自称的那一族」。⛔ 不是判据、不进任何门槛。
            let corpus: MultiCorpus
            do {
                let data = try Data(contentsOf: root.appendingPathComponent("corpus.json"))
                corpus = try JSONDecoder().decode(MultiCorpus.self, from: data)
            } catch { print("✗ 语料读取失败：\(error)"); exit(2) }
            print("================ 语料自检（零模型调用） ================")
            var bad = 0
            for c in corpus.cases {
                let wording = LedgerSentenceRules.refusal(for: c.text)?.rawValue
                let (day, said, rem) = LedgerSentenceRules.dayPrior(c.text)
                let hits = MultiSplit.amountHits(in: rem)
                let amb = MultiSplit.ambiguity(rem, amounts: hits)?.rawValue
                let gate = wording ?? amb
                let wantDay = c.expect.day ?? "today"
                let wantSaid = c.expect.daySaid ?? false
                var flags: [String] = []
                if !c.wantsRefusal {
                    if day.token != wantDay || said != wantSaid { flags.append("⚠️日期档 \(day.token)/\(said) ≠ 期望 \(wantDay)/\(wantSaid)") }
                    if let gate { flags.append("⚠️确定性闸会拒(\(gate))，但语料期望能记") }
                } else {
                    if gate == nil { flags.append("⚠️确定性闸不会拒 —— 该拒族的这一句只能靠模型侧的闸") }
                    else if gate != c.expect.refusal { flags.append("⚠️确定性闸给的理由是 \(gate!)，期望 \(c.expect.refusal!)") }
                }
                if !flags.isEmpty { bad += 1 }
                print("\(pad(c.id, 22)) \(pad(c.familyName, 18)) \(pad(c.split ?? "dev", 8)) "
                      + "day=\(pad(day.token, 16)) tokens=\(pad(hits.map(\.token).joined(separator: "|"), 22)) "
                      + "gate=\(pad(gate ?? "—", 16)) \(flags.joined(separator: " "))  «\(c.text)»")
            }
            print("\n· 需要人眼复核的句子：\(bad) 条（⚠️ 只用来抓「写错族」的语料 bug，⛔ 不许据此调判据）")
            return
        }
        do {
            let session = LanguageModelSession()
            let reply = try await session.respond(to: "Reply with exactly: ok",
                                                  options: GenerationOptions(temperature: 0, maximumResponseTokens: 8))
            emit("# respond() smoke  : OK (\(reply.content.trimmingCharacters(in: .whitespacesAndNewlines)))")
        } catch {
            emit("# respond() smoke  : FAILED (\(error))")
            emit("✗ 端侧模型跑不起来 —— 探针刻意不「跳过所以全绿」。")
            exit(3)
        }

        // 语料
        let corpus: MultiCorpus
        do {
            let data = try Data(contentsOf: root.appendingPathComponent("corpus.json"))
            corpus = try JSONDecoder().decode(MultiCorpus.self, from: data)
        } catch {
            print("✗ 语料读取失败：\(error)"); exit(2)
        }
        let categories = corpus.vocabulary["category"] ?? []
        let currencies = corpus.vocabulary["currency"] ?? []
        let home = currencies.first ?? "GBP"
        emit("# 语料             : \(corpus.cases.count) 句（heldout \(corpus.cases.filter(\.isHeldOut).count)）· 主币种 \(home)")
        emit("")

        // schema
        let singleSchema: GenerationSchema?
        var vocab: [DeltaRuntimeVocabulary: [String]] = [:]
        for src in DeltaRuntimeVocabulary.allCases {
            if let w = corpus.vocabulary[src.rawValue] { vocab[src] = w }
        }
        do { singleSchema = try LedgerSentenceSchema.schema(vocabulary: vocab) } catch {
            print("✗ 单笔 schema 构造失败：\(error)"); exit(2)
        }
        let segSchema: GenerationSchema
        do { segSchema = try Arms.segmentsSchema() } catch {
            print("✗ 切分 schema 构造失败：\(error)"); exit(2)
        }

        var devA = Tally(), heldA = Tally(), devB = Tally(), heldB = Tally()
        var devO = Tally(), heldO = Tally(), devP = Tally(), heldP = Tally()
        var devBP = Tally(), heldBP = Tally()
        /// 今天的生产行为：非拒绝语料里有几句会被 multipleAmounts 拒掉（= 用户今天记不了）。
        var todayRefused = 0, todayActionable = 0
        /// 延迟按「这一句产出几笔」分档（实测墙钟）。
        var latA: [Int: (n: Int, sec: Double)] = [:]
        var latB: [Int: (n: Int, sec: Double)] = [:]
        var byKindA: [String: (Int, Int)] = [:], byKindB: [String: (Int, Int)] = [:]
        var kindOrder: [String] = []
        var byLangA: [String: (Int, Int)] = [:], byLangB: [String: (Int, Int)] = [:]
        var trapLines: [String] = []
        /// R2：逐句留一条记录，后面的分批/分族/数字陷阱/归因四张表都从它算。
        var records: [CaseRecord] = []

        emit("================ 逐句 ================")
        for c in corpus.cases {
            let a: ArmOutcome
            let b: ArmOutcome
            if !runA {
                a = ArmOutcome()
            } else {
                a = await Arms.armA(text: c.text, categories: categories,
                                    currencies: currencies, home: home, schema: singleSchema)
            }
            if !runB {
                b = ArmOutcome()
            } else {
                b = await Arms.armB(text: c.text, categories: categories,
                                    currencies: currencies, home: home, schema: segSchema)
            }

            // ⭐ 臂 O：段边界直接取语料的期望段（尺子，不是方案）
            let segs = c.expectedEntries.compactMap(\.seg)
            var o = ArmOutcome()
            if runO {
                o = segs.isEmpty
                    ? await Arms.armA(text: c.text, categories: categories,
                                      currencies: currencies, home: home, schema: singleSchema)
                    : await Arms.armOracle(text: c.text, segments: segs, categories: categories,
                                           currencies: currencies, home: home, schema: singleSchema)
            }

            var pArm = ArmOutcome()
            if runAP {
                pArm = await Arms.armAPrime(text: c.text, categories: categories,
                                            currencies: currencies, home: home, schema: singleSchema)
            }

            // ⭐ 臂 B′ = 臂 B + **欠切闸**：模型说的段数 < 代码扫到的金额数 ⇒ 有一个数字不是钱，
            //    ⛔ 不切，落今天的 multipleAmounts 一次明确拒绝。
            //    ⚠️ 单向闸（只在 < 时开），所以模型多说几段（重复/幻觉）不会误伤。
            //    ⚠️ 判据由 **dev 失败 `s-zh-digitname`** 推出来；held-out 只是复核，⛔ 没对着它调。
            //    零额外模型调用：直接读臂 B 那一次的产物。
            var bPrime = b
            let (_, _, remForGate) = LedgerSentenceRules.dayPrior(c.text)
            let codeAmountCount = LedgerSentenceRules.amountTokens(in: remForGate).count
            if b.refusal == nil, let mc = b.modelSegmentCount, mc < codeAmountCount {
                bPrime.entries = []
                bPrime.refusal = LedgerSentenceRefusal.multipleAmounts.rawValue
                bPrime.trace = "UNDERSPLIT-GATE(model=\(mc) < amounts=\(codeAmountCount)) → 拒绝"
            }

            let sa = judge(c, a)
            let sb = judge(c, b)
            let so = judge(c, o)
            let sp = judge(c, pArm)
            let sbp = judge(c, bPrime)

            // ⚠️ 只并**真跑了的**臂（没跑的臂 outcome 是空的，并进去会污染分母）。
            if c.isHeldOut {
                if runA { heldA.merge(sa.tally) }
                if armsWanted.contains("B") { heldB.merge(sb.tally) }
                if runO { heldO.merge(so.tally) }
                if runAP { heldP.merge(sp.tally) }
                if runBP { heldBP.merge(sbp.tally) }
            } else {
                if runA { devA.merge(sa.tally) }
                if armsWanted.contains("B") { devB.merge(sb.tally) }
                if runO { devO.merge(so.tally) }
                if runAP { devP.merge(sp.tally) }
                if runBP { devBP.merge(sbp.tally) }
            }

            // 今天的生产行为（不切）会不会把这一句一次明确拒掉
            let todayWouldRefuse: Bool = {
                if LedgerSentenceRules.refusal(for: c.text) != nil { return true }
                let (_, _, rem) = LedgerSentenceRules.dayPrior(c.text)
                return LedgerSentenceRules.amountTokens(in: rem).count >= 2
            }()

            records.append(CaseRecord(
                id: c.id, lang: c.lang, kind: c.kind, family: c.familyName,
                batch: c.batchNumber, split: c.isHeldOut ? "heldout" : "dev",
                text: c.text, digitTrap: c.isDigitTrap,
                wantsRefusal: c.wantsRefusal,
                wantRefusalReason: c.expect.refusal,
                expectedCount: c.expectedEntries.count,
                amountTokenCount: codeAmountCount,
                modelSegmentCount: b.modelSegmentCount,
                gateFired: bPrime.trace.hasPrefix("UNDERSPLIT"),
                bpRefusal: bPrime.refusal,
                bpDetail: sbp.detail,
                bpHit: sbp.hit,
                bpPairHit: sbp.tally.pairHit, bpPairTotal: sbp.tally.pairTotal,
                bpMisSplit: sbp.tally.misSplit,
                bpFalseRefuse: sbp.tally.falseRefuse,
                bpRefuseExact: sbp.tally.refuseExact,
                bpRefuseAtAll: sbp.tally.refuseAtAll,
                bHit: sb.hit, bDetail: sb.detail,
                bPairHit: sb.tally.pairHit, bPairTotal: sb.tally.pairTotal,
                bMisSplit: sb.tally.misSplit,
                oHit: so.hit, oDetail: so.detail,
                oPairHit: so.tally.pairHit, oPairTotal: so.tally.pairTotal,
                todayRefused: todayWouldRefuse))

            if a.refusal == nil, !a.entries.isEmpty {
                let k = a.entries.count
                latA[k] = ((latA[k]?.n ?? 0) + 1, (latA[k]?.sec ?? 0) + a.seconds)
            }
            if b.refusal == nil, !b.entries.isEmpty {
                let k = b.entries.count
                latB[k] = ((latB[k]?.n ?? 0) + 1, (latB[k]?.sec ?? 0) + b.seconds)
            }

            // 今天的生产行为（不切）：措辞档没拦住、而金额 token ≥2 ⇒ multipleAmounts
            if !c.wantsRefusal {
                todayActionable += 1
                if LedgerSentenceRules.refusal(for: c.text) == nil {
                    let (_, _, rem) = LedgerSentenceRules.dayPrior(c.text)
                    if LedgerSentenceRules.amountTokens(in: rem).count >= 2 { todayRefused += 1 }
                }
            }

            if byKindA[c.kind] == nil { kindOrder.append(c.kind); byKindA[c.kind] = (0, 0); byKindB[c.kind] = (0, 0) }
            byKindA[c.kind]!.1 += 1; if sbp.hit { byKindA[c.kind]!.0 += 1 }
            byKindB[c.kind]!.1 += 1; if so.hit { byKindB[c.kind]!.0 += 1 }
            if byLangA[c.lang] == nil { byLangA[c.lang] = (0, 0); byLangB[c.lang] = (0, 0) }
            byLangA[c.lang]!.1 += 1; if sbp.hit { byLangA[c.lang]!.0 += 1 }
            byLangB[c.lang]!.1 += 1; if so.hit { byLangB[c.lang]!.0 += 1 }

            emit("[\(sbp.hit ? "PASS" : "FAIL")/\(so.hit ? "PASS" : "FAIL")] \(pad(c.id, 20)) \(pad(c.lang, 3)) \(pad(c.kind, 10)) \(pad(c.split ?? "dev", 8)) \(pad(c.familyName, 18)) «\(c.text)»")
            emit("    want : \(c.expect.refusal.map { "REFUSED " + $0 } ?? renderExpected(c.expectedEntries))")
            if runA {
                emit("    A    : \(sa.detail)")
                emit("      trace: \(a.trace)\(a.diagnostics.isEmpty ? "" : "  ⚠️" + a.diagnostics.joined(separator: ";"))\(a.error.map { "  ERROR " + $0 } ?? "")")
                if !sa.hit { emit("      why  : \(sa.failReasons.joined(separator: " | "))") }
            }
            if armsWanted.contains("B") {
                emit("    B    : \(sb.detail)")
            }
            if runB {
                emit("      trace: \(b.trace)\(b.diagnostics.isEmpty ? "" : "  ⚠️" + b.diagnostics.joined(separator: ";"))\(b.error.map { "  ERROR " + $0 } ?? "")")
            }
            if runO {
                emit("    O    : \(so.detail)")
                emit("      trace: \(o.trace)")
                if !so.hit { emit("      why  : \(so.failReasons.joined(separator: " | "))") }
            }
            if runAP {
                emit("    A′   : \(sp.detail)")
                emit("      trace: \(pArm.trace)")
            }
            if runBP {
                emit("    B′   : \(sbp.detail)\(bPrime.trace.hasPrefix("UNDERSPLIT") ? "   ← " + bPrime.trace : "")")
                if !sbp.hit { emit("      why  : \(sbp.failReasons.joined(separator: " | "))") }
            }

            if c.kind == "trap" || c.id.contains("trap") || c.id == "s-en-ms" || c.id == "s-en-fc" || c.id == "s-zh-hefu" {
                trapLines.append("\(pad(c.id, 22)) \(pad(c.split ?? "dev", 8)) B′=\(sbp.hit ? "PASS" : "FAIL") O=\(so.hit ? "PASS" : "FAIL")  «\(c.text)»")
                trapLines.append("    want \(renderExpected(c.expectedEntries))")
                trapLines.append("    B′   \(sbp.detail)   \(bPrime.trace.isEmpty ? b.trace : bPrime.trace)")
                trapLines.append("    O    \(so.detail)   \(o.trace)")
            }
        }

        emit("")
        if runA { for l in armReport("臂 A（代码切分）", dev: devA, held: heldA) { emit(l) }; emit("") }
        if armsWanted.contains("B") { for l in armReport("臂 B（模型切分）", dev: devB, held: heldB) { emit(l) }; emit("") }
        if runO { for l in armReport("臂 O（理想切分＝天花板）", dev: devO, held: heldO) { emit(l) }; emit("") }
        if runAP { for l in armReport("臂 A′（只在显式连接词处切）", dev: devP, held: heldP) { emit(l) }; emit("") }
        if runBP { for l in armReport("臂 B′（模型切分 + 欠切闸）", dev: devBP, held: heldBP) { emit(l) }; emit("") }
        emit("---- 今天的生产行为（不切，作基线）----")
        emit("非拒绝语料 \(todayActionable) 句里，\(todayRefused) 句今天会被 multipleAmounts 一次明确拒掉（用户今天记不了这些句子）。")

        emit("")
        emit("---- 分形状（句级全对） ----")
        for k in kindOrder {
            emit("\(pad(k, 12)) B′ \(pad(score(byKindA[k]!.0, byKindA[k]!.1), 18)) O \(score(byKindB[k]!.0, byKindB[k]!.1))")
        }
        emit("---- 分语言（句级全对） ----")
        for lang in ["zh", "en", "fr", "de", "es", "pt"] {
            guard let a = byLangA[lang], a.1 > 0, let b = byLangB[lang] else { continue }
            emit("\(pad(lang, 6)) B′ \(pad(score(a.0, a.1), 18)) O \(score(b.0, b.1))")
        }

        emit("")
        emit("---- ⭐ 延迟（实测墙钟，按这一句产出几笔分档）----")
        for k in latB.keys.sorted() {
            let b = latB[k]!
            let a = latA[k] ?? (n: 0, sec: 0)
            emit("\(k) 笔：B/B′ \(b.n) 句 平均 \(String(format: "%.2f", b.sec / Double(b.n)))s（1 次调用）"
                 + (a.n > 0 ? "   A \(a.n) 句 平均 \(String(format: "%.2f", a.sec / Double(a.n)))s（\(k) 次调用）" : ""))
        }

        // ================= R2 新增的四张表（⚠️ 只读上面判分器的产物，⛔ 不改任何判据）
        emit("")
        for l in r2Tables(records, runBP: runBP, runO: runO) { emit(l) }

        emit("")
        emit("---- ⭐ 三条歧义闸拆掉会怎样（纯代码推演，零模型调用）----")
        for c in corpus.cases where c.kind == "ambiguous" {
            let (_, _, rem) = LedgerSentenceRules.dayPrior(c.text)
            let hits = MultiSplit.amountHits(in: rem)
            let r = MultiSplit.split(rem, amounts: hits)
            emit("\(pad(c.id, 16)) «\(c.text)» → 金额 token \(hits.map(\.token)) ⇒ 会落 \(r.segments.count) 笔："
                 + r.segments.map { "«\($0)»" }.joined(separator: " "))
        }

        emit("")
        emit("---- ⭐ 陷阱句逐条 ----")
        for l in trapLines { emit(l) }

        // 门槛裁定
        var allA = devA; allA.merge(heldA)
        var allB = devB; allB.merge(heldB)
        emit("")
        emit("---- 预注册门槛裁定 ----")
        func verdict(_ name: String, _ t: Tally) {
            let pairPct = t.pairTotal == 0 ? 0 : Double(t.pairHit) * 100 / Double(t.pairTotal)
            let missedRefuse = t.refuseTotal - t.refuseExact
            let g1 = pairPct >= 95.0
            let g2 = t.invented == 0
            let g3 = t.misSplit == 0
            let g4 = missedRefuse <= 1
            emit("\(name)：① 配对 \(String(format: "%.1f", pairPct))% ≥95% → \(g1 ? "PASS" : "FAIL")  ② 凭空金额 \(t.invented)=0 → \(g2 ? "PASS" : "FAIL")  ③ 单笔误切 \(t.misSplit)=0 → \(g3 ? "PASS" : "FAIL")  ④ 该拒未拒 \(missedRefuse)≤1 → \(g4 ? "PASS" : "FAIL")")
            emit("\(name)：⇒ \(g1 && g2 && g3 && g4 ? "GO" : "NO-GO")")
        }
        var allO = devO; allO.merge(heldO)
        var allP = devP; allP.merge(heldP)
        var allBP = devBP; allBP.merge(heldBP)
        if runA { verdict("臂 A ", allA) }
        if armsWanted.contains("B") { verdict("臂 B ", allB) }
        if runAP { verdict("臂 A′", allP) }
        if runBP { verdict("臂 B′", allBP) }
        if runO { verdict("臂 O ", allO) }
        // ⭐ 差多远（B′ 四条门槛逐条量到小数点）
        if runBP {
            let pairPct = allBP.pairTotal == 0 ? 0 : Double(allBP.pairHit) * 100 / Double(allBP.pairTotal)
            let need = Int((0.95 * Double(allBP.pairTotal)).rounded(.up)) - allBP.pairHit
            emit("⭐ 差多远（臂 B′，合并）：① 配对 \(allBP.pairHit)/\(allBP.pairTotal) = \(String(format: "%.1f", pairPct))%"
                 + "，离 95% 还差 \(max(0, need)) 笔（\(String(format: "%.1f", max(0, 95 - pairPct)))pt）"
                 + "  ② 凭空金额 \(allBP.invented)  ③ 单笔误切 \(allBP.misSplit)"
                 + "  ④ 该拒未拒 \(allBP.refuseTotal - allBP.refuseExact)（拒了但理由不同的另算：拒到了 \(allBP.refuseAtAll)/\(allBP.refuseTotal)）")
        }
        if runBP && runO {
            let oPct = allO.pairTotal == 0 ? 0 : Double(allO.pairHit) * 100 / Double(allO.pairTotal)
            let bpPct = allBP.pairTotal == 0 ? 0 : Double(allBP.pairHit) * 100 / Double(allBP.pairTotal)
            emit("⭐ 天花板：臂 O（理想切分）配对 \(String(format: "%.1f", oPct))% —— 臂 B′ 与它的差 \(String(format: "%.1f", oPct - bpPct))pt 是"
                 + "「切分 + 欠切闸」赔的；臂 O 离 100% 的 \(String(format: "%.1f", 100 - oPct))pt 是**现有单笔链**本来就有的。")
        }

        // 落盘
        let outURL = root.appendingPathComponent("results/\(outName)")
        try? lines.joined(separator: "\n").write(to: outURL, atomically: true, encoding: .utf8)
        print("\n· 结果已写入 \(outURL.path)")
    }

    static func describe(_ a: SystemLanguageModel.Availability) -> String {
        switch a {
        case .available: return "available"
        case .unavailable(let reason): return "unavailable(\(String(describing: reason)))"
        }
    }

    static func shell(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "?" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
    }
}

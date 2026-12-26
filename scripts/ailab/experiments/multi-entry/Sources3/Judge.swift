//
//  Judge.swift —— ⛔ round2 `Sources/Main.swift` 第 10–292 行的**逐字切片**：
//  预注册口径表两段 + 判分器 `judge` + `Tally` + `armReport`，一个字没改。
//  机检见 verify-verbatim.py（切出来再比一次，对不上当场红）。
//
import Foundation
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

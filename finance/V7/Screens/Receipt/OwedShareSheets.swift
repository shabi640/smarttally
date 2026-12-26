//
//  OwedShareSheets.swift
//  finance · v7 第三轮 · 单元 S3 —— 别人付的那一面的两层：谁付的（稿图 116 / 120）· 一共多少、几个人（117 / 118 / 121）
//
//  UI-SPEC §3.20；screens.html `'116-who-paid'` `'117-aa-split'` `'118-aa-split-diff'` `'120-entry-who-paid'` `'121-entry-aa-split'`；
//  英文 i18n-en-6.js。两层各有两个场合，样子一样、单子上印的不一样：
//  · 还没记上（进店页 115 / 97 上点 PAID、AA、MINE）：单子印「会变成什么」，按了只改页上的草稿；
//  · 已经记上（小票页 119 上点 PAID、AA、AMOUNT）：单子印「已经记上的东西怎么变」，按了走 `IOUEngine.changePayer / changeSplit`。
//  两层都是本页弹层（`STSheetHost` 套 `STBottomSheet`，同 24 开新店的额度层）：`STSheet` 枚举归总控，这里不加档。
//  字全部由模型（`WhoPaidSheetModel` / `OwedSplitSheetModel`，纯数据）拼，视图只管画；单测直接测模型。
//  F7-31：指对方一律写名字、不用代词（稿图的「你欠他」「他欠你」「换到他名下」这里写成名字 / 「那人」）。
//

import SwiftUI
import SwiftData

// MARK: - 谁付的（116 / 120）

struct WhoPaidSheetModel: Equatable {

    enum Stage: Equatable { case draft, logged }

    struct Person: Equatable {
        /// `p:<名字>` / `me` / `new`。
        let id: String
        let name: String
        let sub: String
        let icon: String
        /// 欠条都结清了的那几位（F9-65，排在挂着欠条的人后面）。
        var allSettled = false
    }

    static let meID = "me"
    static let newID = "new"
    static func personID(_ name: String) -> String { "p:" + BankKit.personKey(name) }

    let stage: Stage
    /// 现在付钱的人（草稿上写的 / 欠条上的）；空 = 还没写（18 上刚切成「别人付的」）。
    let payer: String
    let mine: Double
    let currency: String
    /// 写了一共的：几个人（含我）；nil = 只知道我的那份。
    let people: Int?
    /// 一共（写了才有）。
    let total: Double?
    /// 店的规范名（单子上「吃饭铺」那一行）；还没选店 = nil。
    let shop: String?
    let powerOn: Bool
    /// 小票那天「11.22」（记上之后的单子用）。
    let day: String
    /// 欠条已经还了多少（记上之后；0 = 没还过）。
    let repaid: Double
    /// 欠条里出现过的人（不含现在这位），各带一行小字：先是还挂着欠条的，再是都结清了的（S5 · F9-65）。
    let known: [Person]
    /// 欠条已经还清了（记上之后；新稿 139 → 141 同样换不了人）。
    var settled: Bool = false

    var hasPayer: Bool { !payer.isEmpty }
    /// 记上之后、欠条还过钱：换不了人（稿图 120 / 新稿 141）—— 一列人里现在这位亮着、橙边纸条说先去欠条上撤销那次还款，钮「去那张欠条」。
    var blocked: Bool { stage == .logged && repaid > 0 }
    /// 写了一共、还没记上（97 上点 PAID，新稿 142）：单子用「会记」的口气。
    private var draftWithTotal: Bool { stage == .draft && people != nil }

    func money(_ v: Double) -> String { STMoney.compact(v, currency) }
    /// 「 £24」；页上还没金额（`mine == 0`）= 空（整句不印数）。
    private var m: String { mine > 0 ? " " + money(mine) : "" }

    // —— 标题 ——

    func title(_ lang: String) -> String { L("谁付的？", "Who paid?", lang) }

    func sub(_ lang: String) -> String {
        guard hasPayer else {
            return L("还没写是谁 · 选了人，欠条记在那人名下", "No one yet · pick someone and the IOU goes under their name", lang)
        }
        switch stage {
        case .draft:
            return L("现在：\(payer)付的 · 你欠\(payer)\(m) · 换了人，欠条跟着换到那个人名下",
                     "Now: \(payer) paid · you owe \(payer)\(m) · change the person and the IOU moves to them", lang)
        case .logged:
            guard repaid > 0 else {
                return L("已经记上了：\(payer)付的 · 你欠\(payer)\(m) · 这张欠条还没还过",
                         "Logged: \(payer) paid · you owe \(payer)\(m) · nothing repaid yet", lang)
            }
            // 新稿 141：「已经记上了：小李付的 · 这张欠条还了 £10 · 还剩 £14」（还清了的：「… · 这张欠条还清了」）。
            if settled {
                return L("已经记上了：\(payer)付的 · 这张欠条还清了", "Logged: \(payer) paid · IOU settled", lang)
            }
            let left = money(max(0, mine - repaid))
            return L("已经记上了：\(payer)付的 · 这张欠条还了 \(money(repaid)) · 还剩 \(left)",
                     "Logged: \(payer) paid · repaid \(money(repaid)) · \(left) left", lang)
        }
    }

    /// 新稿 141：还过钱换不了人时那张橙边纸条；能换 = nil。
    func blockNote(_ lang: String) -> (small: String, text: String, bold: [String])? {
        guard blocked else { return nil }
        let r = money(repaid)
        return (L("CHECK · 这张欠条还过钱了", "CHECK · THIS IOU HAS A REPAYMENT", lang),
                L("已经还给\(payer) \(r)。要换付钱的人，先去欠条上撤销那次还款，再回来换。",
                  "Already repaid to \(payer): \(r). To change the payer, first undo that repayment on the IOU, then come back.", lang),
                [r, L("撤销那次还款", "undo that repayment", lang)])
    }

    // —— 一列人：现在这位 · 欠条里出现过的 · 我 · 别人 ——

    func persons(_ lang: String) -> [Person] {
        var out: [Person] = []
        if hasPayer {
            out.append(Person(id: Self.personID(payer), name: payer, sub: currentSub(lang), icon: "people"))
        }
        let others = known.filter { $0.id != Self.personID(payer) }
        if blocked {
            // 141 换不了人（欠条还过钱）：照稿图只列三位 —— 现在这位 + 名单最前面的两位（次序同 120），结清的人、「我」「别人」都不列
            //（RULINGS F10-73）；名单不足两位就有几位列几位。能换人的 116 / 120 / 142 照旧整列。
            return out + others.filter { !$0.allSettled }.prefix(2)
        }
        out += others
        out.append(Person(id: Self.meID, name: L("我", "Me", lang), sub: meSub(lang), icon: "wallet"))
        out.append(Person(id: Self.newID, name: L("别人", "Someone else", lang), sub: L("写一个新名字", "type a new name", lang), icon: "plus"))
        return out
    }

    /// 现在这位那一行的小字：草稿上写的 / 欠条挂在那人名下（还过钱的再接「 · 还了 £10」/「 · 还清了」，新稿 141）。
    func currentSub(_ lang: String) -> String {
        guard stage == .logged else { return L("现在这位 · 草稿上写的", "current · from the draft", lang) }
        let base = L("现在这位 · 欠条挂在\(payer)名下", "current · the IOU is under \(payer)'s name", lang)
        guard repaid > 0 else { return base }
        if settled { return L("现在这位 · 欠条挂在\(payer)名下 · 还清了", "current · IOU under \(payer)'s name · settled", lang) }
        return L("现在这位 · 欠条挂在\(payer)名下 · 还了 \(money(repaid))", "current · IOU under \(payer)'s name · repaid \(money(repaid))", lang)
    }

    func meSub(_ lang: String) -> String {
        if let people {
            let n = people - 1
            switch stage {
            case .draft:
                // 新稿 142：「我付的 · 变成我付的 AA，另外三份是别人欠我」。
                return L("我付的 · 变成我付的 AA，另外\(ReceiptCopy.numeralZH(n))份是别人欠我",
                         "I paid · becomes my split; the other \(ReceiptCopy.numeralEN(n)) owe me", lang)
            case .logged:
                return L("我付的 · 欠条删掉，另外\(ReceiptCopy.numeralZH(n))份变成别人欠我",
                         "I paid · the IOU goes; the other \(ReceiptCopy.numeralEN(n)) owe me", lang)
            }
        }
        switch stage {
        case .draft:
            return L("我付的 · 就是一张普通的小票\(m)，不记欠条", "I paid · then it's a plain\(m) receipt, no IOU", lang)
        case .logged:
            return L("我付的 · 欠条删掉，就是一张普通的小票\(m)", "I paid · the IOU goes; it's a plain\(m) receipt", lang)
        }
    }

    // —— 选了谁 ——

    /// 选中的那一行 + 新名字 → 换成谁；nil = 没变 / 名字还空着。
    func choice(selected: String, newName: String) -> OwedSharePayer? {
        if selected == Self.meID { return .me }
        let name: String
        if selected == Self.newID {
            name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let hit = known.first(where: { $0.id == selected }) {
            name = hit.name
        } else {
            return nil
        }
        guard !name.isEmpty, BankKit.personKey(name) != BankKit.personKey(payer) || !hasPayer else { return nil }
        return .other(name)
    }

    /// 单子：会变成什么（116）/ 已经记上的东西怎么变（120）。
    func slip(selected: String, newName: String, lang: String) -> [(String, String)] {
        let iou = draftWithTotal ? L("欠条会记", "IOU will be", lang) : L("欠条", "IOU", lang)
        let now = hasPayer ? L("我欠\(payer)\(m)", "I owe \(payer)\(m)", lang) : L("还没记", "none yet", lang)
        if blocked { return [] }   // 新稿 141：不印单子，只有那张橙边纸条（`blockNote`）
        var first: String
        switch choice(selected: selected, newName: newName) {
        case .other(let name)?:
            let to = L("我欠\(name)\(m)", "I owe \(name)\(m)", lang)
            first = hasPayer ? "\(now) → **\(to)**" : to
        case .me?:
            if let people, let total {
                let n = people - 1
                let owed = money(max(0, total - mine))
                let to = L("别人欠我 \(n) 张 \(owed)", n == 1 ? "1 IOU owed to me, \(owed)" : "\(n) IOUs owed to me, \(owed)", lang)
                first = stage == .logged ? L("\(now) → 删掉 · \(to)", "\(now) → removed · \(to)", lang) : "\(now) → \(to)"
            } else {
                first = stage == .logged ? L("\(now) → 删掉", "\(now) → removed", lang) : L("\(now) → 不记欠条", "\(now) → no IOU", lang)
            }
        case nil:
            first = hasPayer ? L("\(now) · 不变", "\(now) · unchanged", lang) : now
        }
        var lines = [(iou, first)]
        let shopLabel = shop.map { ReceiptCopy.shopLabel(canonical: $0, lang: lang) }
        switch stage {
        case .draft where draftWithTotal:
            // 新稿 142（97 上点 PAID）：「吃饭铺会记 | £24 · 不变」「还没记上 | 按了页面上的『记上』才算」。
            guard mine > 0 else { break }
            if let shop {
                lines.append((L("\(ReceiptCopy.shopLabel(canonical: shop, lang: lang))会记", "\(ReceiptCopy.shopName(canonical: shop, lang: lang)) will get", lang),
                              L("\(money(mine)) · 不变", "\(money(mine)) · unchanged", lang)))
            }
            lines.append((L("还没记上", "Not logged yet", lang), L("按了页面上的「记上」才算", "counts once you tap Log on the page", lang)))
        case .draft:
            guard mine > 0 else { break }
            if let shopLabel { lines.append((shopLabel, L("\(money(mine)) · 不变", "\(money(mine)) · unchanged", lang))) }
            if powerOn { lines.append((L("电力", "Power", lang), L("扣\(m) · 不变", "takes\(m) · unchanged", lang))) }
        case .logged:
            // 稿图 120：「吃饭铺 · 账本 11.22 · 电力」；英文稿是 "Food · ledger 11.22 · power"（店名不带 shop）。
            let shopWord = shop.map { ReceiptCopy.zh(lang) ? ReceiptCopy.shopLabel(canonical: $0, lang: lang) : ReceiptCopy.shopName(canonical: $0, lang: lang) }
            var k = [shopWord ?? L("店里那张", "The receipt", lang), L("账本 \(day)", "ledger \(day)", lang)]
            if powerOn { k.append(L("电力", "power", lang)) }
            lines.append((k.joined(separator: " · "), L("都不变", "unchanged", lang)))
            lines.append((L("回执", "History", lang), L("多一条「换了谁付的」· 能撤销", "new entry \"payer changed\" · can be undone", lang)))
        }
        return lines
    }

    /// 右边那颗钮：「小王付的」/「我付的」；没变 / 名字空 = 暗着；还过钱 =「去那张欠条」（新稿 141，按了去 96）。
    func confirm(selected: String, newName: String, lang: String) -> (title: String, enabled: Bool) {
        if blocked { return (L("去那张欠条", "Open the IOU", lang), true) }
        switch choice(selected: selected, newName: newName) {
        case .me?: return (L("我付的", "I paid", lang), !blocked)
        case .other(let name)?: return (L("\(name)付的", "\(name) paid", lang), !blocked)
        case nil:
            if selected == Self.newID { return (L("先写名字", "Type a name first", lang), false) }
            return (hasPayer ? L("\(payer)付的", "\(payer) paid", lang) : L("先选一个人", "Pick someone first", lang), false)
        }
    }

    // —— 从库里取：欠条里出现过的人 ——

    /// 欠条里出现过的人（借出 / 借入 / AA，不含报销），名字按现有的归一写法只出现一次（`IOUEngine.people`）。
    /// 先列现在还挂着欠条的人，按最早那张欠条的先后；每人一行小字：
    /// 「你已经欠小王 1 张 £300 · 逐张算，不合并」/「阿明欠你 1 张 £24 · 两边不相抵」；两个方向都有的两段都写。
    /// 再列欠条都结清了的人（第三轮 S5 · RULINGS F9-65），同样按最早那张欠条的先后，小字「以前有过欠条 · 都结清了」。
    /// `excluding` = 正在改的那张欠条（记上之后它自己不算进「已经欠」里；只挂着这一张的人照旧不列 —— 他就是现在这位）。
    /// 不同币种不相加，各写各的。
    @MainActor
    static func knownPeople(excluding debtID: UUID? = nil, context: ModelContext, lang: String) -> [Person] {
        let open = (IOUEngine.iOwe(context: context) + IOUEngine.owedToMe(context: context)).filter { $0.kind != .claim }
        let rows = open.filter { $0.iouID != debtID }
        let openKeys = Set(open.map { BankKit.personKey($0.who) })
        var out: [Person] = []
        var settled: [Person] = []
        for name in IOUEngine.people(context: context) {
            let key = BankKit.personKey(name)
            let mineRows = rows.filter { BankKit.personKey($0.who) == key }
            guard !mineRows.isEmpty else {
                if !openKeys.contains(key) {
                    settled.append(Person(id: personID(name), name: name,
                                          sub: L("以前有过欠条 · 都结清了", "had IOUs before · all settled", lang), icon: "people",
                                          allSettled: true))
                }
                continue
            }
            let owe = mineRows.filter { $0.direction == .iOwe }
            let owed = mineRows.filter { $0.direction == .owedToMe }
            var parts: [String] = []
            if !owe.isEmpty {
                parts.append(L(owed.isEmpty ? "你已经欠\(name) \(owe.count) 张 \(sums(owe))" : "你欠\(name) \(owe.count) 张 \(sums(owe))",
                               owed.isEmpty ? "you already owe \(name) \(ious(owe.count)) of \(sums(owe))"
                                            : "you owe \(name) \(ious(owe.count)) of \(sums(owe))", lang))
            }
            if !owed.isEmpty {
                parts.append(L("\(name)欠你 \(owed.count) 张 \(sums(owed))", "\(name) owes you \(ious(owed.count)) of \(sums(owed))", lang))
            }
            parts.append(owed.isEmpty ? L("逐张算，不合并", "kept separate", lang) : L("两边不相抵", "no netting", lang))
            out.append(Person(id: personID(name), name: name, sub: parts.joined(separator: " · "), icon: "people"))
        }
        return out + settled
    }

    private static func ious(_ n: Int) -> String { n == 1 ? "1 IOU" : "\(n) IOUs" }

    /// 一个方向上还剩多少：同币种在最小单位上求和，不同币种用「+」并排（不相加）。
    private static func sums(_ rows: [IOURow]) -> String {
        var order: [String] = []
        var byCode: [String: [Double]] = [:]
        for r in rows {
            if byCode[r.currency] == nil { order.append(r.currency) }
            byCode[r.currency, default: []].append(r.amount)
        }
        return order.map { STMoney.compact(BankKit.sum(byCode[$0] ?? [], $0), $0) }.joined(separator: " + ")
    }
}

struct WhoPaidSheet: View {
    let model: WhoPaidSheetModel
    /// 一开始选中哪一行（稿图屏：小王）；nil = 现在这位。
    var preselect: String? = nil
    let onCancel: () -> Void
    /// 按了右边那颗钮：办成 = nil；没办成 = 给用户看的一句。
    let onConfirm: (OwedSharePayer) -> String?
    /// 还过钱换不了人时右边那颗「去那张欠条」（新稿 141 → 96）；nil = 没有这条路（还没记上的那两层用不到）。
    var onOpenIOU: (() -> Void)? = nil

    @Environment(\.stEnglish) private var en
    @State private var selected: String?
    @State private var newName = ""
    @State private var failed: String?

    var body: some View {
        let lang = AppLanguage.current
        let persons = model.persons(lang)
        let current = model.hasPayer ? WhoPaidSheetModel.personID(model.payer) : ""
        // 还过钱的：现在这位亮着、点别人不换（新稿 141）。
        let pick = model.blocked ? current : (selected ?? preselect ?? current)
        let confirm = model.confirm(selected: pick, newName: newName, lang: lang)
        STBottomSheet(title: model.title(lang), sub: model.sub(lang)) {
            if let failed { STNote(failed, color: ST.Color.orange) }
            STShopPicker(items: persons.map { STShopPickItem(icon: $0.icon, name: $0.name, sub: $0.sub, id: $0.id) },
                         selected: pick) { item in
                guard !model.blocked else { return }
                selected = item.id
                failed = nil
            }
            if pick == WhoPaidSheetModel.newID {
                STFields(tight: true) {
                    ReceiptTextField(k: "NAME", text: $newName, placeholder: L("谁付的", "who paid"), tight: true, autoFocus: true)
                }
            }
            if let note = model.blockNote(lang) {
                OwedWarnNote(small: note.small, text: note.text, bold: note.bold)
            } else {
                STReceipt(lines: model.slip(selected: pick, newName: newName, lang: lang))
            }
        } buttons: {
            STButton(ReceiptCopy.cancel, style: .paper, small: true, expand: true, action: onCancel)
            if model.blocked {
                STButton(confirm.title, style: .lime, small: true, expand: true) { onOpenIOU?() }
            } else {
                STButton(confirm.title, icon: confirm.enabled ? "check" : nil, style: confirm.enabled ? .lime : .dim, small: true, expand: true) {
                    guard confirm.enabled, let choice = model.choice(selected: pick, newName: newName) else { return }
                    failed = onConfirm(choice)
                }
            }
        }
    }
}

// MARK: - 改「我的那份」时单子上那几行（121 记上之后、60 改金额共用；第三轮 S5 · RULINGS F9-64）

/// 别人付的小票改我的那份 = 店里那张和欠条一起改成同一个数；单子照 121 的句式印出两样怎么变，最后一行说欠条还过钱的那一头。
/// 金额一律 `STMoney.compact`（单子上的写法），`**…**` 夹的是稿图 121 加粗的那一段（`STReceiptKV` 认）。
enum OwedAmountSlip {

    private static func money(_ v: Double, _ c: String) -> String { STMoney.compact(v, c) }

    /// 「吃饭铺这张 | £24 → **£23** · 账本 11.22 那格、电力跟着变」；没变「£24 · 不变」（121 的第二行）。
    static func receiptLine(shop: String?, from: Double, to: Double, currency c: String, day: String, powerOn: Bool,
                            lang: String) -> (String, String) {
        let k = shop.map { L("\(ReceiptCopy.shopLabel(canonical: $0, lang: lang))这张", "The \(ReceiptCopy.shopName(canonical: $0, lang: lang)) receipt", lang) }
            ?? L("店里这张", "The receipt", lang)
        let s = money(from, c)
        guard BankKit.minor(from, c) != BankKit.minor(to, c) else { return (k, L("\(s) · 不变", "\(s) · unchanged", lang)) }
        let follows = powerOn ? L("账本 \(day) 那格、电力跟着变", "ledger \(day) & power too", lang)
                              : L("账本 \(day) 那格跟着变", "ledger \(day) follows", lang)
        return (k, "\(s) → **\(money(to, c))** · \(follows)")
    }

    /// 「欠条 | 我欠小李 £24 → **£23**」；没变「我欠小李 £24 · 不变」（121 的第三行）。
    static func debtLine(payer: String, from: Double, to: Double, currency c: String, lang: String) -> (String, String) {
        let now = L("我欠\(payer) \(money(from, c))", "I owe \(payer) \(money(from, c))", lang)
        guard BankKit.minor(from, c) != BankKit.minor(to, c) else { return (L("欠条", "IOU", lang), L("\(now) · 不变", "\(now) · unchanged", lang)) }
        return (L("欠条", "IOU", lang), "\(now) → **\(money(to, c))**")
    }

    /// 最后一行。欠条还过钱、钱数又要变的照 `OwedDebtVerdict` 说一句：还剩怎么变 / 改完就还清 / 还清了又改大（多的算还欠着）/
    /// 只盖了结清（照旧：先撤销那次还款）；没还过、或钱数不变 =「章和回执 | 章不动 · 回执里能撤销」。`repaid` = 单子上「已经还过」的那个数。
    /// 比已还的小（`.belowRepaid`）不走这一行：整张单子换成 140 那样（`blockNote` + `nowLine`）。
    static func lastLine(_ verdict: OwedDebtVerdict, repaid: Double, currency c: String, lang: String) -> (String, String) {
        let k = L("欠条还过", "Repaid", lang)
        let r = money(repaid, c)
        switch verdict {
        case .remaining(let before, let after):
            return (k, L("已经还过 \(r) · 还剩 \(money(before, c)) → **\(money(after, c))**",
                         "\(r) already repaid · \(money(before, c)) left → **\(money(after, c))** left", lang))
        case .settles:
            return (k, L("已经还过 \(r) · 改完就还清了", "\(r) already repaid · this settles the IOU", lang))
        case .reopens(let after):
            return (k, L("已经还清 \(r) · 多的 **\(money(after, c))** 算还欠着", "\(r) already repaid · the extra **\(money(after, c))** is owed again", lang))
        case .belowRepaid:
            return (k, L("已经还过 \(r) · 新的数不能比它小", "\(r) already repaid · the new amount can't be lower", lang))
        case .settled:
            return (k, L("已经还过 \(r) · 先撤销那次还款才能改这个数", "\(r) already repaid · undo that repayment before changing this amount", lang))
        case .unchanged, .free:
            return (L("章和回执", "Stamps & history", lang), L("章不动 · 回执里能撤销", "stamps stay · undo in History", lang))
        }
    }

    /// 比已还的还小时那张橙边纸条（新稿 140）：「CHECK · 比已经还的还小 / 欠条已经还了 £10，我的那份不能改得比它小（现在填的是 £8）。
    /// 填 £10 或更多就行，『还剩』跟着变。」英文照 i18n-en-7.js。
    static func blockNote(repaid: Double, typed: Double, currency c: String, lang: String) -> (small: String, text: String, bold: [String]) {
        let r = money(repaid, c)
        let t = money(typed, c)
        return (L("CHECK · 比已经还的还小", "CHECK · LESS THAN ALREADY REPAID", lang),
                L("欠条已经还了 \(r)，我的那份不能改得比它小（现在填的是 \(t)）。填 \(r) 或更多就行，「还剩」跟着变。",
                  "Already repaid: \(r). My share can't go below that (now \(t)). Enter \(r) or more and the amount left follows.", lang),
                [r, t])
    }

    /// 拦住时单子只印的那一行（新稿 140）：「现在记的 | 店里 £24 · 欠条 £24 · 还了 £10 · 都没动」。
    static func nowLine(mine: Double, owed: Double, repaid: Double, currency c: String, lang: String) -> (String, String) {
        (L("现在记的", "Logged now", lang),
         L("店里 \(money(mine, c)) · 欠条 \(money(owed, c)) · 还了 \(money(repaid, c)) · 都没动",
           "Shop \(money(mine, c)) · IOU \(money(owed, c)) · repaid \(money(repaid, c)) · untouched", lang))
    }

    /// 新稿 127 拦住时单子只印的那一行（欠条没还过）：「现在记的 | 店里 £24 · 欠条 我欠小李 £24 · 都没动」（英文照 i18n-en-6：不带人名）。
    static func oweNowLine(payer: String, mine: Double, currency c: String, lang: String) -> (String, String) {
        let m = money(mine, c)
        return (L("现在记的", "Logged now", lang), L("店里 \(m) · 欠条 我欠\(payer) \(m) · 都没动", "Shop \(m) · IOU \(m) · untouched", lang))
    }

    /// 新稿 127：「我的那份自己填」填得比一共还多。`mayClear` = 一共能删空（进店页上补的时候）；
    /// 不能删空的（记上之后 / 已经写了一共的）不说「或者把一共删空不写」—— 那样按不下去（S5-NOTES 记着这半句是我加的变体）。
    static func overTotalNote(mine: Double, total: Double, mayClear: Bool, currency c: String,
                              lang: String) -> (small: String, text: String, bold: [String]) {
        let m = money(mine, c)
        let t = money(total, c)
        let text = mayClear
            ? L("我的那份 \(m) 比一共 \(t) 还多。改一个数，或者把一共删空不写。", "My share \(m) is more than the total \(t). Change one number, or clear the total.", lang)
            : L("我的那份 \(m) 比一共 \(t) 还多。改一个数就行。", "My share \(m) is more than the total \(t). Change one of them.", lang)
        return (L("CHECK · 两个数对不上", "CHECK · THE NUMBERS DON'T FIT", lang), text, [m, t])
    }

    /// 60 改金额层（没写一共的那种）上的单子：店里这张 · 欠条 · 最后一行。写了一共的、改成比一共还大：第一行换成 117 现成的「分不开」那句；
    /// 比已还的小：只印 `nowLine`（纸条另由 `amountSheetNote` 给）。`value` = 键盘上现在的数（0 = 还没打）。
    static func amountSheetLines(_ share: OwedShare, value: Double, powerOn: Bool, lang: String) -> [(String, String)] {
        let c = share.currency
        if let facts = share.facts, BankKit.minor(value, c) > BankKit.minor(facts.total, c) {
            return [(L("我的那份", "My share", lang), tooBig(value, currency: c, lang: lang))]
        }
        let day = ReceiptFormat.dot(share.receipt.date)
        let to = value > 0 ? value : share.mine
        let verdict = share.verdict(newMine: to)
        if verdict == .belowRepaid {
            return [nowLine(mine: share.mine, owed: share.owed, repaid: share.repaid, currency: c, lang: lang)]
        }
        return [receiptLine(shop: share.receipt.category, from: share.mine, to: to, currency: c, day: day, powerOn: powerOn, lang: lang),
                debtLine(payer: share.payer, from: share.owed, to: to, currency: c, lang: lang),
                lastLine(verdict, repaid: share.repaidShown, currency: c, lang: lang)]
    }

    /// 60 改金额层上比已还的小时那张橙边纸条；不是这种 = nil。
    static func amountSheetNote(_ share: OwedShare, value: Double, lang: String) -> (small: String, text: String, bold: [String])? {
        guard value > 0, share.verdict(newMine: value) == .belowRepaid else { return nil }
        return blockNote(repaid: share.repaid, typed: value, currency: share.currency, lang: lang)
    }

    /// 60 改金额层的确认钮能不能按：判据就是 `IOUEngine.mineChangeRefusal`（数不像样 / 分不开 / 欠条那一头不让写 = 暗着）；
    /// 和原来一样照旧能按（按了什么都不写，同普通小票的 60）。
    static func amountSheetAllows(_ share: OwedShare, value: Double) -> Bool {
        switch IOUEngine.mineChangeRefusal(share, to: value) {
        case nil: return true
        case let refusal?: return (refusal as? OwedShareRefusal) == .unchanged
        }
    }

    /// 117 现成的「分不开」那句（一共比我的那份还少）。
    static func tooBig(_ mine: Double, currency c: String, lang: String) -> String {
        L("这样分不开 · 一共不能比你的那份 \(money(mine, c)) 少", "can't split this way · the total can't be less than your share \(money(mine, c))", lang)
    }
}

// MARK: - 一共多少、几个人（117 / 118）· 怎么分的（121）

/// 这一层填出来的结果：一共、几个人、我的那份（已经按币种取整）。
struct OwedSplitResult: Equatable {
    /// nil = 「我的那份自己填」时一共空着（新稿 126 / 127：空着就和没补一样，只记我的那份）；只在进店页上补的时候出现。
    var total: Double?
    var people: Int
    var mine: Double
    /// 我的那份是不是平分出来的那一份（不是 = 自己填的 / 留我说的）。
    var even: Bool
}

struct OwedSplitSheetModel: Equatable {

    enum Stage: Equatable { case draft, logged }
    enum Split: Equatable { case even, custom }
    /// 118「对不上 · 用哪个」：留我说的 / 改成平分。
    enum Keep: Equatable { case said, even }

    let stage: Stage
    /// 原来就写了一共和人数（97 / 记上之后带 AA 行的那种）= 改；没写 = 补。
    let hadFacts: Bool
    let payer: String
    let currency: String
    /// 现在记着的我的那份（115「我说的」那个数 / 已经记上的那一份）。
    let said: Double
    let oldTotal: Double?
    let oldPeople: Int?
    let shop: String?
    let powerOn: Bool
    let day: String
    /// 欠条已经还了多少（记上之后）。
    let repaid: Double

    // —— 这一层上现在填着的 ——
    var total: Double?
    var people: Int
    var split: Split
    var customMine: Double?
    var keep: Keep = .said
    /// 欠条已经结清（还清了 / 盖了结清；记上之后）。还清了的改大 = 多的算还欠着（新稿 139），不能比已还的小；见 `OwedDebtVerdict`。
    var settled: Bool = false
    /// 「我的那份自己填」一开这一层，键盘先填「一共」（稿图屏 127 那一刻用；平时按 UI-SPEC §3.20 的规矩：一共空着先填一共，两个都有数先填我的那份）。
    var startOnTotal: Bool = false

    func money(_ v: Double) -> String { STMoney.compact(v, currency) }
    private func same(_ a: Double, _ b: Double) -> Bool { BankKit.minor(a, currency) == BankKit.minor(b, currency) }

    /// 平分出来我的那份（零头归付钱的人）；一共没填 / 分不开 = nil。
    var evenShare: Double? {
        guard let total, total > 0 else { return nil }
        return AAMath.split(total: total, people: people, payerIsMe: false, currency: currency)?.mine
    }

    /// 118：补的时候，平分算出来和我说的不一样。
    var mismatch: Bool {
        guard !hadFacts, split == .even, let even = evenShare else { return false }
        return !same(even, said)
    }

    /// 「我的那份自己填」时「一共」能不能空着：只在进店页上补的时候（115 → 126 / 127；UI-SPEC §3.20「空着就和没补一样，只记我的那份」）。
    /// 记上之后的、已经写了一共的（97 / 121 / 128），一共删空照旧按不下去：删掉一共这件事稿图没画（S5-NOTES「要问用户的事」）。
    var totalMayBeEmpty: Bool { split == .custom && stage == .draft && !hadFacts }

    /// 新稿 127：自己填的我的那份比一共还多。
    var overTotal: Bool {
        guard split == .custom, let total, total > 0, let c = customMine, c > 0 else { return false }
        return BankKit.minor(c, currency) > BankKit.minor(total, currency)
    }

    /// 按下去会记成什么；填得不对（没填一共、一共比我的那份少、分不开、自己填的那份空着）= nil。
    var result: OwedSplitResult? {
        if totalMayBeEmpty, (total ?? 0) <= 0 {
            // 126：一共空着 = 和没补一样，只记我的那份（自己填的那个数）。
            guard let c = customMine, c > 0 else { return nil }
            return OwedSplitResult(total: nil, people: people, mine: c, even: false)
        }
        guard let total, total > 0, let even = evenShare else { return nil }
        let mine: Double
        switch split {
        case .custom:
            guard let c = customMine, c > 0 else { return nil }
            mine = c
        case .even:
            mine = mismatch && keep == .said ? said : even
        }
        guard AAMath.split(total: total, people: people, mine: same(mine, even) ? nil : mine, payerIsMe: false, currency: currency) != nil
        else { return nil }
        return OwedSplitResult(total: total, people: people, mine: mine, even: same(mine, even))
    }

    /// 和原来一模一样（改的时候钮暗着）。
    var unchanged: Bool {
        guard hadFacts, let r = result, let newTotal = r.total, let oldTotal, let oldPeople else { return false }
        return same(newTotal, oldTotal) && r.people == oldPeople && same(r.mine, said)
    }

    /// 记上之后、钱数要变时欠条那一头怎么样（S5 · F9-64：还过一部分时新的数不小于已还就让改，比已还的小才拦住）。
    var verdict: OwedDebtVerdict {
        guard stage == .logged, let r = result else { return .unchanged }
        return OwedDebtVerdict.of(owed: said, repaid: repaid, settled: settled, newMine: r.mine, currency: currency)
    }

    /// 欠条那一头不让写（比已还的小 / 只盖了结清）：钮暗着；比已还的小时整张单子换成 140 那样（橙边纸条 + 一行「现在记的」）。
    var blocked: Bool { !verdict.allowed }

    /// 新稿 127：两个数对不上 / 140：比已经还的还小 ⇒ 那张橙边纸条；别的情况 nil。
    func warnNote(_ lang: String) -> (small: String, text: String, bold: [String])? {
        if overTotal, let total, let c = customMine {
            return OwedAmountSlip.overTotalNote(mine: c, total: total, mayClear: totalMayBeEmpty, currency: currency, lang: lang)
        }
        guard verdict == .belowRepaid, let r = result else { return nil }
        return OwedAmountSlip.blockNote(repaid: repaid, typed: r.mine, currency: currency, lang: lang)
    }

    /// 「我的那份自己填」那一档：两个数框的标签（左「一共 · £ GBP」右「我的那份 · £」）与框下那行小字（新稿 126–128）。
    func mineBoxLabel(_ lang: String) -> String {
        let s = ReceiptFormat.symbol(currency.uppercased())
        return L("我的那份 · \(s)", "MY SHARE · \(s)", lang)
    }

    func twoBoxHint(_ lang: String) -> String {
        L("键盘填的是亮着的那个框 · 点另一个框换过去", "Keypad fills the lit box · tap the other to switch", lang)
    }

    /// 126 / 128 单子第一行：补的「**£24.00** · 你填的 · 平分的话是 £25」、改的「£24 → **£30.00** · 你填的 · 平分是 £24」；
    /// 一共空着（126 那种只记我的那份）就不说平分。
    private func customFirst(_ mine: Double, _ lang: String) -> String {
        var line = (same(mine, said) ? "" : "\(money(said)) → ") + "**\(STMoney.exact(mine, currency))**" + L(" · 你填的", " · typed", lang)
        if let even = evenShare {
            let e = money(even)
            line += hadFacts ? L(" · 平分是 \(e)", " · even split: \(e)", lang) : L(" · 平分的话是 \(e)", " · even split: \(e)", lang)
        }
        return line
    }

    // —— 字 ——

    func title(_ lang: String) -> String {
        hadFacts ? L("怎么分的？", "How was it split?", lang) : L("一共多少、几个人？", "Total and head count?", lang)
    }

    func sub(_ lang: String) -> String {
        let m = money(said)
        guard hadFacts, let oldTotal, let oldPeople else {
            return L("可以不写 · 现在只记了你的那份 \(m)", "Optional · only your share \(m) is logged for now", lang)
        }
        if stage == .logged, repaid > 0 {
            // 新稿 140：欠条还过钱的，副标题换成「已经记上了：一共 £96 · 我的那份 £24 · 欠条还了 £10」。
            return L("已经记上了：一共 \(money(oldTotal)) · 我的那份 \(m) · 欠条还了 \(money(repaid))",
                     "Logged: \(money(oldTotal)) in all · mine \(m) · repaid \(money(repaid))", lang)
        }
        let wasEven = AAMath.split(total: oldTotal, people: oldPeople, payerIsMe: false, currency: currency).map { same($0.mine, said) } ?? false
        let body = L("一共 \(money(oldTotal)) · \(oldPeople) 人\(wasEven ? "平分" : "") · 我的那份 \(m)",
                     "\(money(oldTotal)) in all · \(oldPeople) people\(wasEven ? ", even" : "") · mine \(m)", lang)
        return stage == .logged ? L("已经记上了：\(body)", "Logged: \(body)", lang) : L("现在：\(body)", "Now: \(body)", lang)
    }

    /// 大数框左上那行：「一共 · £ GBP」；数字键盘在改我的那份时「我的那份 · £ GBP」。
    func boxLabel(editingMine: Bool, lang: String) -> String {
        let cur = ReceiptFormat.boxCurrency(currency)
        return editingMine ? L("我的那份 · \(cur)", "MY SHARE · \(cur)", lang) : L("一共 · \(cur)", "TOTAL · \(cur)", lang)
    }

    /// 「几个人」那一排：2–6 · 更多（过了 6 多一颗选中的数，再点「更多」往上加）。
    func peopleChips(_ lang: String) -> (items: [STFilterItem], selected: String) {
        var items: [STFilterItem] = [.label(L("几个人", "People", lang))]
        items += (2...6).map { STFilterItem.chip("\($0)", id: "n\($0)") }
        if people > 6 { items.append(.chip("\(people)", id: "n\(people)")) }
        items.append(.chip(L("更多", "More", lang), id: "more"))
        return (items, "n\(people)")
    }

    func splitChips(_ lang: String) -> (items: [STFilterItem], selected: String) {
        ([.label(L("怎么分", "Split", lang)), .chip(L("平分", "Evenly", lang), id: "even"),
          .chip(L("我的那份自己填", "I'll type my share", lang), id: "custom")], split == .even ? "even" : "custom")
    }

    /// 118 多出来的那一排（对不上才有）。
    func keepChips(_ lang: String) -> (items: [STFilterItem], selected: String)? {
        guard mismatch, let even = evenShare else { return nil }
        return ([.warnLabel(L("对不上 · 用哪个", "Mismatch · pick", lang)),
                 .chip(L("\(money(said)) · 我说的", "\(money(said)) · mine", lang), id: "said"),
                 .chip(L("\(money(even)) · 平分", "\(money(even)) · even", lang), id: "even")], keep == .said ? "said" : "even")
    }

    /// 单子。
    func slip(_ lang: String) -> [(String, String)] {
        let s = money(said)
        let mineK = L("我的那份", "My share", lang)
        if split == .custom, overTotal || (customMine ?? 0) <= 0 {
            // 新稿 127：两个数对不上（纸条另印，`warnNote`）/ 自己填的那份删空了：单子只印一行「现在记的 · 都没动」。
            return [stage == .logged && repaid > 0
                    ? OwedAmountSlip.nowLine(mine: said, owed: said, repaid: repaid, currency: currency, lang: lang)
                    : OwedAmountSlip.oweNowLine(payer: payer, mine: said, currency: currency, lang: lang)]
        }
        guard (total ?? 0) > 0 || totalMayBeEmpty else { return [(mineK, L("先填一共多少", "enter the total first", lang))] }
        guard let r = result else {
            return [(mineK, OwedAmountSlip.tooBig(said, currency: currency, lang: lang))]
        }
        if verdict == .belowRepaid {
            // 新稿 140：拦住时单子只印一行「现在记的」，纸条另印（`warnNote`）。
            return [OwedAmountSlip.nowLine(mine: said, owed: said, repaid: repaid, currency: currency, lang: lang)]
        }
        let even = evenShare
        let division = r.total.flatMap { t in even.map { "\(money(t)) ÷ \(people) = **\(STMoney.exact($0, currency))**" } } ?? ""
        // 小票上多印的那一行：自己填的、不是平分出来的那一份多半句「不是平分」（新稿 126）；一共空着 = 没补，不印。
        let printed: (String, String)? = r.total.map { total in
            let t = money(total)
            let notEven = split == .custom && !r.even
            return (L("小票上多印", "Extra receipt line", lang),
                    notEven ? L("一共 \(t) · \(people) 人 · 不是平分", "\(t) in all · \(people) people · not even", lang)
                            : L("一共 \(t) · \(people) 人", "\(t) in all · \(people) people", lang))
        }
        let n = money(r.mine)
        let changed = !same(r.mine, said)
        var lines: [(String, String)] = []

        if mismatch, let even {
            // 118：两种结果都印出来。
            let e = money(even)
            lines = [(L("平分算出来", "Even split gives", lang), L("\(division) · 你说的是 \(s)", "\(division) · you said \(s)", lang)),
                     (L("留我说的 \(s)", "Keep my \(s)", lang), L("店里记 \(s) · 欠条 \(s) · 都不变", "Shop \(s) · IOU \(s) · unchanged", lang)),
                     (L("改成平分 \(e)", "Switch to even \(e)", lang), L("店里记 \(s) → \(e) · 欠条 \(s) → \(e)", "Shop \(s) → \(e) · IOU \(s) → \(e)", lang))]
            if let printed { lines.append(printed) }
        } else {
            let first: String
            if split == .custom {
                // 新稿 126 / 128：自己填的就是算数的，只告诉一声平分是多少。
                first = customFirst(r.mine, lang)
            } else if hadFacts {
                first = division + (changed ? L(" · 原来 \(s)", " · was \(s)", lang) : L(" · 和原来一样", " · same as before", lang))
            } else {
                first = division + L(" · 和你说的一样", " · same as you said", lang)
            }
            lines = [(mineK, first)]
            let oweNow = L("我欠\(payer) \(s)", "I owe \(payer) \(s)", lang)
            if stage == .logged && hadFacts {
                // 121：已经记上的东西怎么变（两行的句式与 60 改金额层共用，S5）。
                lines.append(OwedAmountSlip.receiptLine(shop: shop, from: said, to: r.mine, currency: currency, day: day, powerOn: powerOn, lang: lang))
                lines.append(OwedAmountSlip.debtLine(payer: payer, from: said, to: r.mine, currency: currency, lang: lang))
            } else if hadFacts {
                // 新稿 143（97 上点 AA / MINE，还没记上）：「吃饭铺会记」「欠条会记」「还没记上 | 按了页面上的『记上』才算」。
                let shopK = shop.map { L("\(ReceiptCopy.shopLabel(canonical: $0, lang: lang))会记", "\(ReceiptCopy.shopName(canonical: $0, lang: lang)) will get", lang) }
                    ?? L("店里会记", "Shop will get", lang)
                lines.append((shopK, changed ? "\(s) → **\(n)**" : L("\(s) · 不变", "\(s) · unchanged", lang)))
                lines.append((L("欠条会记", "IOU will be", lang), changed ? "\(oweNow) → **\(n)**" : L("\(oweNow) · 不变", "\(oweNow) · unchanged", lang)))
                lines.append((L("还没记上", "Not logged yet", lang), L("按了页面上的「记上」才算", "counts once you tap Log on the page", lang)))
            } else {
                lines.append((L("店里记", "In the shop", lang), changed ? "\(s) → \(n)" : L("\(s) · 不变", "\(s) · unchanged", lang)))
                lines.append((L("欠条", "IOU", lang), changed ? "\(oweNow) → \(n)" : L("\(oweNow) · 不变", "\(oweNow) · unchanged", lang)))
                if let printed { lines.append(printed) }
            }
        }
        if stage == .logged {
            // 欠条还过钱、钱数又要变：照 F9-64 说还剩怎么变 / 改完就还清 / 还清了又改大；没还过的照旧「章和回执」。
            lines.append(OwedAmountSlip.lastLine(verdict, repaid: repaid, currency: currency, lang: lang))
        }
        return lines
    }

    func cancelTitle(_ lang: String) -> String { hadFacts ? L("取消", "Cancel", lang) : L("不写了", "Skip", lang) }

    /// 右边那颗钮：「补上 · £96 · 4 人」/「补上 · 我的那份 £24」/「改成 3 人 · 我的 £32」/「改成我的 £30」（新稿 128）；
    /// 填得不对 / 没变 / 还过钱 = 暗着；两个数对不上（127）、比已还的小（140）=「先把数对上」。
    func confirm(_ lang: String) -> (title: String, enabled: Bool) {
        let fix = (L("先把数对上", "Fix the numbers first", lang), false)
        if split == .custom, overTotal || (customMine ?? 0) <= 0 { return fix }                   // 新稿 127
        guard let r = result else { return (L("先填一共多少", "Enter the total first", lang), false) }
        if verdict == .belowRepaid { return fix }                                               // 新稿 140
        let m = money(r.mine)
        if hadFacts {
            if split == .custom, !same(r.mine, said) {
                return (L("改成我的 \(m)", "Set my share to \(m)", lang), !unchanged && !blocked)   // 新稿 128
            }
            return (L("改成 \(r.people) 人 · 我的 \(m)", "\(r.people) people · mine \(m)", lang), !unchanged && !blocked)
        }
        if mismatch || split == .custom {
            return (L("补上 · 我的那份 \(m)", "Add · my share \(m)", lang), !blocked)
        }
        let t = money(r.total ?? 0)
        return (L("补上 · \(t) · \(r.people) 人", "Add · \(t) · \(r.people) people", lang), !blocked)
    }
}

/// 这一层的输入状态（数字键盘打在哪个数上）。
@Observable @MainActor
final class OwedSplitSheetState {
    var model: OwedSplitSheetModel
    var totalInput: AmountInput
    var mineInput: AmountInput
    /// 键盘在改我的那份（「我的那份自己填」那一档两个数框里亮着的是右边那个；点另一个框换过去，新稿 126–128）。
    var editingMine = false

    init(model: OwedSplitSheetModel) {
        self.model = model
        totalInput = AmountInput(currency: model.currency, prefill: model.total)
        mineInput = AmountInput(currency: model.currency, prefill: model.customMine ?? model.said)
        if model.split == .custom { editingMine = Self.landsOnMine(model) }
    }

    /// UI-SPEC §3.20：刚切到「我的那份自己填」时光标落在第一个空着的框（左边「一共」在前）；两个都有数，落在「我的那份」。
    private static func landsOnMine(_ m: OwedSplitSheetModel) -> Bool {
        !m.startOnTotal && (m.total ?? 0) > 0
    }

    /// 点了两个数框里的一个：键盘换过去。
    func focus(mine: Bool) {
        guard model.split == .custom else { return }
        editingMine = mine
    }

    /// 118 里挑了「£24 · 我说的」= 切到「我的那份自己填」（UI-SPEC §3.20，→ 126），我的那份就是说的那个数。
    func chooseSaid() {
        mineInput = AmountInput(currency: model.currency, prefill: model.said)
        model.keep = .said
        setSplit("custom")
    }

    func press(_ key: STNumPad.Key) {
        if editingMine {
            mineInput.press(key)
            model.customMine = mineInput.value
        } else {
            totalInput.press(key)
            model.total = totalInput.value
        }
    }

    func setPeople(_ id: String) {
        if id == "more" {
            model.people = min(AASplit.maxPeople, max(7, model.people + 1))
        } else if let n = Int(id.dropFirst()) {
            model.people = n
        }
    }

    func setSplit(_ id: String) {
        if id == "even" {
            model.split = .even
            editingMine = false
        } else {
            model.split = .custom
            model.customMine = mineInput.value
            editingMine = Self.landsOnMine(model)
        }
    }
}

struct OwedSplitSheet: View {
    @State private var state: OwedSplitSheetState
    let onCancel: () -> Void
    /// 按了右边那颗钮：办成 = nil；没办成 = 给用户看的一句。
    let onConfirm: (OwedSplitResult) -> String?

    @State private var failed: String?
    @Environment(\.stPane) private var pane
    /// 放大显示的 320 × 568（题 619 A · 第 17 处 · A4 / A14）：键盘钉着、中段很矮，对不上时的说明条提到金额框正下面，不然掉到键盘后面。
    @Environment(\.stTightShort) private var tightShort

    init(model: OwedSplitSheetModel, onCancel: @escaping () -> Void, onConfirm: @escaping (OwedSplitResult) -> String?) {
        _state = State(initialValue: OwedSplitSheetState(model: model))
        self.onCancel = onCancel
        self.onConfirm = onConfirm
    }

    var body: some View {
        let lang = AppLanguage.current
        let m = state.model
        let confirm = m.confirm(lang)
        // SE（手机那一格）上键盘放进钉在钮上面的槽里（题 608 A）；别的屏宽 / 折叠屏键盘照旧是中段的最后一块，视图树和原来一样。
        let slot = STNumPadFit.slotsPadInSheet(hasPad: true, pane: pane)
        STBottomSheet(title: m.title(lang), sub: m.sub(lang)) {
            if let failed { STNote(failed, color: ST.Color.orange) }
            if tightShort {
                OwedSplitAmountNoteFirst(state: state, lang: lang)
            } else {
                OwedSplitAmount(state: state, lang: lang)
            }
            OwedSplitChips(state: state, lang: lang)
            if !tightShort, let note = m.warnNote(lang) { OwedWarnNote(small: note.small, text: note.text, bold: note.bold) }
            STReceipt(lines: m.slip(lang))
            if !slot { STNumPad { state.press($0); failed = nil } }
        } pad: {
            if slot { STNumPad { state.press($0); failed = nil } }
        } buttons: {
            STButton(m.cancelTitle(lang), style: .paper, small: true, expand: true, action: onCancel)
            STButton(confirm.title, icon: confirm.enabled ? "check" : nil, style: confirm.enabled ? .lime : .dim, small: true, expand: true) {
                guard confirm.enabled, let r = m.result else { return }
                failed = onConfirm(r)
            }
        }
    }
}

/// 几个人 / 怎么分 /（对不上才有的）用哪个 —— 三排贴纸，拆出来返回具体类型（类型深度纪律）。
private struct OwedSplitChips: View {
    @Bindable var state: OwedSplitSheetState
    let lang: String

    var body: some View {
        let people = state.model.peopleChips(lang)
        let split = state.model.splitChips(lang)
        STFlow {
            STFilters(items: people.items, selected: [people.selected]) { state.setPeople($0.id) }
            STFilters(items: split.items, selected: [split.selected]) { state.setSplit($0.id) }
            if let keep = state.model.keepChips(lang) {
                // 「£24 · 我说的」= 切到「我的那份自己填」（→ 126）；「£25 · 平分」= 改成平分。
                STFilters(items: keep.items, selected: [keep.selected]) { if $0.id == "said" { state.chooseSaid() } else { state.model.keep = .even } }
            }
        }
    }
}

/// 一共那个大数框：平分时一个（`.amt2`，只是显示一共）；「我的那份自己填」时一分为二（新稿 126–128 的 `.amt2.two`）+ 框下一行小字。
/// 包一层 STFlow：外层流看到的是一块（上边距 0、下边距 0），里面第一块自带的上边距 12 照样算（副标题底下没有下边距，折叠结果一样）。
/// 拆出来返回具体类型（类型深度纪律）。
private struct OwedSplitAmount: View {
    @Bindable var state: OwedSplitSheetState
    let lang: String

    var body: some View {
        let m = state.model
        STFlow {
            if m.split == .custom {
                OwedTwoAmountBoxes(totalLabel: m.boxLabel(editingMine: false, lang: lang), total: state.totalInput.display,
                                   mineLabel: m.mineBoxLabel(lang), mine: state.mineInput.display,
                                   editingMine: state.editingMine) { state.focus(mine: $0) }
                STNote(m.twoBoxHint(lang)).stMargin(top: 8)                      // .sheet .note.twohint { margin-top: 8px }
            } else {
                STAmountBox(currency: m.boxLabel(editingMine: false, lang: lang), amount: state.totalInput.display)
            }
        }
    }
}

/// 同 `OwedSplitAmount`，只是说明条（对不上才有）排在金额框正下面、那行小字之前（放大显示的 320 × 568）。
private struct OwedSplitAmountNoteFirst: View {
    @Bindable var state: OwedSplitSheetState
    let lang: String

    var body: some View {
        let m = state.model
        let note = m.warnNote(lang)
        STFlow {
            if m.split == .custom {
                OwedTwoAmountBoxes(totalLabel: m.boxLabel(editingMine: false, lang: lang), total: state.totalInput.display,
                                   mineLabel: m.mineBoxLabel(lang), mine: state.mineInput.display,
                                   editingMine: state.editingMine) { state.focus(mine: $0) }
                if let note { OwedWarnNote(small: note.small, text: note.text, bold: note.bold) }
                STNote(m.twoBoxHint(lang)).stMargin(top: 8)
            } else {
                STAmountBox(currency: m.boxLabel(editingMine: false, lang: lang), amount: state.totalInput.display)
                if let note { OwedWarnNote(small: note.small, text: note.text, bold: note.bold) }
            }
        }
    }
}

/// kit.css `.amt2.two`（新稿 126–128、140）：大数框一分为二，左「一共」右「我的那份」，亮着的那个 = 键盘正在填的。
///   .amt2.two { display: grid; grid-template-columns: 1fr 1fr; gap: 10px; border: 0; padding: 0; box-shadow: none }（上边距同 .amt2：12）
///   .box { background: --white; color: --black; border: 3px solid --black; padding: 8px 12px 6px; flex-direction: column; gap: 8px; min-width: 0 }
///   .box small { align-self: flex-start; font: 400 10px/1 mono; letter-spacing: .16em; color: #666; padding: 3px 0; white-space: nowrap }
///   .box b { font: 400 46px/1 Anton; letter-spacing: .01em; text-align: right }   b.ph { color: #AAA }
///   .box b i.cur { inline-block; width: 3px; height: 36px; background: --orange; margin-left: 4px; vertical-align: -2px }
///   .box.on { box-shadow: 4px 4px 0 --lime }   [light] .box.on { box-shadow: 4px 4px 0 --black }（= --shadow-pop 的颜色）
///   .box.on small { background: --black; color: --lime; padding: 3px 6px }
struct OwedTwoAmountBoxes: View {
    let totalLabel: String
    let total: String?
    let mineLabel: String
    let mine: String?
    let editingMine: Bool
    /// 点了哪个框：true = 我的那份。
    let onTap: (Bool) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            OwedAmountHalf(label: totalLabel, amount: total, on: !editingMine) { onTap(false) }
            OwedAmountHalf(label: mineLabel, amount: mine, on: editingMine) { onTap(true) }
        }
        .frame(maxWidth: .infinity)
        .stDefaultMargin(top: 12)
    }
}

private struct OwedAmountHalf: View {
    let label: String
    let amount: String?
    let on: Bool
    let tap: () -> Void
    /// 弹层中段放不下、正在能滑时才有（`STSheetRevealEnd`）：点亮着的这个 = 把中段滚到底让键盘全露；没亮的照旧换焦点（下一版小屏 N2）。
    @Environment(\.stSheetRevealEnd) private var revealEnd

    var body: some View {
        let ph = (amount ?? "").isEmpty
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: label)
                .stType(.mono(10, lh: 1, em: 0.16))
                .foregroundStyle(on ? ST.Color.lime : ST.Color.hex(0x666666))
                .lineLimit(1)
                .fixedSize()
                .padding(.vertical, 3)
                .padding(.horizontal, on ? 6 : 0)
                .background(on ? ST.Color.black : Color.clear)
            HStack(alignment: .lastTextBaseline, spacing: 0) {
                Spacer(minLength: 0)
                Text(verbatim: ph ? "0" : amount!)
                    .stType(.display(46, lh: 1, em: 0.01))
                    .foregroundStyle(ph ? ST.Color.hex(0xAAAAAA) : ST.Color.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if on {
                    // i.cur：3 × 36 的橙色光标，离数 4px，底边比基线低 2px（vertical-align: -2px）。
                    Rectangle().fill(ST.Color.orange)
                        .frame(width: 3, height: 36)
                        .padding(.leading, 4)
                        .alignmentGuide(.lastTextBaseline) { d in d[.bottom] - 2 }
                }
            }
        }
        .padding(.top, 3 + 8)
        .padding(.horizontal, 3 + 12)
        .padding(.bottom, 3 + 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ST.Color.white)
        .stBorder(3, ST.Color.black)
        .modifier(OwedLitBoxShadow(on: on))
        .contentShape(Rectangle())
        .onTapGesture(perform: handleTap)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// 亮着 + 能滚到底 ⇒ 滚（`STSheetAmountTap.outcome`）；其余照旧 `tap()`（换焦点）。放得下时 `revealEnd` 是 nil，一直是照旧。
    private func handleTap() {
        let outcome = STSheetAmountTap.outcome(lit: on, canReveal: revealEnd != nil)
        if outcome == .reveal, let revealEnd {
            revealEnd()
        } else {
            tap()
        }
    }
}

private struct OwedLitBoxShadow: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.stHardShadow(ST.Color.popShadow, 4) } else { content }
    }
}

// MARK: - 橙边纸条（新稿 127 / 140 / 141 的 `.pnote.warn`）

/// kit.css `.pnote.warn { border-left: 8px solid var(--orange) }`：`STPaperNote` 的版式（纸白、3px 黑边、padding 10 12、
/// small 9px 等宽灰字 + 12px 正文）左边换成 8px 的橙边；CSS 的边在拐角斜着对接，橙边上下两头是斜的。
/// ⚠️ 订阅那一路（S4）在 `Screens/Subscription/SubscriptionParts.swift` 里有一份同样的 `SubWarnNote`（那个目录我不能碰）；
/// 合流之后可以并成 `STPaperNote` 的一个样式（S5-NOTES「需要总控做的事」）。
struct OwedWarnNote: View {
    let small: String
    let text: String
    var bold: [String] = []

    @Environment(\.stEnglish) private var en

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: small)
                .stType(.mono(9, lh: 1.4, em: en ? 0.1 : 0.18))
                .foregroundStyle(ST.Color.hex(0x666666))
                .padding(.bottom, 4)
            STPaperNoteWideText(text: text, bold: bold)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ST.Color.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 13)
        .padding(.trailing, 15)
        .padding(.leading, 8 + 12)
        .background(ST.Color.white)
        .overlay { OwedWarnBorder().fill(ST.Color.black, style: FillStyle(eoFill: true)) }
        .overlay(alignment: .leading) { OwedWarnEdge().fill(ST.Color.orange).frame(width: 8) }
        .stDefaultMargin(top: 10)
    }
}

/// 上、右、下三道 3px 的黑边（左边那道归橙边）。
private struct OwedWarnBorder: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.addRect(r)
        p.addRect(CGRect(x: r.minX, y: r.minY + 3, width: r.width - 3, height: r.height - 6))
        return p
    }
}

/// 左边 8px 的橙边：上下两头按 CSS 边的对接斜切（上边、下边各 3px 厚）。
private struct OwedWarnEdge: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + 3))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - 3))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

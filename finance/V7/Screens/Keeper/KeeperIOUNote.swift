//
//  KeeperIOUNote.swift
//  finance · v7 AI 接口批 · V2A —— 聊天卡上欠条行的小字写多短（`KeeperAnswerRows.iouRow` 用；稿图 84）
//
//  两条规矩，都只管会话流里答案卡下面的欠条行；钱庄页（20 / 37 屏，`BankModels.openRow`）照旧印整条备注，⛔ 不走这里。
//  ① 借出 / 借入 / AA（总控定的）：备注按「 · 」分段，只是把标签再说一遍的那一段不印，别的原样；去完一段都不剩就不印小字。
//     例：〔借出〕「借给小李的 · 说月底还」→「说月底还」；〔AA〕「Nando's 晚饭 · 四人平分」→「Nando's 晚饭」（稿图 84 的两行）。
//     「把标签再说一遍」只认整段、只认很窄的几类（`echoesTag`）；拿不准的一律不去 —— 备注是用户写的，⛔ 不按字面猜。
//  ② 报销（稿图 84「公司〔报销〕Uber 出差 · 等打款」）：垫付那家 + 备注 + 状态（`claimSub`）。
//

import Foundation

enum KeeperIOUNote {

    /// 备注分段用的分隔（夹具与掌柜记的备注都这么写：「Nando's 晚饭 · 四人平分」）。
    static let separator = " · "

    /// 去掉只是把标签再说一遍的那几段；一段都不剩 = nil。报销（`.claim`）不走这条规矩（原样返回）。
    /// `who` = 这一行印着的名字（欠条的「谁」）；给了才认「借给<名字>的」那一段（见 `echoesTag`）。
    static func trimmed(_ note: String?, kind: IOURow.Kind, who: String? = nil) -> String? {
        let whole = (note ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !whole.isEmpty else { return nil }
        guard kind != .claim else { return whole }
        let kept = whole.components(separatedBy: separator)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !echoesTag($0, kind: kind, who: who) }
        return kept.isEmpty ? nil : kept.joined(separator: separator)
    }

    /// 这一段是不是只把标签再说了一遍（整段对上才算；英文不分大小写）：
    /// · AA   →「N 人平分」「N 人均摊」「均摊」「AA」「AA 制」「N 人 AA」（`IOUEngine.createAA` 写的欠条备注，N5）、"split N ways"
    ///   （N = 数字或 two…ten / 两…十）
    /// · 借出 →「借给他的」「借给她的」「借出」、"Lent"；给了 `who` 再加「借给<who>的」、"Lent to <who>"（M3：稿图 0a10f38d 的 20 把同一张欠条的备注
    ///   写成「借给小李的 · 说月底还」（RULINGS F7-31 写名字），84 聊天卡上仍只印「说月底还」—— 名字这一行本来就印着，这一段等于标签加名字再说一遍。
    ///   只认这一行自己的名字：备注里写的是别人的名字就不去）
    /// · 借入 →「借的」「借入」、"Borrowed"
    /// 种类对不上的不算（〔借出〕那一行的「借的」不去）。
    static func echoesTag(_ segment: String, kind: IOURow.Kind, who: String? = nil) -> Bool {
        let s = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        let patterns: [String]
        switch kind {
        case .split:
            patterns = [#"^(?:\d+|[一二两三四五六七八九十]+) ?人(?:平分|均摊)$"#, #"^均摊$"#, #"^AA(?: ?制)?$"#,
                        #"^(?:\d+|[一二两三四五六七八九十]+) ?人 ?AA$"#,
                        #"^split (?:\d+|two|three|four|five|six|seven|eight|nine|ten) ways$"#]
        case .lent:
            let name = (who ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, s == "借给\(name)的" || s.lowercased() == "lent to \(name.lowercased())" { return true }
            patterns = [#"^借给[他她]的$"#, #"^借出$"#, #"^lent$"#]
        case .borrowed:
            patterns = [#"^借的$"#, #"^借入$"#, #"^borrowed$"#]
        case .claim:
            return false
        }
        return patterns.contains { s.range(of: $0, options: [.regularExpression, .caseInsensitive]) != nil }
    }

    /// 报销那一行的小字：「Uber 出差 · 等打款」/ "Uber work trip · awaiting payment"（稿图 84，i18n-en-4.js）。
    /// · 前半「垫付那家 + 备注」：中文与钱庄页 `BankCopy.what` 同一个写法（「Uber 出差」）；英文照稿图 84 也用空格接
    ///   （钱庄页 `BankCopy.what` 英文是「Uber · work trip」—— 聊天卡比钱庄页窄，稿图 84 用的是不带点的那种）。没写备注只印那一家。
    /// · 后半：还没回款「等打款」/ "awaiting payment"（20 屏「已提交，等打款」的短写）；回了款「报销到账」/ "claim paid"
    ///   （= `BankCopy.receivedRowSub` 没写备注时的那个词）。
    static func claimSub(merchant: String, note: String?, settled: Bool, lang: String) -> String {
        let what = [merchant, note ?? ""]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let state = settled ? L("报销到账", "claim paid", lang) : L("等打款", "awaiting payment", lang)
        return what.isEmpty ? state : what + separator + state
    }
}

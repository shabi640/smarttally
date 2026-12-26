//
//  ReceiptCopy.swift
//  finance · v7 屏幕组 U2（进店与小票）
//
//  这一组的文案（全部 `L("中文", "English")`；英文照 mockups/i18n-en-1/2/3.js 的词典，键是中文原文、数字归一成 #）。
//  掌柜的话只说事实（UI-SPEC §3.7：短句、事实、不说教；禁用词：超支、失败、又、才、省着点），数字全部从模型现算。
//  「bold」= STKeeperBubble 里荧光黄加粗的那几段（按出现顺序给）。
//

import Foundation
import SwiftData

enum ReceiptCopy {

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    // MARK: - 店名

    /// 店名（显示）：「吃饭」/ "Food"；用户开的店原样；钱庄「钱庄」/ "Bank"。
    static func shopName(canonical: String, lang: String = AppLanguage.current) -> String {
        ShopNaming.displayName(canonical: canonical, lang: lang)
    }

    static func shopName(_ shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        ShopNaming.displayName(shop, lang: lang)
    }

    /// 「吃饭铺」/ "Food shop"（14 屏「吃饭铺 · 和同事」、47 屏单子第一行；词典「吃饭铺」→ "Food shop"）。
    static func shopLabel(canonical: String, lang: String = AppLanguage.current) -> String {
        label(shopName(canonical: canonical, lang: lang), lang: lang)
    }

    static func shopLabel(_ shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        label(shopName(shop, lang: lang), lang: lang)
    }

    private static func label(_ display: String, lang: String) -> String {
        if zh(lang) { return display.hasSuffix("铺") || display.hasSuffix("店") || display == "钱庄" ? display : display + "铺" }
        return display == "Bank" ? display : display + " shop"
    }

    static func visits(_ n: Int, lang: String = AppLanguage.current) -> String {
        zh(lang) ? "\(n) 次" : (n == 1 ? "1 visit" : "\(n) visits")
    }

    static func numeralZH(_ n: Int) -> String {
        let t = ["零", "一", "两", "三", "四", "五", "六", "七", "八", "九", "十"]
        return (0...10).contains(n) ? t[n] : String(n)
    }

    static func numeralEN(_ n: Int) -> String {
        let t = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return (0...10).contains(n) ? t[n] : String(n)
    }

    // MARK: - 固定的字

    static var cancel: String { L("取消", "Cancel") }
    static var ok: String { L("好", "OK") }
    static var undo: String { L("撤销", "Undo") }
    static var delete: String { L("删除", "Delete") }
    static var byKeeper: String { L("掌柜填的", "BY KEEPER") }
    static var shopInSmall: String { L("SHOP · 进店", "SHOP · ENTER") }
    static var whichPlace: String { L("哪家店", "Which place?") }
    /// 115（只知道我的那份）的 SHOP 一行：「哪家店（可不写）」。
    static var whichPlaceOptional: String { L("哪家店（可不写）", "Which place (optional)") }
    /// 115 空着的 AA 一行（灰字）。
    static func addSplitPlaceholder(_ lang: String = AppLanguage.current) -> String {
        L("补上一共多少、几个人（可不写）", "Add total and head count (optional)", lang)
    }
    static var notePlaceholder: String { L("写一句（可不写，写了多一个章）", "Add a note (optional, +1 stamp)") }
    static var enterAmountFirst: String { L("先输入金额", "Enter an amount first") }
    static var pickShopFirst: String { L("先选一家店", "Pick a shop first") }
    static var logged: String { L("已 记", "LOGGED") }
    /// 泛泛的「卡纸了」。降级（账本库没打开）时这些页上的写入全部被拒，原因只可能是账本打不开 ——
    /// 所以这里直接换成现成的那句；店里付款页、小票的几个弹层都读它，调用点不用动。
    static var paperJam: String {
        LedgerWriteGate.failureLine(otherwise: L("出票口卡纸了，再来一次", "The printer jammed, try again"))
    }
    static var deletedLine: String { L("删了，回执里能撤销", "Deleted. You can undo it in History") }
    /// A6 PHOTO 一行有照片时的值（1.1）。没照片的灰字、〔拍〕〔选〕〔看〕、C10 三颗钮都是 C9 那套现成的（`StickerCopy` / `PhotoAttach`），不在这里重写。
    static func photoValue(_ lang: String = AppLanguage.current) -> String { L("小票照片 · 1 张", "Receipt photo · 1", lang) }
    static var lateTag: String { L("补记", "LATE") }
    static var bigTag: String { L("大额", "BIG") }
    static var onlineWord: String { L("线上", "Online") }
    static var offlineWord: String { L("线下", "In person") }

    // MARK: - 06 掌柜一句（手填）

    /// 「吃饭铺本月 £388 · 12 次，上次是昨天 Nando’s。这家店没定额度，本月电力还剩 £318。付完我给你打小票。」
    /// （UI-SPEC §7 06：看看派没有「本月电力」那句；定了额度说额度还剩多少。）
    @MainActor
    static func shopInLine(shop: TransactionCategory, currency: String, context: ModelContext,
                           now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> STStripPart {
        let facts = KeeperFacts.shopMonth(shopName: shop.name, currency: currency, now: now, context: context)
        let label = shopLabel(shop, lang: lang)
        let total = ReceiptFormat.whole(facts.total, currency)
        var bold: [String] = []
        var text: String
        if facts.visits > 0 {
            bold.append(total)
            text = zh(lang) ? "\(label)本月 \(total) · \(facts.visits) 次"
                            : "\(label) this month: \(total) · \(visits(facts.visits, lang: lang))"
        } else {
            text = zh(lang) ? "\(label)本月还没来过" : "\(label): no visits yet this month"
        }
        if let last = facts.lastDate, let merchant = facts.lastMerchant, facts.visits > 0 {
            let day = ReceiptFormat.relativeDay(last, now: now, lang: lang)
            text += zh(lang) ? "，上次是\(day) \(merchant)" : ", last one \(day) at \(merchant)"
        }
        text += zh(lang) ? "。" : ". "
        let limit = ReceiptRules.code(currency) == ReceiptRules.code(StreetSettings.homeCurrency)
            ? PowerEngine.shopStatus(shopID: shop.id, context: context) : nil
        if let limit {
            let l = ReceiptFormat.whole(limit.limit, currency)
            let left = ReceiptFormat.exact(limit.left, currency)
            text += zh(lang) ? "这家店额度 \(l) · 还剩 \(left)" : "Shop limit \(l) · \(left) left"
        } else {
            text += zh(lang) ? "这家店没定额度" : "No limit on this shop"
        }
        if let power = PowerEngine.status(context: context),
           ReceiptRules.code(power.currencyCode) == ReceiptRules.code(currency) {
            let left = ReceiptFormat.whole(power.left, power.currencyCode)
            bold.append(left)
            text += zh(lang) ? "，本月电力还剩 \(left)" : "; monthly power left: \(left)"
        }
        text += zh(lang) ? "。付完我给你打小票。" : ". Pay and I'll print your receipt."
        return STStripPart(text, bold: bold)
    }

    // MARK: - 07 / 18 掌柜带路（掌柜那句没带过来时的兜底）

    /// 掌柜条带来的草稿，掌柜那句由 `KeeperBridge.keeperLine(for:)` 给；稿图 prepare / 快捷指令交接的草稿没有那一句 ⇒ 这里按草稿拼。
    /// · 07：「「星巴克 32」—— 带你去咖啡铺，店名和时间我填好了，看一眼就付。」
    /// · 18：「「Nando’s 96，四个人 AA」—— 一共 £96，你的那份 £24 记进吃饭铺，电力也只扣 £24；另外三份记成 3 张欠条放进钱庄，谁还了点一下。」
    /// · 没认出店：「金额我填了，店你选。」
    static func draftLine(merchant: String?, amount: Double?, currency: String, shop: TransactionCategory?,
                          aa: AASplitDraft?, powerOn: Bool, fromShortcut: Bool,
                          lang: String = AppLanguage.current) -> STStripPart {
        guard let shop else {
            return STStripPart(L("金额我填了，店你选。", "Amount's in; you pick the shop.", lang))
        }
        let label = shopLabel(shop, lang: lang)
        let who = (merchant ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let number = amount.map { ReceiptFormat.editable($0, currency) } ?? ""
        if let aa, let payer = aa.payerName {
            // 97：「一共 £96，小李先付了。你的那份 £24 记进吃饭铺；另记 1 张欠条：你欠小李 £24。」
            // 115 只知道我的那份：「只记你的那份：£24 进吃饭铺；另记 1 张欠条：你欠小李 £24。」（稿图 115 / i18n-en-6.js）。
            let mine = ReceiptFormat.trimmed(aa.mine, currency)
            let total = ReceiptFormat.trimmed(aa.total, currency)
            if zh(lang) {
                let owe = "你欠\(payer) \(mine)"
                if aa.isShareOnly {
                    return STStripPart("只记你的那份：\(mine) 进\(label)；另记 1 张欠条：\(owe)。", bold: [mine, owe])
                }
                return STStripPart("一共 \(total)，\(payer)先付了。你的那份 \(mine) 记进\(label)；另记 1 张欠条：\(owe)。",
                                   bold: [total, mine, owe])
            }
            let owe = "you owe \(payer) \(mine)"
            if aa.isShareOnly {
                return STStripPart("Only your share: \(mine) goes to \(shopName(shop, lang: lang)), plus 1 IOU: \(owe).", bold: [mine, owe])
            }
            return STStripPart("Total \(total), \(payer) paid first. Your share \(mine) goes to \(shopName(shop, lang: lang)); plus 1 IOU: \(owe).",
                               bold: [total, mine, owe])
        }
        if let aa, aa.people >= 2 {
            let total = ReceiptFormat.trimmed(aa.total, currency)
            let mine = ReceiptFormat.trimmed(aa.mine, currency)
            let n = aa.iouCount
            if zh(lang) {
                let said = "「\(who.isEmpty ? label : who) \(number)，\(numeralZH(aa.people))个人 AA」—— "
                let power = powerOn ? "，电力也只扣 \(mine)" : ""
                return STStripPart("\(said)一共 \(total)，你的那份 \(mine) 记进\(label)\(power)；另外\(numeralZH(n))份记成 \(n) 张欠条放进钱庄，谁还了点一下。",
                                   bold: [total, mine, "钱庄"])
            }
            let said = "\"\(who.isEmpty ? label : who) \(number), split \(numeralEN(aa.people)) ways\": "
            let power = powerOn ? " and power only takes \(mine)" : ""
            let iou = n == 1 ? "1 IOU" : "\(n) IOUs"
            return STStripPart("\(said)total \(total), your share \(mine) goes to \(shopName(shop, lang: lang))\(power); the other \(numeralEN(n)) become \(iou) in the Bank. Tap when someone pays you back.",
                               bold: [total, mine, "Bank"])
        }
        if fromShortcut || who.isEmpty {
            return STStripPart(L("快捷指令带来的这一笔 —— 带你去\(label)，店名和时间我填好了，看一眼就付。",
                                 "From your shortcut: taking you to the \(label). Name and time are filled in; check and pay.", lang),
                               bold: [label])
        }
        return STStripPart(L("「\(who) \(number)」—— 带你去\(label)，店名和时间我填好了，看一眼就付。",
                             "\"\(who) \(number)\": taking you to the \(label). Name and time are filled in; check and pay.", lang),
                           bold: [label])
    }

    /// 掌柜那句（别人给的整句）里该加粗的：店名「…铺」和金额（按出现顺序）。
    static func boldParts(in text: String, shop: TransactionCategory?, lang: String = AppLanguage.current) -> [String] {
        var hits: [(String.Index, String)] = []
        if let shop {
            let label = shopLabel(shop, lang: lang)
            if let r = text.range(of: label) { hits.append((r.lowerBound, label)) }
        }
        if let regex = try? NSRegularExpression(pattern: "[£$€¥][0-9][0-9,]*(\\.[0-9]+)?") {
            let ns = text as NSString
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard let r = Range(m.range, in: text) else { continue }
                hits.append((r.lowerBound, String(text[r])))
            }
        }
        return hits.sorted { $0.0 < $1.0 }.map(\.1)
    }

    // MARK: - 字段的字

    /// 18 屏 AA 一行：「4 人 · 平分 · 我付的」/ "4 people · equal · I paid"。
    /// 别人付的（97）：谁付的挪到下面单独的 PAID 一行，这里只写「4 人 · 平分」/ "4 people · equal"（`payer` 不看）。
    static func aaRow(people: Int, custom: Bool, payerIsMe: Bool, payer: String?, lang: String = AppLanguage.current) -> String {
        if zh(lang) {
            let head = "\(people) 人 · \(custom ? "自定" : "平分")"
            return payerIsMe ? head + " · 我付的" : head
        }
        let head = "\(people) people · \(custom ? "custom" : "equal")"
        return payerIsMe ? head + " · I paid" : head
    }

    /// 97 屏 PAID 一行：「小李付的 · 不是我」/ "Li paid · not me"；名字还空着：「别人付的 · 不是我」/ "someone else paid · not me"。
    static func paidRow(payer: String?, lang: String = AppLanguage.current) -> String {
        let who = (payer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return who.isEmpty
            ? L("别人付的 · 不是我", "someone else paid · not me", lang)
            : L("\(who)付的 · 不是我", "\(who) paid · not me", lang)
    }

    /// 只知道我的那份（F3-12）的 MINE 一行：「我欠小李 £24」/ "I owe Li £24"（金额框里已经是我的那份，不再印「我的 £24」）。
    static func oweOnlyRow(_ mine: Double, payer: String?, currency: String, lang: String = AppLanguage.current) -> String {
        let money = ReceiptFormat.trimmed(mine, currency)
        let who = (payer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = who.isEmpty ? L("付钱的人", "the payer", lang) : who
        return L("我欠\(name) \(money)", "I owe \(name) \(money)", lang)
    }

    /// 18 屏 MINE 一行：「我的 £24 · 别人欠我 £72」；别人付的：「我的 £24 · 我欠 Sam £24」。
    static func mineRow(_ split: AAMath.Split, payerIsMe: Bool, payer: String?, currency: String,
                        lang: String = AppLanguage.current) -> String {
        let mine = ReceiptFormat.trimmed(split.mine, currency)
        if payerIsMe {
            let owed = ReceiptFormat.trimmed(split.owedToMe, currency)
            return L("我的 \(mine) · 别人欠我 \(owed)", "Mine \(mine) · owed to me \(owed)", lang)
        }
        let who = (payer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let name = who.isEmpty ? L("付钱的人", "the payer", lang) : who
        return L("我的 \(mine) · 我欠\(name) \(mine)", "Mine \(mine) · I owe \(name) \(mine)", lang)
    }

    /// 07 屏 LEARN 一行：「以后「星巴克」都记到咖啡铺」/ "Starbucks → Coffee, always"。
    static func learnRow(merchant: String, shop: TransactionCategory, lang: String = AppLanguage.current) -> String {
        L("以后「\(merchant)」都记到\(shopLabel(shop, lang: lang))", "\(merchant) → \(shopName(shop, lang: lang)), always", lang)
    }

    /// 08 小票底下那行小字：「以后「星巴克」→ 咖啡铺」（UI-SPEC §8「掌柜学了一条规则」）。
    static func learnedLine(merchant: String, shopCanonical: String, lang: String = AppLanguage.current) -> String {
        L("以后「\(merchant)」→ \(shopLabel(canonical: shopCanonical, lang: lang))",
          "\(merchant) → \(shopName(canonical: shopCanonical, lang: lang)) from now on", lang)
    }

    // MARK: - 付款钮

    /// 「付款 £32.00 → 咖啡」/「付款 £96 → 吃饭 £24 · 欠条 ×3」/ 钱庄那几种。
    static func payTitle(amount: Double, currency: String, shop: TransactionCategory?, entry: ReceiptEntry,
                         split: AAMath.Split?, payerIsMe: Bool, payer: String?,
                         lang: String = AppLanguage.current) -> String {
        let shopShort = shop.map { shopName($0, lang: lang) } ?? ""
        switch entry {
        case .spend:
            if let split {
                let total = ReceiptFormat.trimmed(amount, currency)
                let mine = ReceiptFormat.trimmed(split.mine, currency)
                if payerIsMe {
                    let n = split.others.count
                    return L("付款 \(total) → \(shopShort) \(mine) · 欠条 ×\(n)", "Pay \(total) → \(shopShort) \(mine) · IOU ×\(n)", lang)
                }
                // 97：「记上 → 吃饭 £24 · 我欠小李 £24」—— 钱还没出去，是「记上」不是「付款」（只知道我的那份同一句）。
                let who = (payer ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                return L("记上 → \(shopShort) \(mine) · 我欠\(who) \(mine)", "Log → \(shopShort) \(mine) · I owe \(who) \(mine)", lang)
            }
            let money = ReceiptFormat.exact(amount, currency)
            return L("付款 \(money) → \(shopShort)", "Pay \(money) → \(shopShort)", lang)
        case .income:
            let money = ReceiptFormat.exact(amount, currency)
            return L("记上 +\(money) → 进账", "Log +\(money) → Income", lang)
        case .lent:
            return L("借出 \(ReceiptFormat.exact(amount, currency)) → 钱庄", "Lend \(ReceiptFormat.exact(amount, currency)) → Bank", lang)
        case .borrowed:
            return L("借入 \(ReceiptFormat.exact(amount, currency)) → 钱庄", "Borrow \(ReceiptFormat.exact(amount, currency)) → Bank", lang)
        case .repaid:
            return L("还了 \(ReceiptFormat.exact(amount, currency)) → 钱庄", "Repay \(ReceiptFormat.exact(amount, currency)) → Bank", lang)
        case .gotBack:
            return L("收到 +\(ReceiptFormat.exact(amount, currency)) → 钱庄", "Got back +\(ReceiptFormat.exact(amount, currency)) → Bank", lang)
        }
    }

    /// 付款钮放不下时的短说法（宽一，`STButton(fitting:)`；从长到短，都只是 `payTitle` 的原句删掉后半截，不造新词）：
    /// 我付的 AA「付款 总额 → 店 我那份 · 欠条 ×N」→「付款 总额 → 店 我那份」→「付款 总额」；别人付的「记上 → 店 我那份 · 我欠某某 我那份」→「记上 → 店 我那份」→「记上 我那份」；
    /// 普通一笔「付款 金额 → 店」→「付款 金额」；钱庄那几种去掉「→ 钱庄 / 进账」。
    static func payTitleShorter(amount: Double, currency: String, shop: TransactionCategory?, entry: ReceiptEntry,
                                split: AAMath.Split?, payerIsMe: Bool, payer: String?,
                                lang: String = AppLanguage.current) -> [String] {
        let shopShort = shop.map { shopName($0, lang: lang) } ?? ""
        switch entry {
        case .spend:
            if let split {
                let total = ReceiptFormat.trimmed(amount, currency)
                let mine = ReceiptFormat.trimmed(split.mine, currency)
                if payerIsMe {
                    return [L("付款 \(total) → \(shopShort) \(mine)", "Pay \(total) → \(shopShort) \(mine)", lang),
                            L("付款 \(total)", "Pay \(total)", lang)]
                }
                return [L("记上 → \(shopShort) \(mine)", "Log → \(shopShort) \(mine)", lang),
                        L("记上 \(mine)", "Log \(mine)", lang)]
            }
            let money = ReceiptFormat.exact(amount, currency)
            return [L("付款 \(money)", "Pay \(money)", lang)]
        case .income:
            return [L("记上 +\(ReceiptFormat.exact(amount, currency))", "Log +\(ReceiptFormat.exact(amount, currency))", lang)]
        case .lent:
            return [L("借出 \(ReceiptFormat.exact(amount, currency))", "Lend \(ReceiptFormat.exact(amount, currency))", lang)]
        case .borrowed:
            return [L("借入 \(ReceiptFormat.exact(amount, currency))", "Borrow \(ReceiptFormat.exact(amount, currency))", lang)]
        case .repaid:
            return [L("还了 \(ReceiptFormat.exact(amount, currency))", "Repay \(ReceiptFormat.exact(amount, currency))", lang)]
        case .gotBack:
            return [L("收到 +\(ReceiptFormat.exact(amount, currency))", "Got back +\(ReceiptFormat.exact(amount, currency))", lang)]
        }
    }

    // MARK: - 小票上的字

    /// 小票行下面那行小字：「咖啡 · 下午和同事」（08 / 19 打出来的小票）。
    static func rowSub(shopCanonical: String, note: String?, extra: [String] = [], lang: String = AppLanguage.current) -> String {
        var parts = [shopName(canonical: shopCanonical, lang: lang)]
        if let note = TransactionManager.normalizedNote(note) { parts.append(note) }
        parts.append(contentsOf: extra)
        return parts.joined(separator: " · ")
    }

    /// 贴纸的说明（64 屏）。
    static func stickerSub(_ s: Sticker, lang: String = AppLanguage.current) -> String {
        switch s {
        case .tax: return L("报税用 · 进鞋盒", "for tax · into the Shoebox", lang)
        case .warranty: return L("有保修 · 进保修柜", "has a warranty · into Warranties", lang)
        case .online: return L("不上地图", "off the map", lang)
        case .aa: return L("拆成欠条 → 钱庄", "split into IOUs → Bank", lang)
        case .claim: return L("垫付的 → 钱庄", "paid for work → Bank", lang)
        case .refund: return L("绿色 +", "green +", lang)
        }
    }
}

//
//  ShopConsequences.swift
//  finance · v7 U5 店
//
//  30 合并、34 关店那两张「后果单子」（STReceipt 的 kv 行）。数字全部来自 `ShopsEngine.mergePreview / closePreview`
//  （判据与真落库是同一份 `shopReferences`：单子说的就是真做的），文案照 screens.html 30 / 34 + 词典 i18n-en-2。
//
//  与稿图的出入（写在 U5-NOTES ③）：
//  · 「小票 N 张」印的是**全部时间**会搬走 / 留着的张数（`receiptCount`）——合并真的把这家店所有的小票搬过去，
//    稿图那个 10 是本月的张数，印本月的数等于少说了要搬的。
//  · 掌柜那一行：规则多于两条时说「等 N 个商家」（稿图只举两个，夹具咖啡铺有三条：星巴克 · Pret · Costa）。
//

import Foundation
import SwiftData

enum ShopConsequences {

    /// 单子上的一行：左粗字、右等宽。
    struct Line: Hashable {
        var key: String
        var value: String
    }

    // MARK: - 30 合并

    /// 纯函数版（单测直接喂数）。名字是屏上印的名字（默认店已按语言翻好）。
    static func forMerge(source: String, target: String, receiptCount: Int,
                         targetPeriodTotal: Double, targetPeriodVisits: Int,
                         voidedLimit: Double?, targetLimit: Double?,
                         merchants: [String], templateCount: Int,
                         currency: String, lang: String = AppLanguage.current) -> [Line] {
        let zh = lang.hasPrefix("zh")
        let srcPu = ShopCopy.pu(source, lang: lang), dstPu = ShopCopy.pu(target, lang: lang)
        var lines: [Line] = []
        lines.append(Line(key: L("小票", "Receipts", lang),
                          value: L("\(receiptCount) 张搬进\(dstPu)，一张不丢", "\(receiptCount) move into \(target), none lost", lang)))
        let total = ShopMoney.trimmed(targetPeriodTotal, currency)
        lines.append(Line(key: L("这个月", "This month", lang),
                          value: L("\(dstPu)变成 \(total) · \(targetPeriodVisits) 次",
                                   "\(target) becomes \(total) · \(ShopCopy.visits(targetPeriodVisits, lang: lang))", lang)))
        lines.append(Line(key: L("额度", "Limit", lang),
                          value: limitText(source: source, target: target, voided: voidedLimit, kept: targetLimit,
                                           currency: currency, lang: lang)))
        lines.append(Line(key: L("掌柜", "Keeper", lang),
                          value: mergeKeeperText(target: target, merchants: merchants, lang: lang)))
        if templateCount > 0 {
            lines.append(Line(key: L("账单", "Bills", lang),
                              value: L("\(templateCount) 条以后打进\(dstPu)",
                                       "\(templateCount) now print into \(target)", lang)))
        }
        lines.append(Line(key: L("招牌", "Sign", lang),
                          value: L("\(srcPu)关门，街上少一家", "\(source) closes, one shop fewer on the street", lang)))
        lines.append(Line(key: zh ? "目录 · 章" : "Catalog · stamps", value: L("一个不动", "untouched", lang)))
        return lines
    }

    /// 从库里取数（`ShopsEngine.mergePreview`）。
    static func forMerge(_ source: TransactionCategory, into target: TransactionCategory,
                         context: ModelContext, lang: String = AppLanguage.current) -> [Line] {
        let p = ShopsEngine.mergePreview(source, into: target, context: context)
        return forMerge(source: ShopCopy.name(source, lang: lang), target: ShopCopy.name(target, lang: lang),
                        receiptCount: p.receiptCount, targetPeriodTotal: p.targetPeriodTotal,
                        targetPeriodVisits: p.targetPeriodVisits, voidedLimit: p.voidedLimit,
                        targetLimit: p.targetLimit, merchants: p.redirectedMerchants,
                        templateCount: p.templateCount, currency: ShopMoney.home, lang: lang)
    }

    // MARK: - 34 关店

    /// 纯函数版。`redirectTo` = 规则改指向的那家（nil = 没有别的店可指，规则不动）。
    static func forClose(shop: String, receiptCount: Int, limit: Double?, merchants: [String],
                         redirectTo: String?, templateCount: Int, slots: Int,
                         currency: String, lang: String = AppLanguage.current) -> [Line] {
        let shopPu = ShopCopy.pu(shop, lang: lang)
        var lines: [Line] = []
        lines.append(Line(key: L("小票", "Receipts", lang),
                          value: L("\(receiptCount) 张留着，搜得到，月结单里还列",
                                   "\(receiptCount) kept, searchable, still on statements", lang)))
        if let limit {
            let text = ShopMoney.trimmed(limit, currency)
            lines.append(Line(key: L("额度", "Limit", lang), value: L("\(text) 作废", "\(text) dropped", lang)))
        }
        lines.append(Line(key: L("掌柜", "Keeper", lang),
                          value: closeKeeperText(merchants: merchants, redirectTo: redirectTo, lang: lang)))
        lines.append(Line(key: L("街上", "Street", lang),
                          value: L("少一家，\(slots) 个位置上的东西不动", "one shop fewer; the \(slots) spots stay as they are", lang)))
        if templateCount > 0 {
            lines.append(Line(key: L("账单", "Bills", lang),
                              value: L("\(templateCount) 条照常打小票，记在\(shopPu)里",
                                       "\(templateCount) keep printing into \(shop)", lang)))
        }
        lines.append(Line(key: L("再开", "Reopen", lang),
                          value: L("设置 → 店 → 关掉的店，随时", "Settings → Shops → Closed, any time", lang)))
        return lines
    }

    /// 从库里取数（`ShopsEngine.closePreview` + `suggestedTarget`）。
    static func forClose(_ shop: TransactionCategory, redirectTo target: TransactionCategory?,
                         context: ModelContext, lang: String = AppLanguage.current) -> [Line] {
        let p = ShopsEngine.closePreview(shop, context: context)
        return forClose(shop: ShopCopy.name(shop, lang: lang), receiptCount: p.receiptCount, limit: p.limit,
                        merchants: p.ruleMerchants, redirectTo: target.map { ShopCopy.name($0, lang: lang) },
                        templateCount: p.templateCount, slots: StreetSlot.allCases.count,
                        currency: ShopMoney.home, lang: lang)
    }

    // MARK: - 内部

    private static func limitText(source: String, target: String, voided: Double?, kept: Double?,
                                  currency: String, lang: String) -> String {
        let srcPu = ShopCopy.pu(source, lang: lang), dstPu = ShopCopy.pu(target, lang: lang)
        switch (voided, kept) {
        case let (v?, nil):
            let t = ShopMoney.trimmed(v, currency)
            return L("\(srcPu)的 \(t) 作废；\(dstPu)没定额度", "\(source)'s \(t) is dropped; \(target) has no limit", lang)
        case let (v?, k?):
            let t = ShopMoney.trimmed(v, currency), u = ShopMoney.trimmed(k, currency)
            return L("\(srcPu)的 \(t) 作废；\(dstPu)的 \(u) 照旧", "\(source)'s \(t) is dropped; \(target) keeps its \(u)", lang)
        case let (nil, k?):
            let u = ShopMoney.trimmed(k, currency)
            return L("\(srcPu)没定额度；\(dstPu)的 \(u) 照旧", "\(source) had no limit; \(target) keeps its \(u)", lang)
        case (nil, nil):
            return L("两家都没定额度", "neither shop has a limit", lang)
        }
    }

    /// 「以后「星巴克」「Pret」归吃饭铺」（最多举两个；多出来的说「等 N 个商家」）。
    private static func mergeKeeperText(target: String, merchants: [String], lang: String) -> String {
        let dstPu = ShopCopy.pu(target, lang: lang)
        guard !merchants.isEmpty else {
            return L("没有要改指向的规则", "no rules to redirect", lang)
        }
        let shown = Array(merchants.prefix(2))
        if lang.hasPrefix("zh") {
            let names = shown.map { "「\($0)」" }.joined()
            let more = merchants.count > shown.count ? "等 \(merchants.count) 个商家" : ""
            return "以后\(names)\(more)归\(dstPu)"
        }
        let names = shown.map { "\"\($0)\"" }
        let extra = merchants.count - shown.count
        let list: String
        if extra > 0 {
            list = names.joined(separator: ", ") + " and \(extra) more"
        } else {
            list = names.joined(separator: " and ")
        }
        return "\(list) now go\(merchants.count == 1 ? "es" : "") to \(target)"
    }

    /// 「「星巴克」以后归吃饭铺（可改）」（只举用得最多的那一个；多的说「等 N 个商家」）。
    private static func closeKeeperText(merchants: [String], redirectTo: String?, lang: String) -> String {
        guard let first = merchants.first else {
            return L("没有规则指着它", "no rules point here", lang)
        }
        let extra = merchants.count - 1
        guard let redirectTo else {
            return lang.hasPrefix("zh")
                ? "「\(first)」\(extra > 0 ? "等 \(merchants.count) 个商家" : "")以后掌柜重新猜"
                : "\"\(first)\"\(extra > 0 ? " and \(extra) more get" : " gets") guessed afresh"
        }
        if lang.hasPrefix("zh") {
            return "「\(first)」\(extra > 0 ? "等 \(merchants.count) 个商家" : "")以后归\(ShopCopy.pu(redirectTo, lang: lang))（可改）"
        }
        return extra > 0
            ? "\"\(first)\" and \(extra) more go to \(redirectTo) from now on (changeable)"
            : "\"\(first)\" goes to \(redirectTo) from now on (changeable)"
    }
}

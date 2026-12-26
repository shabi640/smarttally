//
//  KeeperCloudDraftRules.swift
//  finance · v7 AI 接口批第四轮 · W13 跟进：联网那条路出草稿的四处（docs/v7/ai/W13-NOTES.md 第 2–5 节）
//  ⚠️ 第四轮 W14（RULINGS H4-104）起联网出草稿那几个函数已走不到（引擎 `.cloud` 不再问模型）；`explicitShop` 照旧在用（工具 `propose_receipt`），⛔ 别删。其余这一批不删。
//
//  评测会话逐张读回放的草稿卡（docs/v7/ai/win/data/mac-extract-replay-{44,102}-20261114.jsonl）之后提的四处，都只在联网那只引擎
//  （`KeeperEngine` 的 `.cloud`）出草稿那一段用；没联网那条路一个字不变。判据都在这里（纯函数、可单测），引擎那头只是接线。
//  ⛔ 不改 `KeeperRules*.swift`（别的单元在改）：只调用它现成的函数。
//

import Foundation

enum KeeperCloudDraftRules {

    // MARK: ① 商户

    /// 联网时草稿的商户：
    /// 1. 1.0 那五道闸放过来的（`lsdMerchant`）照用；
    /// 2. 抽取给了商户、却因为它就是一家店的名字被 1.0 拿去定了店、商户那一格清掉的（「protein shake at Gym」的「Gym」、
    ///    「coffee at 3pm」的「coffee」）⇒ 商户照样留着它（要在原话里按词出现，⛔ 不收原话里没有的字）；
    /// 3. 抽取说没有商户 ⇒ 兜底（`KeeperRules.merchantFallback`，原样调用）切出来的那段**短而且像个名字**才用（`looksLikeName`），
    ///    带钟点 / 日子 / 介词短语 / 数量单位的长串宁可留空。
    static func merchant(lsdMerchant: String?, extracted: String?, text: String, shops: [KeeperRules.ShopName]) -> String? {
        if let lsdMerchant { return lsdMerchant }
        if let raw = extracted?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
           isShopName(raw, shops: shops), occurs(raw, in: text) {
            return raw
        }
        guard let fallback = KeeperRules.merchantFallback(text), looksLikeName(fallback) else { return nil }
        return fallback
    }

    /// 「短而且像个名字」：兜底切出来的那段能不能当商户（正反例表钉在 W13FollowUpTests.nameLikeTable）。
    /// ✅「午饭」「电费」「晚饭」「water bill」「Lunch」「Pizza」；❌「in London」「taxi home at Midnight」「打车 18 公里一共」
    /// 「lunch at 12:30 for」「Lunch the day after」「coffee at 3pm」。
    /// 判据（都过才算）：没有数字；不带钟点 / 日子的词；不带英文介词、冠词这类虚词（名字里不会有，介词短语里一定有）；
    /// 不带中文的数量 / 总计词；拉丁字母的最多三个词、整段最多 12 个字。
    static func looksLikeName(_ candidate: String) -> Bool {
        let s = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, s.count <= 12, s.contains(where: { $0.isLetter }) else { return false }
        guard !s.contains(where: { $0.isNumber }) else { return false }
        guard s.split(separator: " ").count <= 3 else { return false }
        if KeeperRules.hit(#"(?i)\b(?:am|pm|midnight|noon|morning|afternoon|evening|night|tonight|day|days|week|weeks|month|months|year|after|before|ago|yesterday|today|tomorrow|o'clock)\b"#, s) {
            return false
        }
        if KeeperRules.hit(#"(?i)\b(?:in|at|on|for|from|to|with|by|of|the|a|an|per|each|every|via|into|around|about|then|and)\b"#, s) {
            return false
        }
        if KeeperRules.hit(#"(?:一共|总共|合计|每|公里|千米|公斤|小时|分钟|点钟)"#, s) { return false }
        return true
    }

    // MARK: ② 店

    /// 用户这句原话**明说**记到哪家店了吗 —— 掌柜引擎（联网出草稿，`KeeperEngine.makeDraft`）与工具路线（`propose_receipt` 的 `shop`，
    /// `AssistantReceiptProposal.userNamed`）共用这一个判法（第四轮 W13 第二条补充）。回明说的那家店的规范名；没明说 = nil。
    /// 算明说的只有四种（正反例表钉在 `W13ShopNamingTests.explicitShopTable`）：
    /// ① 中文动词 + 店：「记到 / 记在 / 记进 / 记入 / 放到 / 放在 / 放进 / 算到 / 算在 / 算进 / 归到 / 归在 / 归入 / 挪到 / 移到 / 换到 / 改到」后面紧跟店名
    ///   （中文名或英文名，可带「铺 / 店」）：「上周五午饭 30，记到买买」；
    /// ② 英文动词短语：「put / file / move / log / add / record + (it / this / that / them) + in / into / under / to + (the) + 店 (+ shop)」：
    ///   「cinema 11, put it in Other」；
    /// ③ 直接说出**整店名**：`ShopName.spellings` 里带「铺」的那一种（「咖啡铺」）与带「 shop」的那几种（「Coffee shop」）。
    ///   ⚠️ 带「店」的那一种（「咖啡店」）不算：「楼下咖啡店」「面包店」多半是商户 / 店的种类，不是在点这家铺子。
    /// ④（合流后补，总控定）句末的「in / to / into / under + (the) + 店名 (+ shop)」，后面只剩句末标点：「Starbucks 4.5 in Food」（只认拉丁字母的店名，中文不加新说法）。
    /// 不算的：句里只是出现了店名那个词（coffee、home、food、咖啡、吃饭）；介词后面不是店名、或店名后面还有词 / 金额（「taxi to Home 25」「lunch in Food court 12」）。
    /// `merchant`：先把原话里的商户名抹掉再找（「W3 Coffee Club」里的 Coffee 不算）。
    static func explicitShop(_ text: String, shops: [KeeperRules.ShopName], merchant: String? = nil) -> String? {
        var said = text
        if let merchant, !merchant.isEmpty { said = said.replacingOccurrences(of: merchant, with: " ", options: .caseInsensitive) }
        var best: (canonical: String, length: Int)?
        func consider(_ shop: KeeperRules.ShopName, _ length: Int) {
            if best == nil || length > best!.length { best = (shop.canonical, length) }
        }
        let zhVerbs = #"(?:记到|记在|记进|记入|放到|放在|放进|算到|算在|算进|归到|归在|归入|挪到|移到|换到|改到)\s*"#
        let enVerbs = #"\b(?:put|file|move|log|add|record)\s+(?:(?:it|this|that|them)\s+)?(?:in|into|under|to)\s+(?:the\s+)?"#
        for shop in shops {
            for name in Set([shop.zh, shop.canonical, shop.en]) where !name.isEmpty {
                let quoted = NSRegularExpression.escapedPattern(for: name)
                let latin = name.unicodeScalars.allSatisfy { $0.isASCII }
                let tail = latin ? #"(?:\s+shop)?\b"# : #"(?:铺|店)?"#
                if KeeperRules.hit(zhVerbs + quoted + tail, said) || KeeperRules.hit(enVerbs + quoted + tail, said) {
                    consider(shop, name.count)
                }
                // ④（合流后补）句末的「in / to / into / under + (the) + 店名 (+ shop)」，后面只剩句末标点：「Starbucks 4.5 in Food」。
                // 介词后面不是店名（「spent 40 in London」）、店名后面还有词或金额（「taxi to Home 25」「lunch in Food court 12」）不算。
                if latin, KeeperRules.hit(#"\b(?:in|to|into|under)\s+(?:the\s+)?"# + quoted + #"(?:\s+shop)?\s*[.!?。！？]*\s*$"#, said) {
                    consider(shop, name.count)
                }
            }
            for whole in shop.spellings where whole.hasSuffix("铺") || whole.lowercased().hasSuffix(" shop") {
                let quoted = NSRegularExpression.escapedPattern(for: whole)
                let pattern = whole.unicodeScalars.allSatisfy { $0.isASCII } ? #"\b"# + quoted + #"\b"# : quoted
                if KeeperRules.hit(pattern, said) { consider(shop, whole.count) }
            }
        }
        return best?.canonical
    }

    /// 引擎那头的问法（只要知道「明说了没有」）。
    static func namesShopExplicitly(_ text: String, shops: [KeeperRules.ShopName]) -> Bool {
        explicitShop(text, shops: shops) != nil
    }

    // MARK: ③ 币种

    /// 跟历史的那个币种要不要放弃：句里的金额带小数、而那个币种没有小数位（日元、韩元…`MoneyRounding.minorUnits` == 0）⇒ 不跟，用说的。
    /// 只管「跟了历史」那一种（`followed != said`）；说了币种的、元 = 人民币的那条不经这里。
    static func dropsHistoryCurrency(followed: String, said: String, amount: Double?) -> Bool {
        guard followed.uppercased() != said.uppercased(), let amount, amount != amount.rounded() else { return false }
        return MoneyRounding.minorUnits(followed) == 0
    }

    // MARK: ④ 补金额的钥匙

    /// 联网时「补金额」那条路（`logReply` 的 `outgoing`）开不开：只有抽取明说 purchase / split_even、而且句里恰好一个像钱的数。
    /// 没有这一格 / 别的类 ⇒ 关着（同改前：交工具循环）。
    static func shapeOpensAmountFill(_ vote: KeeperShapeVote?, parseText: String) -> Bool {
        guard let vote, vote.shape == .purchase || vote.shape == .splitEven else { return false }
        return KeeperRules.singleAmount(parseText) != nil
    }

    // MARK: 小工具

    static func isShopName(_ name: String, shops: [KeeperRules.ShopName]) -> Bool {
        let key = ShopNaming.foldKey(name)
        return shops.contains { $0.spellings.contains { ShopNaming.foldKey($0) == key } }
    }

    static func occurs(_ name: String, in text: String) -> Bool {
        if name.unicodeScalars.allSatisfy({ $0.isASCII }) {
            return LedgerSentenceRules.occursAsWord(name, in: text, boundary: .latinLetters)
        }
        return text.contains(name)
    }
}

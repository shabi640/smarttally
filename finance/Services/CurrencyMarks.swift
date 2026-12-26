//
//  CurrencyMarks.swift
//  finance
//
//  **全 App 唯一一份「货币记号 → ISO 码」判据表**，外加它唯一那套扫描机制。
//
//  ⛔ **别抄副本。** 这张表在本文件出现之前是**两份手写清单** ——
//  `DraftAudit.currencySymbolMap`（识别链路）与 `WalletAmountParser.unambiguousMarks`
//  （钱包自动化）。两份都在改，于是照例漂移了；漂移的代价是**静默错账**：
//    · 钱包侧认得 `SG$`，识别侧不认 → `SG$1,234.50` 在识别侧判成 **USD**；
//    · 钱包侧认得 `₹ ₪ ₫ ₱ ฿ ₺ ₴ ₦ ₸` 九个单字形，识别侧不认 → 那些页面**零币种证据**
//      （而同文件的 `lineLooksMonetary` 早就认得这九个字形 —— 一个文件里的第三份副本）。
//  ⚠️ `SG$` 那条与 `4fc1bad` 刚修掉的 `CA$` → AUD 是**同一个机制**：
//  匹配是「长记号优先 + 吃掉已匹配的部分」的子串扫描，一个**缺席**的长记号会被自己的
//  后缀（乃至表尾的裸 `$`）捞走，而且是判成 `certain = true` —— 全链路唯一能把币种疑点
//  全部压光的状态。**缺席比缺席看起来更贵。**
//
//  → 所以判据现在只写一份：**无歧义记号住在这里**，两个消费点各自只保留一份
//    **显式命名**的方向扩展（`DraftAudit.ambiguousFallbacks` / `WalletAmountParser`
//    的 `formattedOnlyMarks`），⛔ **不共享暗含方向的实现** ——
//    两条路对「拿不准的记号」的纪律正好相反，见那两处各自的注释。
//
//  ⚠️ 纯 Foundation：零 UI、零 SwiftData、零 FoundationModels ——
//  两个消费点都要求能在 Mac 上离线单测（`DraftAudit` 文件头那条承诺）。
//

import Foundation

enum CurrencyMarks {

    /// 无歧义货币记号 → ISO 4217 码。**任何消费点都可以直接采信**。
    ///
    /// ⚠️ **加一档时，比它长的那个必须同时在表里** —— 这是 `4fc1bad` 写下的纪律，
    /// 而它自己就漏了三档，本轮实测（`Locale.availableIdentifiers` × ISO 4217 全表、
    /// 本机 Foundation 渲染）逐条抓出来的：
    ///   · `EC$`（东加勒比元，**256 个区域**都这么渲染，安提瓜/圣卢西亚/格林纳达…）
    ///     里含 `C$` → 缺席时判成 **CAD**；
    ///   · `WS$`（萨摩亚塔拉，en_WS）与 `BS$`（巴哈马元，sv 系）里含 `S$` → 判成 **SGD**；
    ///   · `SG$` 里一个短记号都不含 → 退到表尾裸 `$` → 判成 **USD**。
    ///
    /// ⚠️ **两条「其实有歧义、但历轮一贯这么判」的例外，如实记在这里，别当没看见**：
    ///   · `£` 在直布罗陀 / 福克兰 / 圣赫勒拿 / 南苏丹（GIP/FKP/SHP/SSP）也是法定印法 ——
    ///     那几处的钞票就是印 `£`，字形上没有任何可用信号，两侧一贯判 GBP，本轮不动；
    ///   · `C$` 在尼加拉瓜是科多巴（NIO，es_NI 实测），这里判 CAD。
    ///     同理无字形信号可用；真要分开得靠页面地区证据（`DraftAudit.regionTLDCurrency`）。
    static let unambiguous: [(mark: String, iso: String)] = [
        // 复合美元记号。前缀式（en/zh 区域 `CA$1,234.50`）与后缀式（de/fr 区域
        // `1.234,50 CA$`）是同一个串，子串扫描两边通吃。
        ("US$", "USD"), ("HK$", "HKD"), ("NT$", "TWD"), ("CA$", "CAD"), ("AU$", "AUD"),
        ("NZ$", "NZD"), ("MX$", "MXN"), ("SG$", "SGD"),
        ("EC$", "XCD"), ("WS$", "WST"), ("BS$", "BSD"),
        // ⭐ AW3 ⑩（2026-10-31，AW2.2 交出来的第 1 条）：用户手打的三个四字母记号。按「缺席的长记号会被自己的后缀捞走」那条纪律补：
        //   `AUS$` 缺席时被它的后缀 `US$` 捞走 ⇒「lunch AUS$20」记成 **USD**；`CDN$` / `CAN$` 里一个短记号都不含 ⇒ 落主币种。
        //   `scan` 按长度倒序匹配，四个字母的这三条先于 `US$` / `CA$` / `C$` 判，既有记号一条没动。
        ("AUS$", "AUD"), ("CDN$", "CAD"), ("CAN$", "CAD"),
        ("A$", "AUD"), ("C$", "CAD"), ("R$", "BRL"), ("S$", "SGD"),
        // 复合日元 / 人民币记号（裸 `¥` 的归属是**有歧义**的，不在这张表里）。
        ("JP¥", "JPY"), ("CN¥", "CNY"),
        // 单字形：非拉丁字形，一符一币，零撞形风险（同 `DraftAudit.lineLooksMonetary`
        // 里那一串的理由 —— 它们不可能出现在英文单词中间）。
        ("£", "GBP"), ("€", "EUR"),
        ("₩", "KRW"), ("₹", "INR"), ("₪", "ILS"), ("₫", "VND"), ("₱", "PHP"),
        ("฿", "THB"), ("₺", "TRY"), ("₽", "RUB"), ("₴", "UAH"), ("₦", "NGN"), ("₸", "KZT"),
    ]

    /// **全 ASCII 拉丁字母**的记号要走词边界匹配，其余记号逐字节 `contains`。
    ///
    /// 为什么必须分这一档：`contains` 没有任何边界判定，而两张表合起来
    /// （`unambiguous` + `DraftAudit.ambiguousFallbacks`）今天恰好有**一条**全 ASCII
    /// 字母的记号 —— `CHF`。于是任何含大写子串 `CHF` 的 OCR 文本都被判出瑞郎，且因为
    /// 「唯一符号」走 `decideCurrency` 分支①拿到 `certain = true`，**币种段一条疑点都不亮、
    /// 正确币种连一键候选都进不去**。实测中招的全是德语小票的日常商品行：
    /// `NACHFÜLLPACK` / `FISCHFILET` / `DURCHFAHRT` / `BEACHFRONT` / `BUCHFÜHRUNG`。
    /// 这正是本仓反复复发的「字母词过词边界」失效模式在识别链路上的那一份
    /// （PROJECT.md 里同族的前几次已各自结清，识别链路这一份此前从未修过）。
    ///
    /// ⚠️ 判据**逐字照 `WalletAmountParser.swift:197` 那条母本**（`(?<![A-Za-z])…(?![A-Za-z])`，
    /// 它本来就是为 CHF 写的）：不能用 `\b` —— 数字也算词字符，`\b` 会把 `CHF12.50`
    /// 这种符号紧邻数字的合法形态拒掉。边界只认 **ASCII 字母**，数字/空白/标点都算边界。
    ///
    /// ⛔ **只对字母端生效，`$` / `£` / `€` 那些记号一寸不动**。把边界推广到 `$` 会伤到
    /// `TOTAL$50.00` / `VAT£2.50` 这类 OCR 丢空格的**真形态** —— 那正是法语后置 `$CA` 家族那条边界
    /// 的另一条修法会付的代价（2026-10-01 用户按 PLAN-decisions M6 接受为已知边界；原登记在清理前
    /// PROJECT.md §5「多币种折算」那一格），⛔ 别顺手并进来。对 `CHF` 这种纯字母记号则几乎零代价：
    /// 唯一会掉的形态是三字母码**紧贴 ASCII 字母**（`TOTALCHF24.50` 这种标签直接粘上来的），
    /// 而 `TOTAL CHF 24.50` / `24.50 CHF` / `CHF24.50` / `CHF 1'234.50` 实测全部照旧命中
    /// —— 三字母码几乎总带分隔符，这比对 `$` 加边界便宜一整档。
    private static func letterBoundedPattern(_ mark: String) -> String? {
        guard !mark.isEmpty, mark.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return "(?<![A-Za-z])\(mark)(?![A-Za-z])"
    }

    /// 子串扫描：**长记号优先，并吃掉已匹配的部分**。
    ///
    /// ⚠️ 「吃掉」这一步不能省：`HK$711.50` 里既有 `HK$` 又有 `$`，
    /// 逐个 `contains` 会同时判出 HKD 和 USD —— 凭空多出一个币种，
    /// 「一张截图只有一种币种」这个强约束就用不上了。
    ///
    /// ⚠️ **同长记号之间按表内顺序**（`enumerated()` 的下标做次级键）：
    /// `sorted(by:)` 在 Swift 里**不保证稳定**，而返回值的**顺序是有消费点的**
    /// （`DraftAudit.heuristicDraft` 取 `.first`）—— 不钉死次级键的话，
    /// 「一页里 £ 和 € 并存时谁排第一」会变成一个跟标准库实现走的隐式行为。
    ///
    /// ⚠️ 全字母记号的命中与「吃掉」都走 `letterBoundedPattern`（理由在那个函数上），
    /// 两步用的是**同一个判据** —— 命中判据与吃掉判据分家的话，`CHF` 会被判出来、
    /// 却留在 `remaining` 里再被后面的短记号扫一遍。
    ///
    /// - Returns: 命中的 ISO 码，按上述顺序、已去重。
    static func scan(_ text: String, table: [(mark: String, iso: String)]) -> [String] {
        let ordered = table.enumerated()
            .sorted { a, b in
                a.element.mark.count == b.element.mark.count
                    ? a.offset < b.offset                       // 同长 → 表内顺序（次级键，别删）
                    : a.element.mark.count > b.element.mark.count
            }
            .map(\.element)

        var remaining = text
        var out: [String] = []
        for (mark, iso) in ordered {
            let bounded = letterBoundedPattern(mark)
            let hit = bounded.map { remaining.icuRange(of: $0, options: .regularExpression) != nil }
                ?? remaining.contains(mark)
            guard hit else { continue }
            remaining = bounded.map {
                remaining.icuReplacingOccurrences(of: $0, with: " ", options: .regularExpression)
            } ?? remaining.replacingOccurrences(of: mark, with: " ")
            if !out.contains(iso) { out.append(iso) }
        }
        return out
    }
}

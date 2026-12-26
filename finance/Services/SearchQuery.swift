//
//  SearchQuery.swift
//  finance
//
//  搜索框的**组合查询**核（纯 Foundation，零 SwiftUI / 零 SwiftData）。
//
//  为什么存在：搜索框此前把整串输入当**一个**字符串用 —— 「18 amazon」去 merchant 里
//  找子串「18 amazon」，永远查无此人；用户脑子里的那句话（「那笔十八块的亚马逊」）
//  在这个框里根本表达不出来。人记账时记得的从来不是一个维度，而是**两三个碎片**：
//  一个数、一个店名、一个月份。这个文件把输入切成 token，让这些碎片能同时说出口。
//
//  语义（就三条，别再加第四条）：
//  · **空白切 token**；
//  · **token 之间 AND** —— 每个碎片都得对上，越说越窄，符合人对搜索的直觉；
//  · **token 内多解释 OR** —— 「2026」可能是钱也可能是年份，我们不猜，两边都认。
//
//  一个 token 的候选解释（任一命中即该 token 成立）：
//  · 文字：商户 contains 或 分类 contains 或 **备注 contains**（`localizedStandardContains`，
//    与现状同一个 API）；备注这一维 2026-08-17 随数据库 V4 加入 —— 用户写下
//    「报销」两个字之后，最自然的找账方式就是搜那两个字；
//  · 金额：能解析成非负数就交给 `AmountSearch`（区间宽度随小数位、原币 ∪ 折算显示值、
//    退款按绝对值）—— **数学一行都不在这里重写**，那套口径只有一个来源；
//  · 月份名：en 全称/三字母缩写、zh「8月」「八月」→ 交易日期的月份 == 它（**任意年份**）；
//  · 年份：2000~2099 的四位整数 → 交易日期的年份 == 它（金额解释同时保留）。
//
//  ⚠️ **单 token 的既有两条解释（金额 + 文字）逐字节沿用现状**：切 token 后单 token 的
//  `raw` 恒等于今天的 `searchText`（父视图已 trim），逗号折点号也是逐 token 做的
//  —— 一个 token 没有空白，与今天「整串替换」的结果一模一样。月份/年份是**新增的 OR
//  支路**，只会让命中集变大，不会让任何一行消失。整个改动对结果集是**单调的**
//  （只增不减），这是零回归的结构性保证，不是靠逐条比对。
//
//  ⚠️ 月份表是**写死的双语常量**，不走 `appLocale` / `DateFormatter.monthSymbols`：
//  搜索语法不是文案。跟着语言开关走的话，同一句「aug tesco」在用户把界面切成中文的
//  那一刻就失效了 —— 而他并没有改变自己怎么打字。en 与 zh 两套永远同时有效。
//
//  诚实纪律（沿用 `AmountSearch` 文件头，一字不改）：折算匹配只在汇率表可用 + 币种在
//  候选窗口内时发生；月份/年份按**交易日期** `date`（不是 `createdAt` —— 用户说「八月那笔」
//  指的是消费发生的八月，不是他补记的那天）；永不合并币种。
//
//  ── 两层结构（沿用 `AmountSearch` 那套）────────────────────────────────────
//  · 谓词层：`predicateHints` 给一组标量，谓词只需要是真结果集的**超集**，松一点无妨；
//  · 内存层：`matches(merchant:category:amount:currency:date:note:)` 逐 token AND 精确收口，
//    屏幕口径以它为准。
//
//  谓词层为什么是「**一个**锚 token 的净」而不是「全部 token 的并集」：AND 语义下
//  `结果 ⊆ 任一 token 的命中集`，所以任取一个 token 的净就已经是合法超集；取并集反而
//  把网撑大（「18 amazon」的并集要捞回所有含「18」的行）。锚按选择性挑：
//  纯文字 > 金额 > 年份 > 月份 —— 「18 amazon」锚在 amazon，「200 august」锚在 200，
//  「8月 tesco」锚在 tesco。
//
//  ⛔ **为什么月份不进谓词**（这条是实测出来的，不是偷懒；改之前先读完）：
//  `#Predicate` 是编译期宏，展开成一棵层层套嵌的泛型表达式树，Swift 的类型检查器对它
//  有一个很低的硬上限。本机实测（Xcode 26.6 / Swift 6.3.3，源码与结果见
//  `当时的命令行探针，已不在仓内`）：仓库现状那个谓词**已经贴着天花板**，
//  再多**一段**日期区间或**一段**文字 AND 就是
//  「unable to type-check this expression in reasonable time」——
//  2 段日期、4 段日期、1 段文字 AND 全部编不过。唯一的余量来自「搜索中时外层的
//  `t.date >= from && t.date < to` 是纯冗余」（那时候 from/to 恒是全时间），
//  省掉它正好换来**一段**区间 —— 只够放「年份 token 的那一整年」，
//  放不下「月份 token 的 N 个年月段」。
//  （顺带实测：`localizedStandardContains("")` 是 **false**，空串不是中性值，
//  「没有第二个文字 token 就把那段设成空串」这条路也走不通。）
//
//  所以：**月份是纯内存维度**。锚是月份 token 时 `isNetExpressible == false`，
//  谓词退化成「全时间全捞」，由 `matches` 收口 —— 只有「整句话全是月份名」的查询
//  （「august」「八月」）会走到这条路上；带任何一个文字/金额/年份 token 的组合
//  （「8月 tesco」「200 august」「aug 2025」）都锚在那个 token 上，网照样紧。
//
//  ⛔⛔ **备注（`note`）这一维在谓词里只表达成「这一行有备注」（`note != nil`），
//  精确的子串判定一律在内存层**（2026-08-17，三种写法逐个实测出来的，⛔ 别照着直觉改）：
//  · `(t.note ?? "").localizedStandardContains(x)` —— **typecheck 过，运行时崩**：
//    `unimplemented SQL generation for predicate : (TERNARY(note != nil, note, "")
//    CONTAINS[cdl] "x") (bad RHS)`（本机 SwiftData/CoreData 实跑，探针见本条末）。
//    这正是 §2 轮 19 ⑤「typecheck 零输出 ≠ 能跑」的第二个实例。
//  · `t.note?.localizedStandardContains(x) == true` 与 `?? false` —— 运行时**能**翻 SQL，
//    但把这一段加进现状那个 5 段 OR 的谓词就是
//    「unable to type-check this expression in reasonable time」（那个谓词本来就贴着
//    天花板，见上面那段）。剥到 3 段或 5 段（去掉日期区间）时两种写法都编得过 ——
//    也就是说这不是写法的错，是**预算真的只剩这么多**。
//  · `t.note != nil` —— 两道门都过（编得过、也真的翻成 SQL）。选它。
//  → 代价说清楚：谓词的网因此会多捞「**所有带备注的行**」。这是合法的超集
//    （谓词只需是真结果集的超集），也是这一族里唯一能同时过两道门的表达。
//    ⚠️ 它的**斜率是坏的**：用户越爱写备注，这张网越大 —— 极端情况（每笔都有备注）
//    退化成全表扫描，与月份锚那条退化路径同一个量级（20k 账本实测 ≈305ms 全表 fetch
//    + ≈50ms 逐行判定，仍在 400ms 判据内）。要改进只有两条路：
//    ①「note 也参与类型检查预算」需要先给谓词腾出一段（唯一能腾的是那段日期区间，
//    而它是年份 token 的净）；② 等 SwiftData 支持 optional String 的 contains 翻译。
//    ⛔ 别在**没有实测**的情况下把它改成看起来更精确的写法 —— 上面两种都试过了。
//  → 连带后果：`isExact`（单个纯文字 token 时「谓词本身就是精确判定」）**没了**。
//    加上 note 之后谓词再也不是精确判定，留着那条快路径等于把「所有带备注的行」
//    原样倒上屏幕（每一行都不含用户搜的那个词）。这是本次改动唯一一处**删掉**的东西。
//

import Foundation

struct SearchQuery {

    // MARK: - 值类型

    /// 金额的半开区间 `[lo, hi)`，作用在**绝对值**上（负半边由谓词侧镜像，见 `AmountSearch`）。
    struct AmountBand: Equatable {
        let lo: Double
        let hi: Double
    }

    /// 日期的半开区间 `[lo, hi)`。
    struct DateBand: Equatable {
        let lo: Date
        let hi: Date
    }

    /// 一个 token 连同它的**全部**解释。判定时这些解释之间是 OR。
    struct Token {
        /// 原文：未折叠、未替换逗号。`localizedStandardContains` 用的就是它 ——
        /// 单 token 时它逐字节等于今天的 `searchText`。
        let raw: String
        /// 金额解释。nil = 这个 token 不是金额。
        let amount: AmountSearch?
        /// 月份解释（1...12）。nil = 不是月份名。
        let month: Int?
        /// 年份解释（2000...2099）。nil = 不是年份。
        let year: Int?

        /// 只有文字这一种解释 —— 这类 token 的「文字净」就是它的精确判定。
        var isTextOnly: Bool { amount == nil && month == nil && year == nil }
    }

    // MARK: - 常量

    /// token 数上限。超出的**直接丢掉**（丢掉只会让结果更宽、不会漏）——
    /// 十二个词的查询在任何账本上都已经是空集，为它做无界的工作没有意义。
    static let maxTokens = 12

    // MARK: - 状态

    /// 全部 token，顺序 = 用户打字的顺序。判定是 AND，所以顺序不影响结果。
    let tokens: [Token]

    private let calendar: Calendar
    /// 有没有 token 需要读日期分量。没有就不在 `matches` 里算 `DateComponents`
    /// （退化全捞时这是每行都要付的钱）。
    private let needsDateComponents: Bool

    /// 全部 token 的原文，按顺序。诊断与测试用。
    var textTokens: [String] { tokens.map(\.raw) }

    // MARK: - 谓词侧提示

    /// `#Predicate` 直接可捕获的标量。字段少是刻意的 —— 上限见文件头那段实测。
    ///
    /// 谓词的形状（`INTEGRATION.md` 里有可直接粘的版本）：
    /// ```
    /// 商户 contains anchorText
    ///  || 分类 contains anchorText
    ///  || (amount >= bandLo && amount < bandHi)
    ///  || (amount > -bandHi && amount <= -bandLo)
    ///  || (date  >= dateLo  && date  < dateHi)
    ///  || note != nil                    // 备注这一维只表达「有没有」，见文件头
    /// ```
    /// 没有布尔守卫：不存在的段用**空区间**（lo == hi）表达，恒不命中。
    /// 守卫也是要占类型检查器预算的，而这里一叶都不剩。
    struct PredicateHints {
        /// 锚 token 的原文。**永不为空**（查询非空时至少有一个 token）。
        let anchorText: String
        /// 锚的金额净。nil = 锚不是金额 token，谓词那两段用空区间。
        let anchorBand: AmountBand?
        /// 锚的日期净。**只可能来自年份 token**（那一整年）。nil = 空区间。
        let anchorDateBand: DateBand?
        /// 锚的净能不能被谓词完整表达。
        ///
        /// false = 锚是**月份** token（= 整句话全是月份名）。月份的净是「任意年份的那个月」，
        /// 段数放不进 `#Predicate`（见文件头），此时谓词必须退化成
        /// 「全时间全捞」+ 内存收口 —— ⛔ **绝不能只用锚的文字段**：
        /// 那不是超集，会把靠月份命中的行静默滤掉。
        let isNetExpressible: Bool
    }

    let predicateHints: PredicateHints

    // MARK: - 判定（屏幕口径，唯一标准）

    /// 这一行该不该出现在结果里。**逐 token AND**，token 内部按解释 OR。
    ///
    /// 参数是散开的标量而不是 `Transaction`：这一层不认识 SwiftData，
    /// 才能在命令行里被几万组数据压过（同 `AmountSearch` / `CurrencyConversion` 的纪律）。
    ///
    /// - Parameter note: 这一笔的备注（V4）。nil = 没有备注。**这里是备注这一维唯一的
    ///   精确判定处** —— 谓词那侧只表达得了「有没有备注」（理由见文件头），所以
    ///   ⛔ 这个参数不许有默认值：忘了传的调用点会静默把「所有带备注的行」放上屏幕。
    func matches(merchant: String,
                 category: String,
                 amount: Double,
                 currency: String,
                 date: Date,
                 note: String?) -> Bool {
        // 日期分量整行只算一次，不是每个 token 各算一次。
        var rowMonth = 0
        var rowYear = 0
        if needsDateComponents {
            let components = calendar.dateComponents([.year, .month], from: date)
            rowMonth = components.month ?? 0
            rowYear = components.year ?? 0
        }

        for token in tokens {
            // 文字放第一个：最便宜，也是最常命中的那一路。
            // ⚠️ 备注排在商户/分类之后：三条是 OR，短路顺序按命中概率排
            //（大多数账没有备注，而 `nil` 那一支的判定成本是零）。
            if merchant.localizedStandardContains(token.raw)
                || category.localizedStandardContains(token.raw)
                || note?.localizedStandardContains(token.raw) == true { continue }
            if let amountSearch = token.amount,
               amountSearch.matches(storedAmount: amount, currency: currency) { continue }
            if let month = token.month, month == rowMonth { continue }
            if let year = token.year, year == rowYear { continue }
            return false        // 这个 token 一种解释都没对上 → AND 失败
        }
        return true
    }

    // MARK: - 解析

    /// 把搜索框里的一串字解析成组合查询。返回 nil = **这次不算在搜索**
    /// （空串或纯空白），调用方按「没在搜索」处理，与现状 `hasText == false` 同义。
    ///
    /// - Parameters:
    ///   - raw: 搜索框的原文（父视图已 trim 过，这里再切一次空白也无妨）。
    ///   - home / candidateCurrencies / table: 原样转交 `AmountSearch`，口径见那个文件头。
    ///   - calendar: 月/年分量与年份区间的时区口径。默认 `.current`，与列表按天分组用的
    ///     `Calendar.current` 同源 —— 两边必须是同一个日历，否则「屏幕上分在 8 月 1 日
    ///     那组的行」可能不被「8月」命中。
    static func parse(raw: String,
                      home: String,
                      candidateCurrencies: [String],
                      table: ExchangeRateTable?,
                      calendar: Calendar = .current) -> SearchQuery? {
        let pieces = raw.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !pieces.isEmpty else { return nil }

        var tokens: [Token] = []
        tokens.reserveCapacity(min(pieces.count, maxTokens))
        for piece in pieces.prefix(maxTokens) {
            // ⚠️ 逗号折点号**逐 token 做**。单 token 没有空白，结果与现状
            //「整串替换」逐字节相同；多 token 时「16,06 dining」才不会被整串替换毁掉。
            let normalized = piece.replacingOccurrences(of: ",", with: ".")
            let amount = AmountSearch(normalizedQuery: normalized,
                                      home: home,
                                      candidateCurrencies: candidateCurrencies,
                                      table: table)
            // 折叠只服务月份/年份识别，**不喂给 AmountSearch** ——
            // 那会让「１８」这种全角输入变成金额查询，属于改动单 token 的既有行为。
            let folded = piece.folding(options: [.caseInsensitive, .diacriticInsensitive,
                                                 .widthInsensitive],
                                       locale: nil)
            tokens.append(Token(raw: piece,
                                amount: amount,
                                month: monthNumber(folded),
                                year: yearNumber(folded)))
        }

        let anchor = tokens[anchorIndex(of: tokens)]
        let anchorDateBand = anchor.year.flatMap { yearBand(year: $0, calendar: calendar) }
        // 月份锚（rank 3）表达不了；文字/金额/年份（0/1/2）都表达得了。
        // 年份锚的整年区间真的建不出来时（日历给不出那一年，现实中不会发生）
        // 也当作表达不了 —— 宁可全捞，不可漏行。
        let isNetExpressible = rank(anchor) < 3 && (anchor.year == nil || anchorDateBand != nil)

        return SearchQuery(
            tokens: tokens,
            calendar: calendar,
            needsDateComponents: tokens.contains { $0.month != nil || $0.year != nil },
            predicateHints: PredicateHints(
                anchorText: anchor.raw,
                anchorBand: anchor.amount.map { AmountBand(lo: $0.fetchLo, hi: $0.fetchHi) },
                anchorDateBand: anchorDateBand,
                isNetExpressible: isNetExpressible
            )
        )
    }

    // MARK: - 锚的选择

    /// 锚 = 净最窄、且**表达得了**的那个 token。排序：纯文字 > 金额 > 年份 > 月份，
    /// 同档取长的。
    ///
    /// 为什么纯文字排第一：商户名/分类名在任何真实账本上都是最具选择性的维度
    /// （「amazon」几十行，「≈18」几百行，「八月」是全账本的十二分之一）。
    /// 为什么年份排在金额之后：年份 token 的净里**同时**有金额段和整年段，
    /// 而整年段就是账本的一大块 —— 「18 2025」该锚在 18 上。
    /// 为什么月份垫底：它的净压根进不了谓词（见文件头），只要还有别的 token 就别选它。
    private static func anchorIndex(of tokens: [Token]) -> Int {
        var best = 0
        for index in tokens.indices where index > 0 {
            let lhs = rank(tokens[index])
            let rhs = rank(tokens[best])
            if lhs < rhs || (lhs == rhs && tokens[index].raw.count > tokens[best].raw.count) {
                best = index
            }
        }
        return best
    }

    private static func rank(_ token: Token) -> Int {
        if token.isTextOnly { return 0 }
        if token.year != nil { return 2 }       // 年份也是金额，先判它
        if token.amount != nil { return 1 }
        return 3                                 // 月份
    }

    // MARK: - 月份 / 年份识别

    /// en 月份名：全称 + 三字母缩写（键是**折叠后**的形态，所以全小写、无变音符）。
    ///
    /// ⚠️ 刻意**不**收「sept」「Sept.」这类四字母/带点的写法 —— 契约的表就是
    ///「全称 + 三字母」。要加是一行的事（`"sept": 9`），但那属于扩语法，
    /// 得先有人真的打了它才值得加。
    private static let englishMonths: [String: Int] = [
        "january": 1, "jan": 1,
        "february": 2, "feb": 2,
        "march": 3, "mar": 3,
        "april": 4, "apr": 4,
        "may": 5,
        "june": 6, "jun": 6,
        "july": 7, "jul": 7,
        "august": 8, "aug": 8,
        "september": 9, "sep": 9,
        "october": 10, "oct": 10,
        "november": 11, "nov": 11,
        "december": 12, "dec": 12,
    ]

    /// zh 月份的汉字数词。「十」到「十二」是全部需要的形态 —— 没有「拾」「腊月」。
    private static let chineseNumerals: [String: Int] = [
        "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6,
        "七": 7, "八": 8, "九": 9, "十": 10, "十一": 11, "十二": 12,
    ]

    /// 折叠后的 token 是不是月份名。
    ///
    /// ⚠️ 「8」不是月份、「12」也不是 —— 裸数字一律只当金额（和可能的年份）。
    /// 这一条是单 token 零回归的关键：否则今天输「12」找 12 块那笔的人，
    /// 明天会拿到整个十二月。中文侧必须带「月」字才算。
    private static func monthNumber(_ folded: String) -> Int? {
        if let month = englishMonths[folded] { return month }
        guard folded.hasSuffix("月") else { return nil }
        let head = String(folded.dropLast())
        guard !head.isEmpty else { return nil }
        if let month = chineseNumerals[head] { return month }
        // 「8月」「08月」。折叠已经把全角数字变成 ASCII。
        guard head.count <= 2,
              head.allSatisfy({ $0.isASCII && $0.isNumber }),
              let month = Int(head), (1...12).contains(month) else { return nil }
        return month
    }

    /// 折叠后的 token 是不是年份。2000~2099 之外一律不是 ——
    /// 「1999」当年份没有意义（App 里不可能有那年的账），当金额倒是完全可能。
    private static func yearNumber(_ folded: String) -> Int? {
        guard folded.count == 4,
              folded.allSatisfy({ $0.isASCII && $0.isNumber }),
              let year = Int(folded), (2000...2099).contains(year) else { return nil }
        return year
    }

    /// 那一整年的 `[1 月 1 日, 次年 1 月 1 日)`。
    private static func yearBand(year: Int, calendar: Calendar) -> DateBand? {
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1))
        else { return nil }
        return DateBand(lo: start, hi: end)
    }
}

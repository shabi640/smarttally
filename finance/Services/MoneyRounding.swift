// 文件名: MoneyRounding.swift
//
// 「这个币种的最小货币单位是几位小数」、按它取整、以及**显示基准求和**。
//
// **纯 Foundation、零依赖**（连 `DraftAudit` 都不认识）——这是它单独一个文件的全部理由：
// widget 扩展需要与 App **同一套**取整（§7-27：`MonthSpendWidget.money()` 原来走
// Foundation 默认的半偶舍入，与概览卡差一分），而 `CurrencyConversion.swift` 依赖
// `DraftAudit.isKnownCurrencyCode`，整文件编进 widget target 会把半个数据层拖进去。
// 取整这件事本身零依赖，于是它自己一个文件，由 `project.pbxproj` 的
// `membershipExceptions` 同时编进 `finance` 与 `PayLogWidgetExtension` 两个 target。
// ⛔ **别在 widget 侧另抄一份**——「一个判据两个副本」是这个仓库反复踩的那条失效模式。
//
// 2026-08-14 轮 17 从 `CurrencyConversion.swift` 搬出来：`minorUnits` / `round` 逐字未改，
// 新增的只有 `displaySum`（显示基准求和）与它共用的私有 `round(_:scale:)`。

import Foundation

/// 「这个币种的最小货币单位是几位小数」以及按它取整。
///
/// 为什么不能一律 2 位：本机实测 `NumberFormatter(numberStyle: .currency)` 的
/// `maximumFractionDigits` —— **JPY = 0 / ISK = 0 / CLP = 0 / EUR = GBP = CNY = USD = CHF = HKD = 2 / KWD = 3**，
/// 与 `.currency(code:)` 的实际渲染一致（`JP¥1,235` / `KWD 1,234.567`）。
/// 拿 2 位去取整日元就是在屏幕上写一个渲染层随后会四舍五入掉的数。
enum MoneyRounding {

    /// 探针结果的缓存。`NumberFormatter` 的构造不便宜，而这个函数在
    /// 一次卡片求值里会被每个分量各调一次。
    ///
    /// ⚠️ 用 `NSCache` 而不是裸字典：这是个 struct-free 的全局，多线程读写裸字典会崩。
    private static let cache = NSCache<NSString, NSNumber>()

    /// 该币种的最小货币单位位数（JPY=0 / EUR=2 / KWD=3）。认不出的币种回落 2。
    ///
    /// locale 固定 POSIX：位数是**币种**的属性不是地区的属性，
    /// 让它跟着设备地区变会让同一笔钱在两台手机上取整到不同的位数。
    static func minorUnits(_ code: String) -> Int {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !c.isEmpty else { return 2 }
        if let hit = cache.object(forKey: c as NSString) { return hit.intValue }
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: "en_US_POSIX")
        f.currencyCode = c
        let digits = max(0, min(f.maximumFractionDigits, 6))
        cache.setObject(NSNumber(value: digits), forKey: c as NSString)
        return digits
    }

    /// 按目标币种的最小单位取整（就近，`.toNearestOrAwayFromZero`）。
    ///
    /// ⚠️ **全 App 只有这一种舍入模式**。⛔ 别引入第三种：Foundation 的
    /// `.formatted(.currency)` 默认是**半偶**（banker's），两套并存时一笔 £12.125
    /// 会在账单行印「£12,12」、在它正上方的日期段头印「£12,13」（轮 16 实测相）。
    static func round(_ value: Double, to code: String) -> Double {
        guard value.isFinite else { return 0 }
        return round(value, scale: scale(of: code))
    }

    /// ⭐ **显示基准求和**：`Σ round(aᵢ × rate)` —— 先把每一笔折算并取整到 `code`
    /// 的最小单位，**再**把这些「屏幕上真会印出来的数」加起来。
    ///
    /// ⚠️⚠️ 这是全 App 唯一合法的金额聚合口径（2026-08-14 轮 17 裁定，修 §7-22）。
    /// 被它取代的是「先按币种合计、再折算、再取整」：两者在 56.9% 的多币种月份上
    /// **差一分**（3000 组随机压测，最大差 £0.05）。最小复现不需要任何异常输入 ——
    /// 主币种 GBP、同一天三笔 €2,45、1 EUR = 0.855 GBP：
    /// 合计口径 (2.45×3)×0.855 = 6.28425 → **£6,28**；
    /// 显示口径 2.45×0.855 = 2.09475 → £2,09，×3 → **£6,27**。
    /// 两个数隔着两英寸摆在同一屏上（概览卡 hero 与日期段头）。
    ///
    /// **选显示基准而不是合计基准的理由**：屏幕上的合计必须等于它**可见组成部分之和**
    /// （宪章⑨）。用户能把段头加起来、能把 sheet 里的几行加起来，加不出卡上那个数
    /// 就是 App 在自相矛盾；而「哪个更接近真实汇率结果」这个问题在 3 位有效数字的
    /// 汇率面前本来就没有意义（那正是「≈」存在的理由）。
    ///
    /// 末尾对和再取一次整只抹掉浮点加法的尾巴（`0.1+0.2` 那一族），
    /// 不改变任何一个最小单位的值 —— 三个已取整的分量加起来是 `1177.3999999999999`，
    /// 而 `1177.40` 最近的那个 double 是另一个位模式。
    ///
    /// - Parameter rate: `1 原币 = rate 个 code`。同币种传 1.0。
    static func displaySum(_ amounts: [Double], times rate: Double, to code: String) -> Double {
        // 位数只查一次：`minorUnits` 走 NSCache（objc 消息 + NSString 桥接），
        // 在一万笔的压测里逐笔查会把纯算术函数拖成瓶颈。
        let s = scale(of: code)
        var sum = 0.0
        for amount in amounts {
            sum += round(amount * rate, scale: s)
        }
        return round(sum, scale: s)
    }

    /// 按**指定小数位**取整（0 位 = 取到整币）。两个调用点，**用途不是同一件事**：
    /// · 锁屏 `accessoryCircular` 的紧凑金额 —— 「显示位数比该币最小单位还少」那一类
    ///   （GBP 最小单位 2 位、圆里印 1 位；位数由 `compactFractionDigits` 说了算）；
    /// · `DraftAudit.minorUnitAlternative` —— 位数**正好等于**该币最小单位，
    ///   只借这里的算式抹掉 `÷1000` 的浮点尾巴。
    /// ⚠️ 上一版那句「今天只有一个：锁屏 `accessoryCircular` 的紧凑金额（那个圆里只放得下整数）」
    ///   **两截都过期了**：`DraftAudit` 那个调用点是第二个，而圆里从 2026-09-20 起印一位小数。
    ///
    /// ⚠️ 存在的理由是**舍入模式**而不是位数：`.formatted(.currency).precision(.fractionLength(0))`
    /// 自己也会取到整数，但走的是格式化器默认的**半偶**（£12.50 → £12），
    /// 而全 App 别处一律 `.toNearestOrAwayFromZero`（£12.50 → £13）。
    /// 同一个月的同一笔钱在锁屏上和在概览卡上差一块钱，这是 §7-38 那条账。
    /// ⛔ 别在调用点自己写 `(v * 100).rounded()` —— 取整的算式全仓只许有下面那一个。
    static func round(_ value: Double, decimals: Int) -> Double {
        guard value.isFinite else { return 0 }
        return round(value, scale: pow(10.0, Double(max(0, min(decimals, 6)))))
    }

    /// **紧凑金额印出来的数等不等于真值** —— 也就是「这个数要不要带 `≈`」（§7-37 的判据）。
    ///
    /// 住在这里而不是 widget 里的唯一理由是**可测**（§7-49）：判据本来是
    /// `MonthSpendWidget.circularMoney` 的一段私有表达式，单测够不着，于是
    /// 「≈ 到底什么时候出现」这件事在全仓**没有一个会变红的读者** ——
    /// 而它管着的是「屏幕上那个数是不是在撒谎」。
    /// ⚠️ 这条**只**把判据变成可测的；`accessoryCircular` 那个圆里真渲出来什么样，
    /// 仍然一个像素都没验过（要么搭 `ImageRenderer` 台，要么上真机）。
    /// ⭐ **2026-08-25 R-AJ：那半也验了** —— 宿主 Mac `ImageRenderer` 台（§2 轮 17 配方的
    /// macOS 变体）逐像素拍过在场/缺席两向，见 `financeTests/CircularApproximationRenderTests.swift`。
    ///
    /// 判据是纯数值的、不碰字符串（六语的紧凑写法差别极大：en `£1k` / zh `£1万` /
    /// pt `1 mil £` / de `1 Mio. £`，本机实测，比字符串更没法比）：
    /// · **一位小数放不下**（`£292,94` 印成 `£292,9`）→ 丢了精度 → `≈`；
    /// · **|v| ≥ 1000** → `.compactName` 可能压缩 → 一律 `≈`。
    ///   ⭐ 本机实测的**最早压缩点**（GBP、整数逐值扫 1…1,200,000，2026-08-25 复量）：
    ///   **en_GB / fr_FR / es_ES / pt_PT = 1000**、**zh_Hans_CN / ja_JP = 10000**、
    ///   **de_DE = 1000000**（`999.999 £` 都还不压）。
    ///   ⭐ **2026-09-20 在 1 位档重扫 1…2,000,000：逐地区与上面这张表同档**
    ///   （⇒ 多印一位小数**不会**把压缩点提前，`|v| ≥ 1000` 这个阈值不用跟着改）。
    ///   ⚠️⚠️ **量法（这一条比上面那三个数更重要）**：判据是**数位保留** ——
    ///   紧凑串里的数字序列与**预取整后那个值按当前位数写成的定点串**的全部数位逐字比
    ///   （`String(format: "%.<digits>f", |v|)`；今天 2/3 位币走 `%.1f`、0 位币走 `%.0f`），
    ///   分位号 / 币种符号 / `k`·`万`·`Mio.` 都不算数字，丢了任何一位才算「压缩了」。
    ///   ⚠️ **目标串的位数必须跟着被测位数一起换**：2026-09-20 复量时拿 `%.0f` 去比 1 位档的
    ///   串，在 `0.1…0.9` 上凭空制造了 **10 个假阳**（首个 `0.1 → £0.1`：印出来的数位是 `01`、
    ///   目标却写成了 `1`）。与下面那条「上一版量法复量不出这张表」同一族的错。
    ///   ⛔ **上一版注释写的量法（「`.compactName` 串 vs 关掉分位号的普通串」）复量不出这张表**：
    ///   它给 de 算出 **10000**，而真值是 **1000000** —— 1…50000 上 **40001 个假阳，首个就在 10000**
    ///   （`compact=[10.000 £]` vs `plainNever=[10000 £]`）。病因**不是** `.grouping(.never)` 失灵，
    ///   是**紧凑记法自带 CLDR min-2 分位号策略**：de 的 compact 串 ≥10000 带分位号，
    ///   与关掉分位号的普通串逐字不同，而那一档一位数字都没丢。
    ///   ⇒ 那张表的**结论**对（数位保留判据独立复现了逐档相同），**配方**错。
    ///   ⚠️ 真会退化的是另一件事，且要两个条件**同时**成立：`.grouping(.never)` 与
    ///   `.notation(.compactName)` 一起挂在 `FloatingPointFormatStyle<Double>.Currency` 上 ——
    ///   整条链退化成 `999999.0`（币种符号 / 精度 / 地区一起丢；本机 7 语 × 9 个值 ×
    ///   两种链序 **126/126 全退化**，对照 `.grouping(.automatic)` 是 `999.999 £`）。
    ///   ⛔ 别把这两件事混成一件：**单挂** `.grouping(.never)`（不带 compact）是**健康**的
    ///   （de `999999 £` / en `£999999`），`financeTests/CompactMoneyPrintTests.swift` 的
    ///   `boundariesBehaveAsMeasured` 正用这条写法且真绿（⚠️ 那一条两侧的 `fractionLength`
    ///   2026-09-20 随圆形档一起改到了 1）。
    ///   ⛔ 同族陷阱还有一个：别拿「compact 串 != **普通串**」（带分位号那种）当压缩判据 ——
    ///   紧凑记法在 **4 位数那一带**被 min-2 压掉了分位号（de compact `1000 £` / `9999 £`，
    ///   普通串 `1.000 £` / `9.999 £`），那样量出来 zh / ja / de 在 1000–9999 上**各 9000 个假阳、
    ///   首个都在 1000**（上一轮真踩了这一脚）。⚠️ 这句只在那一带成立：de 的 compact 串
    ///   到了 ≥10000 **是带分位号的**（`12.345 £` / `999.999 £`）。
    ///   ⭐ 复量就用上面那条数位保留判据。同族先例 `finance/CalendarView.swift` 的
    ///   `DayNet.isCompacted`（判据 = 串里有没有字母）只对**纯数字**串成立 —— 带币种的串里
    ///   字母是常客（fr `999999 £GB` / es `999999 GBP`），⛔ 别照搬过来。
    /// ⚠️ 阈值 1000 是**刻意早一档**：失败方向必须是「多标一个 ≈」而不是「把一个错数
    /// 说成精确的」。**代价按上面那张表逐档不同**（口径：GBP、整数、逐值全扫，
    /// 判据 = `compactPrintIsApproximate(v) == true` 且数位一位没丢；2026-08-25 实数，
    /// **2026-09-20 在 1 位档原样复量，三个数一个没变**）：
    /// · **en / fr / es / pt 零代价** —— 1000 起就真压，[1000, 9999] 上假 ≈ 各 **0 处**；
    /// · **zh / ja 在 1000–9999** —— 各 **9,000 个**整数多带一个 ≈（那一段其实是精确的）；
    /// · ⭐ **de 最重：1000–999999** —— **999,000 个**整数（zh 那一档的 **111 倍**）
    ///   全程带着 ≈，而 `999.999 £` 一位数字都没丢。
    /// ⚠️ 这句话上一版**只写了 zh 那一档**，把最重的 de 漏了 —— 而 `de = 1000000` 这个数
    /// 就摆在它自己上方那张表里（`finance/CalendarView.swift` 的 `struct DayNet` 那段
    /// 从 `68b0f1d`（2026-08-16）起也写着同一个事实）。
    /// ⇒ 加了新表没同步旧句，是**过期**不是新造的矛盾。
    /// ⛔ **别因此把阈值改成按地区查表** —— 理由见 `compactPrint` 的「别自己预取整」那段：
    /// 仓里不养地区表。这条是注释要跟上它自己刚量出来的数，**代码一个字不动**。
    ///
    /// ⭐⭐ **2026-09-20：第一条从「非整数」改成「一位小数放不下」** —— 圆里不再取整到整币
    /// （改动本体与理由在 `compactFractionDigits` 的碑上）。本机复量（macOS 26.5 SDK /
    /// Swift 6.3.3，探针在 `scratchpad/EVIDENCE-ONEDP/`：`main2` 扫压缩点与假阴性、`main4` 钉平局点、
    /// `main5` 分「离零 vs 半偶」的区分度、`main6` 量半偶反例与六语成品串）钉住两件事，**都是本轮实数**：
    /// · **压缩阈值一位没动** —— GBP 整数逐值扫 1…2,000,000、判据取下面那条**数位保留**，
    ///   0 位档与 1 位档**逐地区同档**（en/fr/es/pt = 1000、zh/ja = 10000、de = 1000000）
    ///   ⇒ `|v| ≥ 1000` 那一半原样保留，下面那张代价表**在 1 位档复量后逐档相同**
    ///   （en/fr/es/pt 0 处、zh/ja 9,000 处、de 999,000 处）。
    /// · **1000 以下零压缩** —— GBP/EUR/KWD × 7 语 × `0.0…999.9` 步长 0.1（各 10,000 个值），
    ///   外加 JPY（0 位档）`0…999` 逐整数，**零处**丢数位 ⇒ 判据在 1000 以下没有假阴性。
    ///   ⚠️ 量法仍是下面那条**数位保留**，但目标串要按**同一个位数**写成定点
    ///   （`String(format: "%.1f", |v|)`）—— 拿 `%.0f` 去比 1 位档的串会在 `0.1…0.9` 上
    ///   制造 10 个假阳（本轮真踩过一次，首个是 `0.1 → £0.1`：印出来的数位是 `01`、
    ///   目标写成了 `1`）。
    ///
    /// ⚠️⚠️ **判据里的 `1` 不跟着 `compactFractionDigits` 走 —— 这是对的，不是漏改**：
    /// 0 位币（JPY/ISK/CLP）传进来的 `value` 已经是 `round(_:to:)` 的结果、**恒为整数**，
    /// 而整数在一位小数上恒精确 ⇒ 两个位数档对同一个入参给出**同一个答案**。
    /// ⛔ 别为了「对称」把 `code` 加进签名：换不到一个会变的答案，却要每个调用点再查一次
    /// `minorUnits`。⚠️ 这条**依赖**下面 `- Parameter value` 那句前提（传的必须是已按币种
    /// 取过整的值）—— 真给 0 位币传一个 `292.9` 进来，判据会说「精确」而圆里印 `JP¥293`，
    /// 那是**同一条**前提被违反的后果，不是新的一条。
    ///
    /// - Parameter value: **已经按币种最小单位取过整**的值（`round(_:to:)` 的结果）。
    ///   传原始值会把「取整本身丢掉的精度」漏判成精确。
    static func compactPrintIsApproximate(_ value: Double) -> Bool {
        let fitsOneDecimal = value == round(value, decimals: 1)
        let mayCompress = abs(value) >= 1000
        return !fitsOneDecimal || mayCompress
    }

    /// **圆形档印几位小数**：**1 位，但绝不超过该币种的最小单位位数**
    /// （GBP/EUR/USD/CNY/CHF/HKD 2 位 → 印 1 位；KWD 3 位 → 印 1 位；
    /// JPY/ISK/CLP 0 位 → 印 0 位。位数逐个本机实测，见 `minorUnits` 的碑）。
    ///
    /// ⭐⭐ **2026-09-20 用户拍板（裁定 280）：锁屏那个圆不再取整到整币，改印一位小数**
    /// （`£292,94` 从 `≈£293` 变成 `≈£292,9`）。这条**推翻**的是 2026-08-15 轮 17 立在
    /// `MonthSpendWidget.compactMoney` 上的「小数位必须是 0，不是 `0...1`」。
    /// ⚠️ 当年那条禁令的**相是真的、今天仍然在场**：`≈£292,9` 在逗号小数点地区渲成
    /// `≈292,9 £`，读起来正好像 `£292.90`，而真值可能差到 4 便士。
    /// ⛔ 别把本轮读成「那个相被证伪了」—— 被改掉的是**取舍**不是事实：
    /// 兜住它的是串首那个 `≈`（`compactPrintMarked`；判据见 `compactPrintIsApproximate`），
    /// 而 `≈` 在真圆里画没画出来由 `financeTests/CircularApproximationRenderTests.swift`
    /// 的 A / C 两层逐像素钉着。
    ///
    /// ⚠️ **为什么封顶在币种最小单位**：日元没有「半日元」这回事，印 `JP¥293.0` 是在屏幕上
    /// 写一个恒为 0、也永远不可能不为 0 的数位 —— 与这个文件开头那句「拿 2 位去取整日元
    /// 就是在屏幕上写一个渲染层随后会四舍五入掉的数」是**同一条理由的反向**。
    /// ⇒ 0 位币走本轮之前那条路，一个字符没变（`JP¥293`）。
    ///
    /// ⛔ **别把这个函数推广成「全 App 的显示位数」**：`compactPrint` 是它**唯一**的调用点，
    /// 而 `compactPrint` 只服务锁屏那个圆。App 内金额一律走 `.currency(code:)` 的币种默认
    /// 位数（`£292.94`），两者不是一回事 —— 混起来就等于给同一笔钱造第二种写法。
    static func compactFractionDigits(_ code: String) -> Int {
        min(1, minorUnits(code))
    }

    /// **紧凑金额的成品串**（`£2.5k` / `£25.0万` / `2,5 Mio. €`）。锁屏 `accessoryCircular` 用。
    ///
    /// ⭐⭐ **§7-48 结清（2026-08-25 R-AJ）：这里显式声明舍入模式。**
    /// 病因：`.compactName` 把金额压成量级尾数之后，那一次取整发生在**格式化器内部**、
    /// 走 Foundation 默认的**半偶**，而 `round(_:decimals:)` 只够得着「预取整」那一步，
    /// 够不着尾数那一步。修法就是把全 App 那唯一一种模式告诉格式化器本人：
    /// `.rounded(rule: .toNearestOrAwayFromZero)`。
    /// ⚠️ **当年那四条实测串（`2500 → £2k` 修成 `£3k`、`-2500 → -£3k`、zh `25000 → £3万`、
    /// de `2500000 → 3 Mio. €`）是 `fractionLength(0)` 那一版的相，2026-09-20 起全部作废** ——
    /// 一位小数下 `2500` 印 `£2.5k`，**根本不经过**那次尾数取整（尾数 2.5 正好落在格上）。
    /// ⭐ **新平局格（本机实测，GBP，离零 vs 半偶给出不同答案的那些值）**：
    /// en/fr/es/pt **1050**（`£1.1k` vs 半偶 `£1.0k`）、zh/ja **10500**（`£1.1万` vs `£1.0万`）、
    /// de **1050000**（`1,1 Mio. £` vs `1,0 Mio. £`）；负向同形（`-1050 → -£1.1k`）。
    /// ⛔⛔ **别拿「尾数 x.x5」里第一位是奇数的那些值当平局**（本轮真挑错过一次）：
    /// `2550` 的尾数 2.55 在**半偶下也进位到 2.6** —— `at == away && at != near` 照样成立，
    /// 于是那条断言在半偶回来时**不会变红**。要有区分度，十分位必须是**偶数**
    /// （1.05 / 1.25 / 2.45 ✓；2.55 / 25500 / 2550000 ✗，逐条实测）。
    /// 0 位币（JPY）仍用旧平局格 **2500**（`JP¥3k` vs 半偶 `JP¥2k`），它的位数没变。
    ///
    /// ⚠️⚠️ **⛔ 别改成「格式化前自己按量级 away-from-zero 预取整」**（本轮实测否决的那条路）：
    /// 「量级」是 CLDR 的**地区数据**，不是常数 —— 同一个 GBP 金额，en/fr/es/pt 从 1000 起压、
    /// zh/ja 从 10000 起压、de 到 1000000 才压（数在 `compactPrintIsApproximate` 的注释里）。
    /// 手写预取整就得在仓里再养一份地区表，而它一旦与 ICU 漂开，屏幕上那个数就开始撒谎。
    /// `.rounded(rule:)` 让 ICU 自己按它选中的量级去取整，一份数据、一种模式。
    ///
    /// ⭐ **口径核对（本机 macOS 26.5 SDK，2026-08-25 逐值扫）**：把 0…3,000,000 上
    /// 「修前串 != 修后串」的**全部**值捞出来，六语下**没有一个**不是「量级尾数正好 .5」的
    /// 平局，方向也全是离零；|v| < 1000 的整数在 6 语 × GBP/JPY/KWD 下**零处**被压缩
    /// （⇒ `compactPrintIsApproximate` 在 1000 以下没有假阴性，那条注释仍然成立）。
    ///
    /// ⭐⭐ **2026-09-20：位数不再写死 0，改由 `compactFractionDigits(code)` 给**
    /// （2 位币与 3 位币 → 1，0 位币 → 0）。`.rounded(rule:)` 那一句**一个字没动**，
    /// 它管的是「量级尾数那一次取整」，与印几位无关。
    /// ⚠️ **平局点跟着位数搬家了**（本机实测，GBP）：0 位档的平局在「量级尾数正好 .5」，
    /// en_GB 是 **2500**；1 位档的平局在「尾数正好 .x5」，en_GB 变成 **1050**
    /// （`1050 → £1.1k` 与 `1051` 同印、与 `1049 → £1.0k` 不同印）。
    /// ⛔ 拿旧平局点（2500 / 25000 / 2500000）去测 2 位币会测了个寂寞 —— 1 位档下
    /// `2500` 印 `£2.5k` 是**精确**的，根本不经过那次取整。逐档实数与三个位数档的
    /// 平局点全表在 `financeTests/CompactMoneyPrintTests.swift` 的 `ties` 上。
    ///
    /// - Parameter locale: nil = **跟设备地区走**（生产路径，与 App 内金额同一条约定，
    ///   ⛔ 不套 `appLocale`）。给值只为让单测钉得住某一档地区。
    ///   ⛔ **生产调用点一律别传** —— 真传了 `appLocale(...)` 进来，
    ///   `scripts/check-money-locale.py` 的规则②（正则 `locale:\s*appLocale`）会红。
    static func compactPrint(_ value: Double,
                             code: String,
                             locale: Locale? = nil,
                             fractionDigits: Int? = nil) -> String {
        let digits = fractionDigits ?? compactFractionDigits(code)
        var style = FloatingPointFormatStyle<Double>.Currency(code: code)
            .notation(.compactName)
            .precision(.fractionLength(digits))
            .rounded(rule: .toNearestOrAwayFromZero)
        if let locale { style = style.locale(locale) }
        return round(value, decimals: digits).formatted(style)
    }

    /// 紧凑金额 + `≈` 记号：**印出来的数不等于真值就带 `≈`**（§7-37 的成品串）。
    ///
    /// 住在这里而不是 widget 里，是因为判据（`compactPrintIsApproximate`）已经在这儿了 ——
    /// 判据与「按判据拼出来的那个串」分居两个 target 的下场，就是判据有测试、
    /// 成品串没有（§7-49 那条账的前半段就是这么来的）。⛔ 别在调用点重拼这两段。
    static func compactPrintMarked(_ value: Double,
                                   code: String,
                                   locale: Locale? = nil,
                                   fractionDigits: Int? = nil) -> String {
        let exact = round(value, to: code)
        let roundedAwayFraction = fractionDigits == 0 && round(exact, decimals: 0) != exact
        return (compactPrintIsApproximate(exact) || roundedAwayFraction ? "≈" : "")
            + compactPrint(exact, code: code, locale: locale, fractionDigits: fractionDigits)
    }

    // MARK: - 最小单位坐标（整数分账用）

    /// 把金额折成**该币种最小单位的个数**（£12.34 → 1234 / JP¥1234 → 1234 / KWD 1.234 → 1234）。
    ///
    /// 存在的理由：有些算术**必须在整数上做**才不会掉钱 —— AA 分账要保证
    /// 「每个人那份加起来逐分等于总额」，在浮点上做除法与减法是做不到的
    /// （`10.0 - 2 * 3.33` 不是 `3.34`，它是 `3.3400000000000003`）。
    /// ⛔ 调用点别自己写 `(v * 100).rounded()`：位数是币种的属性（JPY 0 / KWD 3），
    /// 而取整模式全仓只许有一种 —— 两件事都在这个文件里，⛔ 别在外面重造。
    ///
    /// ⚠️ 返回 `Double` 而不是 `Int`：本仓金额上界是 1e12（`CapabilityGuard.amountCeiling`），
    /// 折成 3 位小数币的最小单位是 1e15 —— 仍在 Double 能**精确**表示整数的范围内
    /// （2^53 ≈ 9.007e15），但已经贴近上沿。超出这个范围时返回 0（「算不出来」），
    /// ⛔ 不返回一个悄悄丢了精度的数。
    static func toMinorUnits(_ value: Double, code: String) -> Double {
        let rounded = round(value, to: code)
        let count = (rounded * scale(of: code)).rounded(.toNearestOrAwayFromZero)
        guard count.isFinite, abs(count) <= 9_007_199_254_740_992 else { return 0 }
        return count
    }

    /// `toMinorUnits` 的反向（1234 → £12.34）。两个函数**必须成对使用** ——
    /// 中间那段整数算术是它们存在的全部理由。
    static func fromMinorUnits(_ count: Double, code: String) -> Double {
        guard count.isFinite else { return 0 }
        return count / scale(of: code)
    }

    /// 10 的最小单位次方（2 位 → 100）。
    private static func scale(of code: String) -> Double {
        pow(10.0, Double(minorUnits(code)))
    }

    /// 取整的**唯一**算式。`round(_:to:)` 与 `displaySum` 共用它 ——
    /// 两处各写一遍 `.rounded(.toNearestOrAwayFromZero)` 迟早漂成两种模式。
    ///
    /// ⭐ **返回前把 −0 收成 +0**（2026-10-18 N-W1，根修）。(−½ 最小单位, 0] 之间的值按就近取整落在 0 上，
    /// 但 IEEE 754 给的是**带负号的零**：`(−0.4).rounded(.toNearestOrAwayFromZero)` = −0.0，再除以 scale 还是 −0.0。
    /// 它最常见的来路是一个普通月份 —— 一笔 £0.30 被两笔退款抵完：`0.30 − 0.10 − 0.20` = −2.8e−17
    /// ⇒ `displaySum` → −0.0（基线 cd017f03 上 iOS 27.0 / 26.1 模拟器与 macOS 27 宿主都实测符号位为负，
    /// 快照 JSON 里写的就是 `"total":-0`）。格式化器照印负号：中号组件主屏实拍印 `-£0,00`（402pt / iOS 27.0 /
    /// en_PT，同一张卡里读屏的趋势摘要却念「This month: £0,00」—— 一张卡两种零），小号 / 矩形 / 单行走同一个
    /// `money()`；同一表达式在 en_GB 下印 `-£0.00`（探针）；设了预算的锁屏表盘 `max(0, −0.0)` 仍是 −0.0、印 `-0%`；
    /// App 里改前走裸 `.formatted(.currency)` 的出口（次数统计卡的分类净额）同样印 `-£0,00`。改后同一份账本同一张卡
    /// 印 `£0,00`、快照写 `"total":0`（改前 / 改后交替各拍两次，`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/nw1/`）。
    /// ⇒ 一句比较就归了（`-0.0 == 0` 在 IEEE 754 下为真），**只动恰好为零的结果**，
    ///   −0.005 → −0.01 这类真负数一个比特不变。全 App 走 `round(_:to:)` / `round(_:decimals:)` /
    ///   `displaySum` / `toMinorUnits` 的数都在这一句之后（读者 `financeTests/NegativeZeroRootTests.swift`）。
    /// ⚠️ 全仓没有任何代码按零的符号位分支（2026-10-18 grep `.sign` / `signbit` / `isSignMinus` 零命中），
    ///   `== 0` / `< 0` / `> 0` 对 ±0 本来就同答 ⇒ 这一句只改「印出来带不带负号」这一件事。
    /// 探针与两系统输出：`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/probe/`。
    private static func round(_ value: Double, scale: Double) -> Double {
        guard value.isFinite else { return 0 }
        let rounded = (value * scale).rounded(.toNearestOrAwayFromZero) / scale
        return rounded == 0 ? 0 : rounded
    }
}

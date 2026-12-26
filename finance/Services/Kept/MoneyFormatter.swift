//
//  MoneyFormatter.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：从已删除的 `finance/DesignSystem.swift` 原样搬来三段
//  非 UI 的公共件 —— `DigitGroupingGuard`、`RegionKeyedFormatterCache`、`MoneyFormatter`。
//  代码一个字节没改，只换了 `import`（原文件 import SwiftUI + UIKit，这三段只用 Foundation）。
//  注释里提到的 1.0 视图（TransactionListView、StatBlock…）已经不在了，碑文按原样保留作出处。
//  调用方：极速记账的 intent、掌柜的服务、widget 快照（这个文件也编进 PayLogWidgetExtension）。
//

import Foundation

// MARK: - DigitGroupingGuard（数位分组符的判据 —— 金额与计数共用的那一份）

/// **哪些数位分组符要收窄、收成什么** —— 全 App 唯一那份判据。
///
/// ## 判据（一句话）
///
/// 格式化器**自己解出**的分组符落在 **U+0020 / U+00A0** 时换成 **U+202F**，其余一个字节不动。
///
/// ⭐ 依据是**纯视觉**的，⛔ 不是「折不折行」：U+0020 与 U+00A0 在屏幕上**逐像素同宽**
/// （SF 13pt 下都是 3.58pt ≈ 0.44 个数字位，`Numerals` #12 的判据是 ≤ 0.3）——
/// 眼睛会把「£1 057,87」读成两个数。U+00A0 只解决了折行，没解决读数。
///
/// ## 为什么它不再住在 `MoneyFormatter` 里（2026-09-08 总指挥补拍：⛔ 别抄第二份实现）
///
/// 这条判据 2026-09-03 出生在 `MoneyFormatter` 的护栏②里，当时只有金额一个消费者。
/// 2026-09-08 裁定 221 补做那一刀让**计数**也吃它（`TransactionListView.countNumberText`）
/// ⇒ 两个消费者。判据留在金额那支、计数那边抄一份是**下一个坑**：两份实现哪天分家，
/// 屏幕上同一屏又会一宽一窄。⇒ 判据搬到这里，两边都只是调用点。
///
/// ⭐ **上面那条「纯视觉」的理由对计数逐字成立**，这正是共用的依据：里程碑那句
/// 「第 1 000 笔账」在同一双眼睛里会被读成「第 1」，与「£1 057,87」读成两个数是同一件事。
/// ⚠️ **搬家不改金额侧任何一个字节的行为**：`MoneyFormatter` 那四个常量原样保留为**转发**，
/// 两句设置只是换成了调用这里的 `tightened(_:)`（同一个条件、同一个值）。
///
/// ⛔ **不对输出串做 `replace`**：串里的空格不止一种含义（`8.433,46 €` 里币种前面那个是
/// U+00A0，替掉它就动了币种位）。判据必须问格式化器**自己**的分隔符属性 —— 两个消费者
/// 都走 `tightened(_:)` / `apply(to:)`，谁也没法退回替换法。
///
/// ## 本机实测：这条判据在哪些 locale 上走进去
///
/// 2026-09-08 探针（macOS 26.5.2 / Foundation，`Locale.availableIdentifiers` 全 **1062** 个；
/// 本轮**整份重跑**，⛔ 不是照抄上一版的数）。
///
/// ⚠️⚠️ **读之前先看这条复现前提**：货币档那一行**只在 `currencyCode = "EUR"` 时才复现**。
/// `NumberFormatter` 的 `currencyGroupingSeparator` 是「locale × **币种码**」两个变量的函数，
/// 而 `MoneyFormatter.formatter(for:)` 正是**按币种码**建的 ⇒ 照字面复跑却不设币种码的人
/// 会数出另一组数、以为碑错了。两组都记在这里：
/// · **货币档**（`currencyGroupingSeparator`，金额那一支读的）**@ `currencyCode = "EUR"`**：
///   U+0020 **0** · U+00A0 **193**（sv / nb / cs / pl / ru / fi / pt_PT / en_PT…）·
///   U+202F **51**（fr 一族，本来就对）· 逗号 **535** · 点 **200** ·
///   其余 **83**（U+066C 阿拉伯一族 **47** · `'` U+0027 **17** · U+2E41 **13** ·
///   U+12C8 **3** · U+060C **2** · U+2019 **1**）。
/// · **同一档、换成 GBP / USD / JPY，或干脆不设币种码**（四种口径**逐个相同**）：
///   U+00A0 **192** · U+202F **52** · 逗号 **536** · 点 **199** ·
///   其余 **83**（U+066C 47 · `'` **18** · U+2E41 13 · U+12C8 3 · U+060C 2、
///   ⚠️ **U+2019 一个都没有**）。
/// · **十进制档**（`groupingSeparator`，计数那一支读的；它不吃币种码）：U+0020 **0** ·
///   U+00A0 **191** · U+202F **53** · 逗号 **536** · 点 **199** ·
///   其余 **83**（U+066C 47 · `'` 18 · U+2E41 13 · U+12C8 3 · U+060C 2）。
///
/// ⚠️ **订正一句旧碑文**（原写「其余 83 与上一组是**同一批符号**」，实测为**假**）：
/// 两档的「其余」**总数都是 83，但不是同一批** —— 十进制档是 **5 种**符号，
/// 货币档 @EUR 是 **6 种**（多一个 U+2019，且 `'` 从 18 掉到 17）。
/// 那一个 U+2019 只有一个 locale：**en_CH**（十进制档是 `'`、货币档 @EUR 是 U+2019）。
/// 两档解出的分组符**不同**的 locale 全 ICU 只有 **5 个**，一个不落记在这里：
/// en_GE（U+202F → `.`）· en_PL（`.` → U+00A0）· en_CH（`'` → U+2019）·
/// en_150（`,` → `.`）· en_FR（U+202F → U+00A0）。
///
/// ⇒ 两档的分布**不完全相同**（193/51 vs 191/53），所以判据是**问格式化器**、
///   ⛔ 不是照着某一张表硬写。本机地区 en_PT 在两档上解出的都是 U+00A0 —— 两边都走进去。
/// ⭐ **复跑法**（一支只打直方图的临时探针，跑完即删）：
///   遍历 `Locale.availableIdentifiers`，各造一个 `.decimal` 与一个 `.currency`
///   （**后者必须 `f.currencyCode = "EUR"`**），把分隔符按码位计数。
enum DigitGroupingGuard {

    /// U+202F NARROW NO-BREAK SPACE。窄、且不折行。
    static let narrowNoBreakSpace = "\u{202F}"
    /// U+0020 SPACE —— 会被换掉的那两个之一。
    static let plainSpace = "\u{0020}"
    /// U+00A0 NO-BREAK SPACE —— 会被换掉的那两个之二：与 U+0020 逐像素同宽。
    static let noBreakSpace = "\u{00A0}"
    /// 要换成 U+202F 的那两个分隔符。判据是**看起来有多宽**，不是折不折行。
    static let rewrittenSeparators: Set<String> = [plainSpace, noBreakSpace]

    /// 判据本体：这个分组符要收窄吗？要 → 给出该换成的串；不要 → `nil`。
    ///
    /// ⚠️ 返回 `nil` 与「返回原串」不是一回事：`nil` 让调用点**一个字节都不写**，
    /// 于是格式化器保持「没人设过这个属性」的状态（金额侧改动前的行为逐字如此）。
    static func tightened(_ separator: String?) -> String? {
        rewrittenSeparators.contains(separator ?? "") ? narrowNoBreakSpace : nil
    }

    /// 把判据落到一个 `NumberFormatter` 的**十进制分组符**上。
    ///
    /// 金额那一支还多一句 `currencyGroupingSeparator`（货币串只读那一支，见
    /// `MoneyFormatter.makeFormatter` 里那段实测）；**计数没有货币那一路**，只用这一句。
    static func apply(to f: NumberFormatter) {
        if let tight = tightened(f.groupingSeparator) { f.groupingSeparator = tight }
    }
}

// MARK: - RegionKeyedFormatterCache（格式化器存哪儿、什么时候作废 —— 金额与计数共用的那一份）

/// **配好护栏的 `NumberFormatter` 的缓存与失效口径** —— 金额与计数共用的那一份。
///
/// ## 它解决什么（2026-09-08 收尾批：**地区中途改了，两侧不许分家**）
///
/// 两个消费者都吃 `Locale.autoupdatingCurrent`（= 设备地区），但它们**存**格式化器的方式
/// 原来是两套，于是「用户在设置里换了地区」这一刻两边的反应不一样：
/// · 金额侧：`NSCache`，键**只有币种码** —— 地区换了键还是那个键，取回的还是那个老对象；
///   它只在 `NSCache` 被**内存压力**清空（Apple 文档的自动驱逐策略，
///   ⛔ 本仓没有在真机上实拍过这一幕，如实记着）之后才会重建。
/// · 计数侧：`private static let`（进程级、只建一次）—— 连驱逐这条路都没有。
///
/// ⚠️⚠️ **⛔ 别把病灶记成「要等内存压力才发作」** —— 这块碑原来就是这么写的
/// （「一次内存压力就能把两侧劈开」），**2026-09-08 订正轮实测为假**：
/// **地区一变，一次都不用驱逐，改动前的金额侧当场就印半新半旧的混种。**
/// ⭐ 机理值得记住，它是这一族缺陷的根：`NumberFormatter` 的两类属性在地区变化时表现相反 ——
/// · **被显式设死的**（护栏那两句 `currencyGroupingSeparator` / `groupingSeparator`）
///   ⛔ **不跟** `.autoupdatingCurrent` 走，永远停在设它那一刻的地区；
/// · **没被设死的**（小数点、币种符号在前还是在后、整个货币模式）**跟着走**。
/// ⇒ **同一个格式化器自己就成了混种**，⛔ 不需要第二个对象参与，也⛔ 不需要任何驱逐。
///
/// ⭐ **实测**（iPhone 17 / iOS 26.5 模拟器，一支复刻改动前那两套存法的临时探针，跑完即删；
/// 语言固定 en、只改地区 —— A = `AppleLocale=sv_SE`（⇒ `en_SE`）、B = `AppleLocale=en_GB`
/// （⇒ `en_GB`）；EUR、n = 1000，逐 `unicodeScalars` 读回）：
/// · **① 建于 A**：money `1<U+202F>000,00<U+00A0>€` · count `1<U+202F>000` —— 当刻都对。
/// · **② 换到 B、全程一次没清缓存**：money `€1<U+202F>000.00` ← **混种**
///   （旧地区那个 U+202F 分组符停着没动，新地区的小数点 `.` 与「符号在前」的货币模式却跟上了）·
///   count `1<U+202F>000`；当刻**应有**的是 `€1,000.00` / `1,000`。
///   ⇒ 两个数此刻**都是错的，而彼此仍然一致** —— 这正是为什么只盯「两侧一不一样」
///   看不见这一格，也正是原来那句碑漏掉整个病灶的原因。
/// · **③ 同一个 B、清过缓存**（内存压力那一幕）：money `€1,000.00`（跟上了）·
///   count `1<U+202F>000`（还停在 A）⇒ **这才是「一个跟一个不跟」**。
///   ⇒ 驱逐决定的只是**两侧分不分家**，⛔ 不是「发不发作」。
/// · **④ 从 B 再切回 A**：③ 重建的那个 money 是在 B 上建的，而 B 的分组符是逗号
///   ⇒ 护栏那两句**一个字节都没写**（`tightened` 返回 nil）⇒ 它跟着回到 A 的**裸 U+00A0**：
///   `1<U+00A0>000,00<U+00A0>€`，应有 `1<U+202F>000,00<U+00A0>€`
///   ⇒ **宽缝护栏被整条绕过**，屏幕上又是那条读成两个数的宽缝 ——
///   **正是裁定 221 补做那一刀要消灭的那件事**（宪章⑨：同一数据两处显示必须同口径）。
/// ⇒ 同一次运行里，**今天这份代码在 ②③④ 三处印的都是当刻应有的那一份**。
///
/// ⚠️ **一条环境知识**（复跑的人会栽在这儿）：进程中途换地区，⛔ 光写 `AppleLocale`
/// （app 域或 `.GlobalPreferences`、`CFPreferencesSynchronize` 也一样）**不生效**，
/// ⛔ `Thread.sleep` 更看不见。本轮试出来唯一生效的组合是：写完 pref 之后**发 darwin 通知
/// `AppleLanguagePreferencesChangedNotification`**、再**跑 RunLoop** 让它派发 ——
/// `Locale.autoupdatingCurrent.identifier` 这才换。
/// ⚠️ 排在它**前面**逐个试过的四个候选名（`AppleLocaleChangedNotification` /
/// `kCFLocaleCurrentLocaleDidChangeNotification` / `com.apple.Foundation.NSUserDefaults.changed` /
/// `com.apple.locale.changed`）**一个都不生效**（发完各转 1.5 秒 RunLoop，标识符一动没动）。
/// ⚠️ 名单里还有个 `com.apple.system.locale`，它排在生效那一个**后面** ——
/// ⛔ **它没有被单独验过**，⛔ 别把它记成「也生效」或「也不生效」。
/// ⚠️⚠️ 而且**整轮 `NSLocale.currentLocaleDidChangeNotification` 一次都没到**
/// （观察计数恒 0，地区却确实换了）⇒ 判「换过来了没有」只能盯
/// `Locale.autoupdatingCurrent.identifier`，⛔ 别去等那个通知。
///
/// ## 判据（一句话）
///
/// **缓存键里带上地区身份戳** ⇒ 地区一改，两侧的键同时失效、同时重建；
/// 地区没改时被清空（内存压力）则两侧重建出的都是**同一个地区**的格式化器 ——
/// 屏幕上一个字节不变。⇒ **要么都跟上、要么都不跟，⛔ 不可能一个跟一个不跟。**
///
/// ⭐⭐ **这句话 2026-09-08 收尾轮才真的成立**（在那之前它只对**稳态**成立）：判据还有第二半 ——
/// **那个戳与格式化器里的 locale 必须取自对全局地区的同一次读取**。改动前读了两次，
/// 于是「建的那一瞬地区翻了」这一格会把一条 **B 地区的内容**存到 **A 地区的键**上，
/// 并**永久绕过 `DigitGroupingGuard`**。整段病灶、修法与副作用在 `formatter(_:region:make:)`
/// 自己那块碑上（⛔ 这里不复述 —— 一个实测抄两处，改一处就是下一条自相矛盾的碑）。
///
/// ⭐ 为什么是**同一个** `NSCache` 而不是两个各自带戳的：理由与 `DigitGroupingGuard` 逐字相同 ——
/// 两份实现哪天分家，屏幕上又会一宽一窄。这里只有一份键规则、一个存储、一条驱逐路径。
///
/// ⚠️ **这个戳的盲区也是共用的**：戳取的是 `Locale.identifier`。哪天某个平台让「数字符号」
/// 能脱离 locale 标识符单独改，两侧会**一起**看不见 —— 那仍然满足上面那条判据
/// （都不跟），⛔ 不是「一个跟一个不跟」。iOS 上「地区」是唯一那个旋钮，标识符跟着它变。
///
/// ## 实测：造一个格式化器要多少钱（⛔ 别凭印象说「贵」或「便宜」）
///
/// **宿主侧**（macOS 26.5.2 / Foundation，`swift -O`，预热 200 次后 5 轮 × 5000 次取最好一轮）：
/// · 造 `.decimal`（含护栏）**8.32 µs** · 造 `.currency`（含两条护栏）**32.64 µs**；
/// · 复用已建好的那个 `string(from:)` **0.47 µs** · `NSCache` 命中 **0.08 µs**；
/// · 读一次 `Locale.autoupdatingCurrent.identifier`（本戳的全部成本）**0.02 µs**。
/// **iOS 26.5 模拟器侧**（iPhone 17，**Debug 未优化**，同样的量法，⚠️ 同一台机器两趟之间
/// 抖动近 2 倍 ⇒ ⛔ 只拿它判**量级**，别把它写成定数）：造 `.decimal` **12.81 / 23.22 µs** ·
/// 造 `.currency` **52.87 / 66.21 µs** · 缓存命中 **0.31–0.43 µs** · 读戳 **0.11–0.17 µs**。
///
/// ⭐ **2026-09-08 订正轮同机又量了一遍**（iPhone 17 / iOS 26.5 Debug 未优化，同样的量法）：
/// 造 `.decimal` **7.77 µs** · 造 `.currency` **28.83 µs** · 复用 `string(from:)` **0.69 µs** ·
/// 缓存命中 **0.35 µs** · 读地区戳 **0.11 µs** —— 与上面那一组同量级，⛔ 仍然只判量级。
///
/// ⚠️⚠️ **这里原来写的是「金额每行一个，一屏 200 行 = 200 × 53 µs ≈ 10.6 ms/帧 —— 掉帧」，
/// 前提与结论**两头都错**，2026-09-08 订正轮拿真实行数重算：**
/// · **行数**：iPhone 17 屏 **402 × 874pt @3x**（本轮同机实测），账单行高实测
///   默认档 **63.0pt** / 紧凑档 **52.0pt**（`DisplayVariantUITests` 那块碑上的同机同款实测）
///   ⇒ 就算整屏从上到下全是账单行、导航条 / 月份切换器 / 标签栏 / 日分段头一概不占地方，
///   也只有 ⌊874 ÷ 63.0⌋ = **13 行**（默认档）· ⌊874 ÷ 52.0⌋ = **16 行**（紧凑档）。
///   这是**几何上限**，真实一屏比它更少 —— ⛔ 200 这个数在这个 App 上根本不存在。
/// · **重算**：上限 16 × 28.83 µs ≈ **0.46 ms/帧**；换上一轮记的抖动上沿 66.21 µs 也只有
///   **1.06 ms/帧**。一帧的预算 60 Hz 是 16.7 ms、120 Hz 是 8.3 ms ⇒ **⛔ 不掉帧。**
/// ⇒ ⛔ **别再拿「掉帧」当留缓存的理由。** 这组数**能**说的只有一句：不缓存不是免费的
///   （每行一次 `.currency` ≈ 29 µs，是复用那一支 0.69 µs 的四十倍），但离掉帧还很远。
///
/// ⭐⭐ **真正撑住「两侧都留缓存」的是结构，⛔ 不是这几个 µs**：只要两侧的**存法**不同，
///   地区一改就会一个先跟一个后跟（上面 ③ 那一格就是实测出来的样子）。
///   ⇒ 两侧一起走这份带戳的缓存，是唯一同生同死的写法。计数一屏只有 **3** 个出口
///   （3 × 7.77 µs ≈ **0.02 ms**，本来就无所谓）—— 它跟着走是为了**口径**，⛔ 不是为了省时间。
enum RegionKeyedFormatterCache {

    /// ⚠️ 用 `NSCache` 而不是裸字典：这是个全局，多线程读写裸字典会崩
    /// （同 `MoneyRounding.cache` 那条）。`NumberFormatter` 本身自 iOS 7 起线程安全。
    private static let cache = NSCache<NSString, NumberFormatter>()

    /// 缓存键：`用途|地区身份戳`。⛔ 别把 `|` 换成字母数字 —— 币种码与 locale 标识符里
    /// 都可能出现字母、下划线与连字符，分隔符必须是它们两边都不会有的那一个。
    static func key(_ name: String, region: Locale) -> String {
        "\(name)|\(region.identifier)"
    }

    /// 取一个已配好护栏的格式化器；缓存里没有就用 `make` 造一个存进去。
    ///
    /// - Parameters:
    ///   - name: 用途（金额那一支是 `currency:<码>`，计数那一支是 `count`）。
    ///   - region: 地区。**屏幕上的两个出口都吃默认值**（`.autoupdatingCurrent` = 设备地区）；
    ///     显式传别的只给测试 —— 测试要能在**一个进程里**造出「地区换了」这一幕。
    ///     ⚠️ 它可能是个**活代理**（`.autoupdatingCurrent` 就是），所以本函数**只读它一次**，
    ///     见下面那节。
    ///   - make: 怎么造。⚠️ 拿到的是那次读取的**快照**、⛔ 不是调用方传进来的那个对象本人；
    ///     ⛔ 也别在闭包里再读一次全局地区（那样键与内容又会取自两次不同的读取）。
    ///
    /// ## ⭐⭐ 「结构性排除一个跟一个不跟」的最后一格：地区**只读一次**（2026-09-08 收尾轮补做）
    ///
    /// 屏幕上那两个出口传进来的 `region` 恒是 `.autoupdatingCurrent` —— 它**不是一个地区值，
    /// 是一个活代理**（会自己跟着系统走的对象）。改动前本函数对它读了**两次**：
    /// · **读①**：`key(name, region:)` 里的 `region.identifier` —— 做键；
    /// · **读②**：`make` 里的 `NumberFormatter.locale = region` 与护栏读的
    ///   `f.groupingSeparator` / `f.currencyGroupingSeparator` —— 由那个代理在**建的那一刻**再解一次。
    /// ⇒ 两次之间地区若变，这一条就**落在旧地区的键上、装着新地区的内容**。
    ///
    /// ⭐ **实测那一格**（iOS 26.5 模拟器 iPhone 17，`OverviewChipTruncationTests` 的 ⑦-d 那条
    /// 在**改动前**的红报文，逐字）：A = sv_SE 做键、`make` 那一刻已翻到 B = en_GB ⇒
    /// 计数 `(cachedCountText → "1,000") == (freshKeyCount → "1<U+202F>000")`、
    /// 金额 `(cachedMoneyText → "€1,000.00") == (freshKeyMoney → "1<U+202F>000,00<U+00A0>€")`
    /// —— 存在 `…|sv_SE` 这个键上的那一条印的是 **en_GB 的字**。
    /// ⭐⭐ 更狠的是它**永久绕过 `DigitGroupingGuard`**：en_GB 的分组符是逗号 ⇒
    /// `tightened` 返回 nil、护栏**一个字节都不写** ⇒ 这一条回到 sv_SE 的键上之后，
    /// 分组符跟着 locale 落回 sv_SE 的**裸 U+00A0** —— 屏幕上那条「读成两个数」的宽缝又回来了，
    /// 正是裁定 221「补做那一刀」的全部意义所在。而且它会一直躺在缓存里，直到下一次驱逐。
    ///
    /// ⭐ **「落回裸 U+00A0」这一句 2026-09-08 收尾轮补成了实测**（⛔ 上一版是机理推演，
    /// 却紧贴在上面那格实测正下方 —— 读者会当成实测）。⚠️ 它是两半，两半的证据不是同一份：
    /// · **后半「护栏一个字节都没写 ⇒ locale 一变就落回那个地区的裸符号」——本轮直接实测**
    ///   （探针跑完即删；**宿主 macOS 26.5.2 Foundation 与 iPhone 17 / iOS 26.5 模拟器两侧同数**）：
    ///   拿 `TransactionListView.makeCountFormatter` / `MoneyFormatter.makeFormatter` 在
    ///   **en_GB** 上各建一个（护栏确实一个字节没写，分组符停在 `,`），再把 `f.locale`
    ///   换成 sv_SE —— `1000` 从 `1,000` 变成 **`1<U+00A0>000`**、`€1,000.00` 变成
    ///   **`1<U+00A0>000,00<U+00A0>€`**，而 sv_SE 现造的应是 `1<U+202F>000` /
    ///   `1<U+202F>000,00<U+00A0>€`。**对照组**（同两侧）：建于 sv_SE（护栏写了 U+202F）
    ///   再把 locale 换成 en_GB，印的**仍是** `1<U+202F>000` —— 设死的那一格不跟，
    ///   这正是上面那条「同一个格式化器自己成混种」的另一半。
    /// · **前半「活代理会自己跟着系统翻回 A」的实证是 ⑦-c 那一批的真·地区切换实拍**
    ///   （`simctl` 改地区 + darwin 通知 + 跑 RunLoop：裁定 221「2026-09-08 收尾」那一节的第 ④ 幕 ——
    ///   那一节 2026-10-02 压缩过，原文用 `git show 60eb5c8f:docs/experience-rulings.md` 取）。
    ///   ⚠️⚠️ ⛔ **别拿 `FlippingLocale` 那种 `NSLocale` 替身去复现前半**：本轮实测（同两侧）——
    ///   替身在格式化器建完**之后**再改它的答案，`f.groupingSeparator` **一动不动**
    ///   （仍是建那一刻的 `,`，印 `1,000`）⇒ 替身够得着「建的那一瞬翻了」，
    ///   ⛔ 够不着「建完之后又翻回来」（`NumberFormatter` 只认系统那条地区变更通知，
    ///   自造的 `NSLocale` 子类发不出它）。
    ///
    /// **修法（今天这份代码）**：先把地区取成**快照** `Locale(identifier: region.identifier)`，
    /// 键与 `make` 都吃这个快照 ⇒ **全局地区只读一次、键与内容同源**。
    /// ⚠️ 窗口本来只有「读① → 建完」这几微秒（同机 `.currency` **28.83 µs** /
    /// `.decimal` **7.77 µs**）—— ⛔ 但「窄」不等于「没有」，这一刀把它关成零。
    ///
    /// ### ⚠️ 这一刀的副作用，自己核清楚了再抄（⛔ 别只读上面那句「同源」）
    ///
    /// · **缓存里的格式化器从此不是活代理了**：`f.locale` 是个定值。
    ///   **稳态行为一个字节不变** —— 地区没改时快照恒等于代理当刻的值；地区改了则**键**跟着变、
    ///   老条目取不到、按新快照重建。⇒ 「跟不跟得上」由**键**负责，⛔ 不再由 locale 的活性负责。
    ///   ⭐ 这反而更严：改动前那个活代理会让**同一个格式化器自己成为混种**
    ///   （被设死的分组符不跟、没设死的小数点与货币模式跟着走 —— 整段在上面那节实测里）；
    ///   快照之后它要么整个是旧的、要么整个是新的，⛔ 没有半新半旧这一档。
    /// · **那个戳的盲区与快照的盲区从此是同一个**（两者都取 `Locale.identifier`）：
    ///   哪天数字符号能脱离标识符单独改，键看不见、快照也看不见 ⇒ 仍然「都不跟」，
    ///   ⛔ 不可能一个跟一个不跟。改动前是键看不见、locale 看得见 —— 那才是分家。
    /// · **两条 `make` 的 locale 语义过了一遍**（⛔ 没有哪一格依赖「活」这个性质）：
    ///   `MoneyFormatter.makeFormatter(code:locale:)` 只在建的那一刻读 locale 解三条护栏；
    ///   `TransactionListView.makeCountFormatter(locale:)` 同款。两支本来就被测试拿**固定**
    ///   locale 调着（`MoneyFormatterGuardTests` / ⑦-b），固定 locale 正是快照。
    /// · ⚠️⚠️ **上一版这里写的是「逐条过了一遍」，而它恰恰漏了一格 —— 2026-09-08 收尾轮补做**：
    ///   过的只是两条 `make`，⛔ **没过造串那一侧的三句兜底**。今天全仓读回 locale 的就这三句，
    ///   逐条列全：
    ///   · `TransactionListView.countNumberText(_:using:)` 的
    ///     `count.formatted(.number.locale(f.locale ?? .autoupdatingCurrent))` ——
    ///     本来就取自 `f`，换快照之后与主串同源，✅ 一个字没改；
    ///   · `MoneyFormatter.string(_:code:using:)` 与 `signedString(_:code:using:)` 的两句
    ///     `.formatted(.currency(code:)…)` —— ⛔ **上一版不带 `.locale(…)`、读的是全局活代理**
    ///     ⇒ 主串吃快照、兜底吃代理，**两者不再同源**。本轮各补一句
    ///     `.locale(f.locale ?? .autoupdatingCurrent)` 补平（`f` 的 locale 就是那个快照）。
    ///   ⭐ **实测这一句差在哪**（探针跑完即删；**宿主 macOS 26.5.2 Foundation 与
    ///   iPhone 17 / iOS 26.5 模拟器两侧同数**；设备地区 **en_PT**，`f` 拿固定 **sv_SE**、
    ///   `code = "EUR"`、值 `1000`）：主串 `1<U+202F>000,00<U+00A0>€` ·
    ///   **旧**兜底 `€1<U+00A0>000,00`（en_PT —— 连币种符号在前在后都不同）·
    ///   **新**兜底 `1<U+00A0>000,00<U+00A0>€`（sv_SE，与主串同一个地区）；
    ///   带号那一支同形：旧 `+€1<U+00A0>000,00` / 新 `+1<U+00A0>000,00<U+00A0>€`。
    ///   ⚠️ 补平的是**地区**、⛔ 不是分组符：新兜底那个缝仍是**裸 U+00A0**
    ///   （护栏挂在格式化器上，FormatStyle 上挂不了）—— 与 `countNumberText` 那句兜底的
    ///   处境逐字相同，两处都在自己那一行上写着。
    ///   ⚠️ **这三句兜底本轮一次都没被走到过**（⛔ 别读成「修了一个正在掉下去的坑」）：
    ///   `NumberFormatter.string(from:)` 在两侧各试 **9** 个形状（`0` / `1234.5` / NaN /
    ///   `+∞` / `−∞` / `greatestFiniteMagnitude` / `leastNonzeroMagnitude` / `-0.0` /
    ///   `NSDecimalNumber.notANumber`）**一次都没还 nil**（NaN 印 `NaN`、无穷印 `+∞` / `-∞`）；
    ///   连把格式化器弄坏也不还 nil —— 币种码给 `ZZZZZZ` 印 `ZZZ<U+00A0>1<U+202F>234,50`、
    ///   locale 给 `xx_YY_ZZ_bogus` 印 `€<U+00A0>1234.50`。
    ///   ⇒ 这一刀补的是**结构上的同源**，⛔ 不是一条在案的错串；⛔ 但也别据此把 `??` 那一支
    ///   删掉（返回值的类型就是 Optional，「没见过 nil」⛔ 不等于「不可能 nil」）。
    /// · **实测「快照 ≡ 代理」**（探针跑完即删；**宿主 macOS 26.5.2 Foundation
    ///   与 iPhone 17 / iOS 26.5 模拟器两侧同数**，两处的地区都是 **en_PT**；
    ///   2026-09-08 收尾轮**整份重测**，⛔ 不是照抄上一版）：
    ///   `Locale(identifier: Locale.autoupdatingCurrent.identifier)` 与代理本人在 `.decimal`
    ///   与 `.currency`（EUR）两档上，`1234567.89` 印出的串**逐字节相同**。
    ///   ⚠️⚠️ **下面两组串分属两个口径，⛔ 别混着读**（上一版把裸输出与同一块碑上「屏幕上」
    ///   那些 U+202F 并排放着、一个字没标 —— 读者会以为屏幕上是宽缝）：
    ///   · **护栏之前的裸格式化器输出**（这一格才是「快照 ≡ 代理」的判据本体；两档的
    ///     `groupingSeparator` 与 `currencyGroupingSeparator` 都是 **U+00A0**）：
    ///     `1<U+00A0>234<U+00A0>567,89` 与 `€1<U+00A0>234<U+00A0>567,89`；
    ///   · **护栏之后 = 屏幕上真正印的那两串**（走 `makeCountFormatter` / `makeFormatter`，
    ///     `DigitGroupingGuard` 把 U+00A0 收成 **U+202F**）：
    ///     `1<U+202F>234<U+202F>567,89` 与 `€1<U+202F>234<U+202F>567,89`。
    ///   ⇒ **快照与代理在护栏前后都逐字节相同**，两档四串一格不差。
    ///   ⚠️ 这条只测了**这一个地区**，⛔ 别把它读成「所有地区都逐字节相同」。
    ///   ⚠️ 也⛔ 别把它读成「快照永远追得上代理」—— 它恰恰是**追不上**的（那正是这一刀要的），
    ///   追不追得上由**键**负责：地区一改键就变、老条目取不到。
    ///
    /// ⚠️ 钉这条的是 `OverviewChipTruncationTests.cachedFormatterMatchesTheRegionItsKeyClaims`（⑦-d）。
    static func formatter(_ name: String,
                          region: Locale = .autoupdatingCurrent,
                          make: (Locale) -> NumberFormatter) -> NumberFormatter {
        // ⭐ 全局地区**只读这一次**：往下键与 `make` 吃的都是这个快照，⛔ 不是那个活代理
        //   （整段理由与副作用在上面那节碑上）。
        let snapshot = Locale(identifier: region.identifier)
        let cacheKey = key(name, region: snapshot) as NSString
        if let hit = cache.object(forKey: cacheKey) { return hit }
        let made = make(snapshot)
        cache.setObject(made, forKey: cacheKey)
        return made
    }

    /// ⚠️ **只给测试**：把缓存整个清空 —— `NSCache` 在内存压力下被系统清掉时就是这个形状。
    /// ⛔ 别在视图或 Services 里调它（清了只是让下一次取用多花一次 `make` 的钱，
    /// 屏幕上一个字节不会变 —— 这正是上面那条判据要保证的）。
    static func evictAllForTesting() { cache.removeAllObjects() }
}

// MARK: - MoneyFormatter（金额串的字符级护栏）

/// **金额串里那两个容易读错的字符**：真减号与窄空格。2026-09-03 组件定稿新增（简报 §4.2-10）。
///
/// ## 它解决什么
///
/// · **负号**：ASCII 的 `-`（U+002D HYPHEN-MINUS）在等宽数字列里比 `+` 窄一截，
///   一列数字里正负两行的数位对不齐；真减号 `−`（U+2212 MINUS SIGN）与 `+` 等宽等高。
/// · **千分位**：某些 locale 会把千分位解成**普通空格**（U+0020），而普通空格是
///   合法折行点 ——「€8 433,46」有机会断成两行、被读成两个数。窄不折行空格
///   `U+202F` 既不折行又更窄。
///
/// ## 硬规矩（⛔ 三条都不许打折）
///
/// 1. **真减号**：把 locale **自己那个减号串**里的 ASCII 连字符（U+002D）换成 U+2212，
///    别的字节原样。为什么不是整串硬写成 `"\u{2212}"`（打底那版的写法）：he / fa / ar 一族的
///    减号串自带双向记号（`\u{200E}-` / `\u{061C}-`），整串覆盖会把记号一起吃掉；
///    fi / sv / fa 等 **24 个** locale 的减号本来就是 U+2212，这一条对它们零变化。
///    本机实测（macOS 26.5.2 / Foundation，`.currency` 档，2026-09-03 验收轮 1，
///    40 个 locale × 6 个币种 × 10 个金额 = **2400 例**）：这样设过之后，正数与零和
///    `.formatted(.currency)` **逐字节相同**（2400 例零差），负数只差那一个字符。
/// 2. **千分位**：locale 解出 **U+0020 或 U+00A0** 时换成 U+202F，其余（逗号 / 点 / 撇 /
///    本来就是 U+202F 的 fr 一族）一个字节不动。
///    ⚠️ 2026-09-03 验收轮 1 把 U+00A0 也纳了进来（打底批只认 U+0020、把 U+00A0 记成待裁定）：
///    U+0020 与 U+00A0 在屏幕上**逐像素同宽**（SF 13pt 下都是 3.58pt ≈ 0.44 个数字位，
///    `Numerals` #12 的判据是 ≤ 0.3），眼睛都会把「£1 057,87」读成两个数 ——
///    U+00A0 只解决了折行，没解决读数。本机的地区（en_PT）解出的就是 U+00A0。
///    ⭐⭐ **这一条 2026-09-08 起不是金额独有的**（裁定 221 补做）：判据本体搬去
///    `DigitGroupingGuard`，**计数出口吃的是同一份**（理由就是上面那条「纯视觉」——
///    它对「第 1 000 笔账」逐字成立）。本支这里只剩两句调用，⛔ 别在这里重新判一次。
///    ⚠️ 金额侧的行为**逐字节没变**：同一个条件、同一个值，全 ICU 普查也在那块碑上原样。
/// 3. ⛔ **不对输出串做 `replace`**：金额串里的空格不止一种含义（`8.433,46 €` 里币种前面
///    那个是 U+00A0，替掉它就动了币种位）。判据必须问格式化器**自己**的分隔符属性。
///    ⚠️ `signedString` 里「把减号串换成正号串」那一步，换的是**本函数自己刚造出来的那一串**里
///    **自己刚设进去的那一个**减号串 —— 定点、可预期，不是这一条判掉的那种写法
///    （那种是对整串输出替换连字符，会波及日期区间的破折号）。理由与实测在它自己那块碑上。
///
/// ## 本机实测：第 2 条会在哪些 locale 上走进去
///
/// ⇒ 整段（货币档与十进制档两组全 ICU 普查数）住在 `DigitGroupingGuard` 那块碑上，
/// ⛔ **这里不复述** —— 一个数抄两处，改一处就是下一条自相矛盾的碑。
/// 一句话（**@ `currencyCode = "EUR"`** —— ⚠️ 货币档那一行的数吃币种码，前提别漏，
/// 换成 GBP / USD 是 192 / 52）：货币档 1062 个 locale 里 U+00A0 **193** 个（本机 en_PT 在内）、
/// fr 一族的 U+202F **51** 个本来就对，⇒ 这条分支对那 193 个生效，其余零变化。
///
/// ## 迁移（2026-09-03 验收轮 1 做了一半，2026-10-18 U84 迁完）
///
/// `SignedAmountText.money` —— 全 App 的「Double → 金额串」出口 —— 从此走本支，于是账单行 /
/// 日分段头 / 眉题右值 / 锚点块附注 / 状态卡右值全部跟上；账单 / 分析 / 回顾 / 分币种 / 钱包
/// 五页里直接调 `.formatted(.currency(code:))` 的调用点同批迁完（差额那一族走 `signedString`）。
/// ⭐ **2026-10-18（U84）剩下的 39 处一次迁完**：Services 层 12 处（`BudgetStore.lineText` 2 /
/// `SavingsGoalStore` 4 / `SaveInsight` 2 / 助手流水 `AssistantActionRecord` 3 / 确认卡 `ConfigValue.money` 1）、
/// 助手页 15、AA 计算器 5、次数统计卡 / 草稿确认卡 / 借出借入门确认卡 / 存入流水行 / 快捷指令确认摘要 /
/// 快捷指令回执卡 / widget 金额位各 1。三处原来先套一层 `MoneyRounding.round`
/// 的（存入流水行、助手页榜单行、widget 金额位）那一层一并去掉 —— 本支第一步就取整，再套一层是同一件事做两遍。
/// 今天全仓 `.formatted(.currency` 只剩三处、全是登记过的：本支下面两句同源兜底（`??` 那一档）+ widget 空月的
/// 零位单位（`MonthSpendWidget.zeroMoney`，永久例外）；`scripts/check-money-locale.py` 的裸 currency 门是**零基线**
/// （任何文件新增一处就红）。`StoredValueView` 在此之前就已经走本支（它头上那句「还没迁」是过期话）。
/// 断言 `"-"` 的测试已改成 U+2212（简报 §4.2-30）；四语实截在验收轮 1 的交付里；
/// U84 的改前改后读者与实测在 `docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/`。
///
/// ⚠️ locale 固定 `.autoupdatingCurrent`（**设备地区**，不是 App 语言）——
/// 仓里那条「日期跟 App 语言、金额跟设备地区」的约定，机检读者是
/// `scripts/check-money-locale.py`（本支的两个造串函数登记在它的 `MONEY_PRODUCERS` 里）。
/// ⛔ 别给屏幕上的出口开 `locale:` 参数；带 `using:` 的重载只给测试拿固定 locale 验护栏。
enum MoneyFormatter {

    /// U+2212 MINUS SIGN。与 `+` 等宽等高。
    static let minusSign = "\u{2212}"

    // ⭐ 下面四个是 `DigitGroupingGuard` 的**转发**，⛔ 不是第二份定义
    //   （2026-09-08 判据搬家：金额与计数共用一份，理由整段在那块碑上）。
    //   留着这四个名字是为了让金额侧既有的调用点与断言**一个字都不用改**。
    /// U+202F NARROW NO-BREAK SPACE。窄、且不折行。
    static let narrowNoBreakSpace = DigitGroupingGuard.narrowNoBreakSpace
    /// U+0020 SPACE —— 会被换掉的那两个之一（见第 2 条）。
    static let plainSpace = DigitGroupingGuard.plainSpace
    /// U+00A0 NO-BREAK SPACE —— 会被换掉的那两个之二：与 U+0020 逐像素同宽（见第 2 条）。
    static let noBreakSpace = DigitGroupingGuard.noBreakSpace
    /// 第 2 条要换成 U+202F 的分隔符。判据是**看起来有多宽**，不是折不折行。
    static let rewrittenGroupingSeparators = DigitGroupingGuard.rewrittenSeparators

    /// 配好护栏的格式化器（默认吃**设备地区**）。
    ///
    /// ⚠️ 缓存与失效整份住在 `RegionKeyedFormatterCache`（⛔ 别在这里另存一份）：
    /// 键是「币种码 **× 地区身份戳**」，2026-09-08 收尾批加上后一格 ——
    /// 原来的键只有币种码，locale 在建那一刻钉死，用户中途换地区之后金额要等
    /// `NSCache` 被内存压力清掉才跟得上，而计数那一支（进程级 `static let`）永远跟不上
    /// ⇒ 同一屏一宽一窄。整段理由与实测在那块碑上。
    /// ⚠️ 稳态下**行为逐字节不变**：同一个 locale、同一条 `makeFormatter`，只是键多了一格。
    /// ⚠️ **2026-09-08 收尾轮又补一格**：缓存那一支拿到的 locale 是**快照**、⛔ 不再是活代理
    ///   （`.autoupdatingCurrent` 会自己跟着系统走）—— 稳态仍然逐字节不变，
    ///   变的是「建的那一瞬地区翻了」那一格不再存出混种。整段在 `RegionKeyedFormatterCache
    ///   .formatter(_:region:make:)` 那块碑上。
    ///
    /// - Parameter region: **屏幕上的金额一律吃默认值**；显式传别的只给测试
    ///   （测试要能在一个进程里造出「地区换了」这一幕）。⛔ 别在视图里传。
    static func formatter(for code: String, region: Locale = .autoupdatingCurrent) -> NumberFormatter {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return RegionKeyedFormatterCache.formatter("currency:\(code)", region: region) {
            makeFormatter(code: code, locale: $0)
        }
    }

    /// 无缓存版，`locale` 显式给。**只给测试**对着固定 locale 验三条护栏用
    /// （屏幕上的金额一律经 `formatter(for:)` 吃设备地区）。⛔ 别在视图里调它。
    ///
    /// ⭐ **空币种码护栏**（2026-10-18 U84 第 1 步）：币种码去掉空白后为空时，造的是 `.decimal` 档、
    /// ⛔ 不是 `.currency` 档 —— `.currency` 档拿到空码会**回落成 `locale` 自己的币种**，于是一笔没有币种的账
    /// 被编出一个币种（macOS 27 宿主探针实测：`1234.5` 在 en_PT 印「€1 234,50」、en_GB 印「£1,234.50」）。
    /// 改后那一档不带任何币种符号，位数按 `MoneyRounding.minorUnits("")`（空码回落 2 位），真减号与
    /// 千分位两条护栏照旧（en_PT `1 234,50`、千分位 U+202F）。改前那条裸路径 `.formatted(.currency(code: ""))`
    /// 印的是不带符号的「1234.5」（同一探针）—— 「不编造币种」这一点两边一致，改后只是把数位写法收回到
    /// 全 App 同一套。⚠️ 护栏住在这里而不是 `string(_:code:using:)` 里：缓存那一支（`formatter(for:)`）与
    /// 测试那一支都经过这一个工厂；带 `using:` 的重载照旧信任调用方递进来的那个格式化器。
    /// 可达性低：落库与导入都把空码回落成本币（`TransactionManager` 的写入守卫）、一句话记账读不出币种时
    /// 就是主币种（`LedgerSentenceDraft.currency` 恒非 nil）。读者 `financeTests/MoneyFormatterOutletTests.swift`。
    /// 数字与输出证据：`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/probe/`。
    static func makeFormatter(code: String, locale: Locale) -> NumberFormatter {
        // 与 MoneyRounding.minorUnits 相同口径，缓存与实际格式化都使用规范码。
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let f = NumberFormatter()
        if code.isEmpty {
            f.numberStyle = .decimal
            f.locale = locale
            let digits = MoneyRounding.minorUnits(code)
            f.minimumFractionDigits = digits
            f.maximumFractionDigits = digits
            f.minusSign = (f.minusSign ?? "-").replacingOccurrences(of: "-", with: minusSign)
            DigitGroupingGuard.apply(to: f)
            return f
        }
        // ⚠️ 下面这三句的顺序与 2026-10-18 之前逐字相同（空码那一支是另起的一档，⛔ 别把它们揉到一起）。
        f.numberStyle = .currency
        f.locale = locale
        f.currencyCode = code
        // ① 真减号：只换减号串里的 ASCII 连字符，双向记号原样（整段理由在类型碑上）。
        f.minusSign = (f.minusSign ?? "-").replacingOccurrences(of: "-", with: minusSign)
        // ② 千分位：**问过再改**。`.currency` 档用的是 `currencyGroupingSeparator`，
        //    但两支在本机所有 locale 上解出的值相同 —— 两支都问，免得哪天分家。
        //    ⚠️ iOS 26.5 模拟器实测（2026-09-03 验收轮 1 探针，sv_SE / en_PT / de_CH / en_GB 四例）：
        //    货币串**只读 `currencyGroupingSeparator`**，单设 `groupingSeparator` 对货币串零效果；
        //    设了 `currencyGroupingSeparator` 之后 sv_SE 印「8 433,46 €」千位是 U+202F、
        //    币种前那个 currency spacing 仍是 U+00A0（护栏③要的正是这个）。
        //    ⚠️ 2026-09-08 判据搬去 `DigitGroupingGuard`：条件与值一个字节没变
        //    （`tightened` 命中时给的就是 U+202F、不命中时返回 nil ⇒ 这里一个字节都不写）。
        if let tight = DigitGroupingGuard.tightened(f.currencyGroupingSeparator) {
            f.currencyGroupingSeparator = tight
        }
        DigitGroupingGuard.apply(to: f)
        return f
    }

    /// 金额 → 屏幕上那串钱（带护栏）。
    ///
    /// ⚠️ **先 `MoneyRounding.round`**，理由与 `SignedAmountText.money` 逐字相同
    /// （银行家舍入 vs 就近舍入会让同一笔钱在两处印出两串字）。
    /// money-blur: 只造串 —— 糊在消费点，⛔ 别在这里挂。
    static func string(_ value: Double, code: String) -> String {
        string(value, code: code, using: formatter(for: code))
    }

    /// 同上，格式化器由调用方给（测试用 `makeFormatter(code:locale:)` 造一个固定 locale 的）。
    static func string(_ value: Double, code: String, using f: NumberFormatter) -> String {
        let rounded = normalizedZero(MoneyRounding.round(value, to: code))
        return f.string(from: NSNumber(value: rounded))
            // 兜底：`NumberFormatter` 的返回值是 Optional。给不出串时退回 FormatStyle，
            // ⛔ 不返回空串（一行没有金额的账比一行少了负号的账糟得多）。
            // ⭐ **locale 取自 `f` 自己，⛔ 不读全局**（2026-09-08 收尾轮补；同
            //   `TransactionListView.countNumberText(_:using:)` 那句兜底的写法）：
            //   `f` 的 locale 是缓存那一支给的**快照**，而 `.currency(code:)` 不带 locale 时
            //   吃的是 `Locale.autoupdatingCurrent` —— 那样主串吃快照、兜底吃活代理，
            //   两者不同源。⚠️ 这一档**仍然没有分组符护栏**（FormatStyle 上挂不了），
            //   同 `countNumberText` 那一句：一行没有金额比分组符宽一格糟得多。
            // ⚠️⚠️ **这一句会撞 `scripts/check-money-locale.py` 的断言①**
            //   （「`.formatted(.currency…)` 语句里不许出现 `.locale(`」）——
            //   本轮把这个**逐字形态**登记进了那个脚本（`SAME_SOURCE_LOCALE` +
            //   `SAME_SOURCE_HOMES`），⛔ 不是把断言①关掉：同批还加了一条新约束
            //   （这个形态只许出现在本文件里），且 `.locale(appLocale…)` /
            //   `.locale(.autoupdatingCurrent)` 这些**照旧红**（三条变异探针各红一次实证过）。
            //   ⛔ 别照抄这一行去别的文件 —— 那个脚本会当场红。
            // money-blur: 兜底也只造串 —— 糊在消费点（与上面那一支同一句话）。
            ?? rounded.formatted(.currency(code: code).locale(f.locale ?? .autoupdatingCurrent))
    }

    /// **带正负号的差额串**（「比8月 +£120,00」/「比8月 −£30,00」）—— 替掉改版前散在
    /// 账单页 / 回顾页的 `.formatted(.currency(code:).sign(strategy: .always(showZero: false)))`
    /// （那条路的负号是 U+002D，正是总指挥点名 a 里 hero 副行那个 4.33pt 的短横）。
    ///
    /// ## 正号落在负号的位置上
    ///
    /// 正数不是「`+` 拼在最前面」：de_CH / fr_CH 一族把符号放在币种**后面**
    /// （`CHF +8'433.46`），es_MX 一族在 ISO 码与数字之间有 ICU 的 currency spacing
    /// （`+GBP 8,433.46`）。本机实测（同类型碑那 2400 例）：
    /// · 前拼 `"+"`：**240 例**与 `.sign(strategy: .always)` 不同（de_CH / fr_CH / nl_NL / he_IL / fa_IR…）；
    /// · 改 `positivePrefix`：**157 例**不同 —— 自定义前缀会让 ICU 不再插 currency spacing
    ///   （es_MX 印成 `+GBP8,433.46`）；
    /// · **取 −|v| 的排版、把格式化器自己刚放进去的那个减号串换成它自己的正号串**：**0 例**不同。
    /// ⇒ 用第三种。它替换的是自己刚造的串里自己刚设的那个减号串（含双向记号整串换），
    ///   ⛔ 不是简报判掉的「对输出全局 replace 连字符」（那种会波及日期区间的破折号）。
    ///
    /// 零不带号（与 `showZero: false` 同款）；负数就是 `string(_:code:)` 的负数（U+2212）。
    /// money-blur: 只造串 —— 糊在消费点（账单页 `StatBlock.caption` / `AnchorBlock.note`、回顾页 `factLine`）。
    static func signedString(_ value: Double, code: String) -> String {
        signedString(value, code: code, using: formatter(for: code))
    }

    /// 同上，格式化器由调用方给（测试用）。
    static func signedString(_ value: Double, code: String, using f: NumberFormatter) -> String {
        let rounded = normalizedZero(MoneyRounding.round(value, to: code))
        guard rounded > 0 else { return string(rounded, code: code, using: f) }
        guard let minus = f.minusSign, let plus = f.plusSign,
              let mirrored = f.string(from: NSNumber(value: -rounded)),
              mirrored.contains(minus)
        else {
            // 兜底同 `string(_:code:using:)`：给不出串时退回 FormatStyle（负号会是 U+002D，
            // 但那已经是「格式化器坏了」的档，不是常态）。
            // ⭐ locale 同样取自 `f` 自己、⛔ 不读全局（理由与上面那一支逐字相同）。
            // money-blur: 兜底也只造串 —— 糊在消费点（同上）。
            return rounded.formatted(.currency(code: code)
                .sign(strategy: .always(showZero: false))
                .locale(f.locale ?? .autoupdatingCurrent))
        }
        return mirrored.replacingOccurrences(of: minus, with: plus)
    }

    /// −0 归零 —— 一个「负的零」是账本里最不该出现的数。`-0.0 == 0` 为真，所以一句比较就归了。
    ///
    /// ⭐ **2026-10-18 起它是第二道保险**：`MoneyRounding.round` 在根上把 −0 收成 +0（N-W1），
    /// 从那条路出来的数不会再是 −0.0；这一句兜的是**不经那条路进来的** −0（例：旧版本写下的 widget 快照里存着的 `-0`，
    /// 快照 JSON 往返照样解回 −0.0）。
    /// ⚠️⚠️ **订正（N-W2）**：上一版这里写「`NumberFormatter` 印「−£0,00」，而 `.formatted(.currency)` 印「£0,00」」——
    /// **后半句是错的**。基线 cd017f03 上实测（iOS 27.0 与 iOS 26.1 模拟器两台、设备地区 en_PT，两台逐字相同；
    /// macOS 27.0.1 宿主同串）：`(-0.0).formatted(.currency(code: "GBP"))` 印 `-£0,00`（en_PT）/ `-£0.00`（en_GB），
    /// 配好护栏的 `NumberFormatter`（本支 `makeFormatter`）印 `−£0,00`（U+2212）——**两条路都印负号**，
    /// 换格式化器救不了它，只能在这一层把值归掉。同一台上 `(-0.0).formatted(.percent…)` 印 `-0%`、
    /// `max(0, -0.0)` 仍是 −0.0（锁屏表盘那条路，碑在 `OverviewWidgetSnapshot.budgetFraction`）。
    /// 证据（探针源码与两台输出）：`docs/validation/release-followup-2026-10-11/round2-2026-10-18/money/probe/`。
    private static func normalizedZero(_ value: Double) -> Double { value == 0 ? 0 : value }
}

//
//  CompactMoneyPrintTests.swift
//  financeTests
//
//  钉住**紧凑金额的舍入模式**（`MoneyRounding.compactPrint` / `compactPrintMarked`）——
//  也就是锁屏 `accessoryCircular` 那个圆里印出来的那个数。
//
//  ⭐ 这个文件存在的理由（§7-48，2026-08-25 R-AJ 结清）：
//  `.notation(.compactName)` 把金额压成量级尾数之后，那一次取整发生在**格式化器内部**，
//  走 Foundation 默认的**半偶**（banker's），而全 App 别处一律 `.toNearestOrAwayFromZero`。
//  `MoneyRounding.round(_:decimals:)` 只够得着「预取整」那一步，够不着尾数那一步。
//  轮 18 如实把它留成了「残留」，今天的修法是把那唯一一种模式**告诉格式化器本人**。
//
//  ⭐⭐ **2026-09-20 用户拍板：圆形档恒带一位小数**（「小的锁屏 widget 不要四舍五入，
//  显示的时候带一位小数点」）。位数落在 `MoneyRounding.compactFractionDigits`
//  （= `min(1, 币种最小单位位数)`：2/3 位币印 1 位、0 位币印 0 位）。
//  ⚠️ **平局点跟着位数搬家了**：0 位档的平局在「量级尾数正好 .5」（en_GB 2500，
//  当年实测半偶 `£2k` / 离零 `£3k`）；1 位档的平局在「尾数正好 .x5」——
//  en_GB 是 **1050**（本机实测：半偶 `£1.0k` / 离零 `£1.1k`）。
//  ⛔ **2500 在今天这一档测不出任何东西**：一位小数下它印 `£2.5k`，2499/2500/2501 同印。
//  ⛔⛔ **也别随手挑一个「尾数 x.x5」当平局** —— 十分位必须是**偶数**才有区分度：
//  `2550`（尾数 2.55）在**半偶下也进位到 2.6**，`at == away && at != near` 照样成立，
//  于是那条断言在半偶回来时不会变红（本轮真挑错过一次，七语逐条实测）。
//  1.05 / 1.25 / 2.45 ✓；2.55 / 25500 / 2550000 ✗。
//
//  ⛔ **判据刻意不写死本地化字面量**（除了少数几条本机实测在案的、标注了地区的）：
//  紧凑写法是 CLDR 数据，六语差别极大（en `£1k` / zh `£1万` / de `1 Mio. £` /
//  pt `1 mil £`），而且**同一个 en 也会因地区而变**（本机设备地区 en_PT 下印的是
//  大写 `£3K`）。写死字面量的话，这个文件哪天会红在「ICU 换了个写法」而不是
//  「舍入模式漂了」—— 而它要盯的是后者。
//
//  ⭐ 主判据是**平局方向**，与地区、与 ICU 版本都无关：
//     离零一步（2501）与平局（2500）必须**同印**，向零一步（2499）必须**不同印**。
//     半偶下 2500 会跟 2499 站一队，离零下它跟 2501 站一队 —— 一个字面量都不用写。
//
//  纯 Foundation，不碰 SwiftData / SwiftUI。
//

import Testing
import Foundation
@testable import finance

struct CompactMoneyPrintTests {

    /// 本机实测的**平局点**（GBP，**一位小数档**）：地区不同，`.compactName` 选的量级
    /// 也不同，于是「尾数正好 .x5」的那个金额也不同。
    /// 最早压缩点（2026-08-25 量、2026-09-20 在 1 位档复量**逐档相同**）：
    /// en/fr/es/pt = 1000、zh/ja = 10000、de = 1000000 ⇒ 平局点依次是 **1050 / 10500 / 1050000**
    /// （= 阈值 × 1.05；十分位 0 是偶数 ⇒ 半偶留在 `1.0`、离零跳到 `1.1`，七语逐条实测）。
    private static let ties: [(locale: String, tie: Double)] = [
        ("en_GB", 1_050), ("fr_FR", 1_050), ("es_ES", 1_050), ("pt_PT", 1_050),
        ("zh_Hans_CN", 10_500), ("ja_JP", 10_500), ("de_DE", 1_050_000),
    ]

    /// 串里的数字序列（分位号 / 币种符号 / `k`·`万`·`Mio.` 都不算）。
    ///
    /// ⭐ 拿它写断言就**不必写死本地化字面量**：`£292.9` / `292,9 £` / `292,9 £GB`
    /// 三个串的数位序列都是 `2929`，而「印了几位小数」恰恰只看数位。
    private static func digits(_ s: String) -> String { String(s.filter(\.isNumber)) }

    private static let allLocales = ["en_GB", "zh_Hans_CN", "ja_JP", "de_DE", "fr_FR", "es_ES", "pt_PT"]

    // MARK: ① 平局方向（这个文件的主判据）

    @Test("⚠️ 量级尾数正好 .x5 时**离零**取整：1050 与 1051 同印、与 1049 不同印")
    func tieRoundsAwayFromZero() {
        for (id, tie) in Self.ties {
            let locale = Locale(identifier: id)
            let at   = MoneyRounding.compactPrint(tie,     code: "GBP", locale: locale)
            let away = MoneyRounding.compactPrint(tie + 1, code: "GBP", locale: locale)
            let near = MoneyRounding.compactPrint(tie - 1, code: "GBP", locale: locale)
            #expect(at == away, "\(id)：平局 \(tie) 印「\(at)」，离零一步印「\(away)」，没站一队")
            #expect(at != near, "\(id)：平局 \(tie) 与向零一步印的是同一个「\(at)」—— 半偶又回来了")
        }
    }

    @Test("⚠️ 负数方向也是**离零**（-1050 → 更负的那一档，不是更接近零的那一档）")
    func negativeTieRoundsAwayFromZero() {
        for (id, tie) in Self.ties {
            let locale = Locale(identifier: id)
            let at   = MoneyRounding.compactPrint(-tie,     code: "GBP", locale: locale)
            let away = MoneyRounding.compactPrint(-tie - 1, code: "GBP", locale: locale)
            let near = MoneyRounding.compactPrint(-tie + 1, code: "GBP", locale: locale)
            #expect(at == away, "\(id)：负平局 \(-tie) 印「\(at)」，离零一步印「\(away)」")
            #expect(at != near, "\(id)：负平局 \(-tie) 与向零一步同印「\(at)」")
        }
    }

    @Test("非平局的值不受影响：1150 在两种模式下本来就同印（半偶 1.15→1.2，离零 1.15→1.2）")
    func nonTieValuesAreUnchanged() {
        // 1150 是**刻意**挑的：它是「看着像平局、其实两种模式同解」的那一档 ——
        // 尾数 1.15 的十分位是 1（奇数），半偶要进到偶数 1.2，离零也进到 1.2。
        // ⚠️ 这正是上面文件头那条陷阱的正面用法：**十分位是奇数的 .x5 没有区分度**，
        //   拿它当平局点会让 ① 那两条在半偶回来时不变红（本机实测 1150 两模式都印 `£1.2k`）。
        // ⚠️ 这一条在 0 位档的前身是 1500（半偶 1.5→2、离零也→2），2026-09-20 随位数换掉。
        let en = Locale(identifier: "en_GB")
        #expect(MoneyRounding.compactPrint(1_150, code: "GBP", locale: en)
                == MoneyRounding.compactPrint(1_151, code: "GBP", locale: en))
    }

    // MARK: ② 边界（派工点名的那几档）

    @Test("边界表：999 / 1000 / 1049 / 1050 / 999999 / 1e6 —— 只钉「压没压 / 跳没跳档」")
    func boundariesBehaveAsMeasured() {
        let en = Locale(identifier: "en_GB")
        func p(_ v: Double) -> String { MoneyRounding.compactPrint(v, code: "GBP", locale: en) }
        // 999 不压缩：与关掉分位号的普通写法逐字相同（⇒ ≈ 判据在 1000 以下零假阴性）。
        // ⚠️ 两侧的位数必须**一起**跟着 `compactFractionDigits` 走：2026-09-20 改一位小数后
        //   左边是 `£999.0`，右边若还写 `fractionLength(0)` 就成了 `£999`，这条会红在位数上、
        //   而它要盯的是「压没压缩」。
        #expect(p(999) == 999.0.formatted(.currency(code: "GBP")
            .precision(.fractionLength(1)).grouping(.never).locale(en)))
        // 1000 起压缩：与普通写法不再相同（`£1.0k` vs `£1000.0`，本机实测）。
        #expect(p(1_000) != 1000.0.formatted(.currency(code: "GBP")
            .precision(.fractionLength(1)).grouping(.never).locale(en)))
        // 1049 与 1000 同属「尾数 1.0x → 舍到 1.0」那一档（本机实测两者都印 `£1.0k`）。
        #expect(p(1_049) == p(1_000))
        // ⚠️ 1050 **是**一位小数档的平局点（尾数 1.05 → 离零 1.1）⇒ 与 1000 **不同印**。
        //   0 位档那一版这里写的是 `p(1_050) == p(1_000)` 并注着「1.05 不是平局」——
        //   那句话只在 0 位档为真，2026-09-20 起反了过来（本机实测 `£1.1k` vs `£1.0k`）。
        #expect(p(1_050) != p(1_000))
        // 999999 已经跳进百万档（尾数 0.999999 → 1.0），与 1e6 同印。
        #expect(p(999_999) == p(1_000_000))
    }

    @Test("位数档决定圆里印几位：JPY(0)→0 位、GBP(2)/KWD(3)→1 位，平局点跟着位数搬家")
    func minorUnitTiersDriveTheFractionDigits() {
        // ⚠️ 这条在 0 位档的前身叫 `minorUnitTiersShareTheSameTieRule`，钉的是
        //    「量级尾数那一步与位数**无关**」。2026-09-20 起那句话反了：位数由
        //    `compactFractionDigits` 按币种给，于是**三个币种的平局点不再是同一个数**。
        let en = Locale(identifier: "en_GB")
        #expect(MoneyRounding.minorUnits("JPY") == 0)
        #expect(MoneyRounding.minorUnits("KWD") == 3)
        #expect(MoneyRounding.minorUnits("GBP") == 2)
        #expect(MoneyRounding.compactFractionDigits("JPY") == 0, "0 位币不许在圆里长出一位小数")
        #expect(MoneyRounding.compactFractionDigits("KWD") == 1, "3 位币也封顶在 1")
        #expect(MoneyRounding.compactFractionDigits("GBP") == 1)
        // 1 位档平局在尾数 .x5（1050）；0 位档仍在尾数 .5（2500）。逐条本机实测。
        for (code, tie) in [("GBP", 1_050.0), ("KWD", 1_050.0), ("JPY", 2_500.0)] {
            let at   = MoneyRounding.compactPrint(tie,     code: code, locale: en)
            let away = MoneyRounding.compactPrint(tie + 1, code: code, locale: en)
            let near = MoneyRounding.compactPrint(tie - 1, code: code, locale: en)
            #expect(at == away, "\(code)：平局 \(tie) 印「\(at)」，离零一步印「\(away)」，没站一队")
            #expect(at != near, "\(code)：平局 \(tie) 与向零一步同印「\(at)」—— 半偶又回来了")
        }
    }

    // MARK: ②′ 位数本身（2026-09-20 拍板的那一条）

    @Test("⭐ 2 位币在圆里**恒带一位小数**：292,94 与 292,90 都印 292,9，999 印 999,0")
    func twoMinorUnitCurrenciesAlwaysPrintOneDecimal() {
        // 判据取**数位序列**而不是成品串：六语的写法差别极大（`£292.9` / `292,9 £` /
        // `292,9 £GB` / `292,9 GBP`），而「印了几位小数」只看数位。⛔ 别改回写死字面量。
        for id in Self.allLocales {
            let l = Locale(identifier: id)
            #expect(Self.digits(MoneyRounding.compactPrint(292.94, code: "GBP", locale: l)) == "2929",
                    "\(id)：292.94 没印成一位小数 —— 实得「\(MoneyRounding.compactPrint(292.94, code: "GBP", locale: l))」")
            #expect(Self.digits(MoneyRounding.compactPrint(292.90, code: "GBP", locale: l)) == "2929")
            #expect(Self.digits(MoneyRounding.compactPrint(999, code: "GBP", locale: l)) == "9990",
                    "\(id)：整数也必须带那位 `.0`")
        }
    }

    @Test("⛔ 0 位币不许长出一位小数：JPY 的 293 印 293（不是 293,0）")
    func zeroMinorUnitCurrenciesNeverGrowAFraction() {
        // 日元没有「半日元」这回事 —— 印 `JP¥293.0` 是在屏幕上写一个恒为 0、
        // 也永远不可能不为 0 的数位。理由与 `MoneyRounding` 文件头那条
        // 「拿 2 位去取整日元」是同一条的反向。
        for id in Self.allLocales {
            let l = Locale(identifier: id)
            #expect(Self.digits(MoneyRounding.compactPrint(293, code: "JPY", locale: l)) == "293",
                    "\(id)：JPY 长出了小数位 —— 实得「\(MoneyRounding.compactPrint(293, code: "JPY", locale: l))」")
            #expect(Self.digits(MoneyRounding.compactPrint(293, code: "GBP", locale: l)) == "2930",
                    "\(id)：同一个 293 在 2 位币上该带那位 `.0`")
        }
    }

    @Test("先预取整、再压缩：2500.40 与 2500 同印；而 292.94 与 292.84 **不同印**")
    func roundsToTheDisplayedDigitBeforeCompressing() {
        let en = Locale(identifier: "en_GB")
        // 压缩档：两者的量级尾数都是 2.5（本机实测都印 `£2.5k`）。
        #expect(MoneyRounding.compactPrint(2_500.40, code: "GBP", locale: en)
                == MoneyRounding.compactPrint(2_500, code: "GBP", locale: en))
        // ⭐ 压不动那一档才看得出预取整**取到第几位**：2026-09-20 起是一位小数，
        //   于是 292.94 与 292.90 同印（`£292.9`）、与 292.84 不同印（`£292.8`）。
        //   ⚠️ 0 位档时这三个值**全部同印** `£293` —— 这条断言在那一档没有区分度。
        #expect(MoneyRounding.compactPrint(292.94, code: "GBP", locale: en)
                == MoneyRounding.compactPrint(292.90, code: "GBP", locale: en))
        #expect(MoneyRounding.compactPrint(292.94, code: "GBP", locale: en)
                != MoneyRounding.compactPrint(292.84, code: "GBP", locale: en))
    }

    // MARK: ③ `≈` 记号与串的关系（成品串只此一份）

    @Test("⚠️ `compactPrintMarked` 带不带 ≈ 完全由 `compactPrintIsApproximate` 说了算")
    func markMatchesTheCriterionExactly() {
        // ⭐ `292.90` 与 `292.94` 是**刻意并排**的新旧分界（2026-09-20）：
        //    一位小数档下前者精确（印 `£292.9`，不带 ≈）、后者有损（印 `£292.9`，带 ≈）；
        //    0 位档时两者都印 `£293`、都带 ≈。⛔ 别把其中一个删掉。
        for (v, code, id) in [(2_500.0, "GBP", "en_GB"), (999.0, "GBP", "en_GB"),
                              (292.90, "GBP", "en_GB"), (292.94, "GBP", "en_GB"),
                              (0.0, "GBP", "en_GB"),
                              (-999.0, "GBP", "en_GB"), (25_000.0, "GBP", "zh_Hans_CN"),
                              (999.0, "JPY", "en_GB"), (1.234, "KWD", "en_GB"),
                              (1_500.0, "KWD", "fr_FR")] {
            let locale = Locale(identifier: id)
            let exact = MoneyRounding.round(v, to: code)
            let marked = MoneyRounding.compactPrintMarked(v, code: code, locale: locale)
            #expect(marked.hasPrefix("≈") == MoneyRounding.compactPrintIsApproximate(exact),
                    "\(v) \(code) \(id)：串「\(marked)」与判据不符")
        }
    }

    @Test("⚠️ 去掉 ≈ 之后剩下的就是 `compactPrint`（⛔ 成品串不许在别处重拼）")
    func markedIsExactlyPrefixPlusCompactPrint() {
        for (v, id) in [(2_500.0, "en_GB"), (999.0, "en_GB"), (292.90, "en_GB"),
                        (25_000.0, "zh_Hans_CN"), (-2_500.0, "de_DE")] {
            let locale = Locale(identifier: id)
            let exact = MoneyRounding.round(v, to: "GBP")
            let marked = MoneyRounding.compactPrintMarked(v, code: "GBP", locale: locale)
            let bare = MoneyRounding.compactPrint(exact, code: "GBP", locale: locale)
            #expect(marked.hasSuffix(bare))
            #expect(marked.count - bare.count == (marked.hasPrefix("≈") ? 1 : 0))
        }
    }

    // MARK: ④ 不炸

    @Test("非有限值不炸：NaN / ±∞ 走 `round` 的 guard 落到 0")
    func nonFiniteValuesFallBackToZero() {
        let en = Locale(identifier: "en_GB")
        let zero = MoneyRounding.compactPrint(0, code: "GBP", locale: en)
        for v in [Double.nan, .infinity, -.infinity] {
            #expect(MoneyRounding.compactPrint(v, code: "GBP", locale: en) == zero)
            #expect(!MoneyRounding.compactPrintMarked(v, code: "GBP", locale: en).hasPrefix("≈"))
        }
    }

    @Test("不传 locale = 跟设备地区走（生产路径），与显式传 `.autoupdatingCurrent` 同串")
    func productionPathFollowsTheDeviceLocale() {
        // ⚠️ 这条断言**不看印出来是什么**（跟着跑测试那台机器的地区变），
        // 只看「不传 = 传 autoupdatingCurrent」这条契约没被改掉。
        for v in [2_500.0, 999.0, 292.90] {
            #expect(MoneyRounding.compactPrint(v, code: "GBP")
                    == MoneyRounding.compactPrint(v, code: "GBP", locale: .autoupdatingCurrent))
        }
    }
}

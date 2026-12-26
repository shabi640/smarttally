//
//  PureFunctionTests.swift
//  financeTests
//
//  钉住两个「谁都在用、谁都没测过」的纯函数的**真实行为**：
//  `TransactionDraft.parseAIDate`（AI 链路每一笔账的日期都过它）与
//  `TransactionManager.normalizeMerchant`（规则匹配、商户分桶、币种记忆三处的地基）。
//
//  为什么单开一个文件：它们不属于「规则语义」也不属于「数据层」，
//  而且这一组测试的用途和别处不同 —— 它们不是在主张「这样才对」，
//  而是在**记录现状**：期望值全部来自本机命令行实测（当时的命令行探针，已不在仓内
//  把两个函数的源码逐字抄出来跑），不是凭直觉写的。
//
//  ⚠️ 其中有几条与直觉相反（最典型的是 `8/10/26` 会被**成功**解析成公元 8 年）。
//  它们**故意**被钉在这里：下一个人想「顺手修直觉」时，这些断言会当场挂给他看，
//  逼他把「改行为」当成一次单独的决策去评审，而不是混进一次重构里静默改掉。
//  想改 `parseAIDate` 的形状校验，先读 PROJECT.md §0 坑⑤ —— `isLenient` 管不了
//  分隔符容忍，要卡形状得先上 `#"^\d{4}-\d{2}-\d{2}$"#` 正则，那是另一件事。
//

import Testing
import Foundation
@testable import finance

// MARK: - parseAIDate

struct ParseAIDateTests {

    private let cal = Calendar.current

    /// 解析出来的日期在本地日历下的 (年, 月, 日)。
    private func ymd(_ date: Date) -> (Int, Int, Int) {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return (c.year ?? -1, c.month ?? -1, c.day ?? -1)
    }

    @Test("正常的 ISO 日期照收，前后空白无所谓")
    func acceptsPlainISODates() throws {
        let d = try #require(TransactionDraft.parseAIDate("2026-08-10"))
        #expect(ymd(d) == (2026, 8, 10))
        let padded = try #require(TransactionDraft.parseAIDate("  2026-08-10  "))
        #expect(ymd(padded) == (2026, 8, 10))
    }

    @Test("不存在的日期被严格拒绝 —— 这正是不能换 Date.ParseStrategy 的理由（§0 坑⑤）")
    func rejectsImpossibleDates() {
        // ParseStrategy 对这两个是**宽容滚动**的（实测把 2019-13-99 滚成一个有效日期），
        // 而 OCR 真的会读出这种串。严格返回 nil 才是对的。
        #expect(TransactionDraft.parseAIDate("2019-02-29") == nil)   // 2019 不是闰年
        #expect(TransactionDraft.parseAIDate("2019-13-99") == nil)
    }

    @Test("未来日期被拒 —— 一笔记到未来的账会排到列表最上面且永远算不进月度统计")
    func rejectsFutureDates() {
        #expect(TransactionDraft.parseAIDate("2079-08-10") == nil)   // OCR 把 2019 读成 2079
        let farFuture = cal.component(.year, from: Date()) + 5
        #expect(TransactionDraft.parseAIDate("\(farFuture)-01-01") == nil)
    }

    @Test("「没有日期」的各种写法一律 nil")
    func rejectsAbsentMarkers() {
        // schema 约定的字面量是 "none"，大小写不敏感；其余空值形态靠格式校验挡下来。
        for raw in ["none", "None", "NONE", "", "   ", "null", "unknown", "n/a"] {
            #expect(TransactionDraft.parseAIDate(raw) == nil, "\(raw.debugDescription) 应该是 nil")
        }
    }

    @Test("带尾巴的串一律 nil —— DateFormatter 要求整串匹配")
    func rejectsTrailingGarbage() {
        #expect(TransactionDraft.parseAIDate("2026-08-10T12:34:56") == nil)
        #expect(TransactionDraft.parseAIDate("2026-08-10abc") == nil)
        #expect(TransactionDraft.parseAIDate("30.03.2019") == nil)   // 欧洲写法：点分隔
        #expect(TransactionDraft.parseAIDate("03-30-2019") == nil)   // 美式写法：月在前
    }

    /// ⚠️ 与直觉相反的一组，**期望值是实测值，不是「应该」值**。
    @Test("斜杠分隔和不补零都会被 DateFormatter 容忍 —— 现状如此，不是笔误")
    func separatorAndPaddingAreToleratedToday() throws {
        // `dateFormat = "yyyy-MM-dd"` 并不强制分隔符必须是 `-`，也不强制两位数。
        let slash = try #require(TransactionDraft.parseAIDate("2019/03/30"))
        #expect(ymd(slash) == (2019, 3, 30))
        let unpadded = try #require(TransactionDraft.parseAIDate("2019-1-5"))
        #expect(ymd(unpadded) == (2019, 1, 5))
    }

    /// ⚠️ 本组最反直觉的一条 —— 写成 `== nil` 会当场挂。别「顺手修」。
    @Test("`8/10/26` 被解析成公元 8 年 10 月 26 日，不是 nil")
    func twoDigitYearsBecomeYearEight() throws {
        // 年份字段吃到的是 "8"，于是得到公元 8 年；它在过去，「不能是未来」这道闸门放行。
        let d = try #require(TransactionDraft.parseAIDate("8/10/26"))
        #expect(ymd(d) == (8, 10, 26))
        let d2 = try #require(TransactionDraft.parseAIDate("26-08-10"))
        #expect(ymd(d2) == (26, 8, 10))

        // 为什么今天够不着：两条 AI 链路都先过 `DraftAudit.isDateGrounded`，
        // 而 `printedDates` 只吐 `%04d-%02d-%02d` 且年份夹在 2000...2100 之间。
        // 哪天有人放宽 grounding，一笔年份 0008 的账会静默落库，
        // 并从所有月度视图里消失（`monthRange` 找不到它）—— 这条就是那道警报。
    }

    @Test("阿拉伯-印度数字照样解析（en_US_POSIX 不挡它）")
    func easternArabicNumeralsParse() throws {
        let d = try #require(TransactionDraft.parseAIDate("٢٠٢٦-٠٨-١٠"))
        #expect(ymd(d) == (2026, 8, 10))
    }
}

// MARK: - normalizeMerchant

struct NormalizeMerchantTests {

    @Test("门店号/流水号被抹掉，大小写与变音符号折平")
    func stripsBranchNumbersAndFoldsCase() {
        #expect(TransactionManager.normalizeMerchant("TESCO STORES 3421") == "tesco stores")
        #expect(TransactionManager.normalizeMerchant("STARBUCKS #472") == "starbucks")
        #expect(TransactionManager.normalizeMerchant("AMZNMktplace*A1B2C") == "amznmktplace")
        #expect(TransactionManager.normalizeMerchant("Aldi Süd") == "aldi sud")
        #expect(TransactionManager.normalizeMerchant("ＡＬＤＩ") == "aldi")   // 全角折成半角
    }

    @Test("撇号直接删掉，不变空格 —— 否则 SAINSBURY'S 会变成 \"sainsbury s\"")
    func apostrophesAreDeletedNotSpaced() {
        // 直撇号和印刷撇号（U+2019）走同一条路，都要能命中用户建的 "Sainsburys" 规则。
        #expect(TransactionManager.normalizeMerchant("SAINSBURY'S") == "sainsburys")
        #expect(TransactionManager.normalizeMerchant("SAINSBURY\u{2019}S") == "sainsburys")
    }

    @Test("其余标点归一成空格 —— 这就是 amazon.co.uk 和 Amazon 不相等的原因")
    func punctuationBecomesSpaces() {
        // `merchantBuckets` 存在的全部理由：光归一化合不上这两个，还得再合并一次。
        #expect(TransactionManager.normalizeMerchant("Amazon.co.uk") == "amazon co uk")
        #expect(TransactionManager.normalizeMerchant("H&M") == "h m")
    }

    /// ⚠️ 这一格是「行上一个数、点进去 0 笔」那类 bug 的源头，别当成边角。
    @Test("3 位以上的纯数字整段被抹掉 → 这些商户名归一后是空串")
    func digitOnlyNamesNormaliseToNothing() {
        // `\b\d{3,}\b` 抹的本意是门店号，但它对「整个名字就是数字」的串同样生效。
        // 空商户是数据层明确支持的合法状态（AI 整条失败退到 heuristicDraft 时就是这形状），
        // 下游必须一路带着兜底走 —— 见 FormRuleSemanticsTests 那条不变量。
        #expect(TransactionManager.normalizeMerchant("1010") == "")
        #expect(TransactionManager.normalizeMerchant("0800 123 456") == "")
        #expect(TransactionManager.normalizeMerchant("!!!") == "")
        #expect(TransactionManager.normalizeMerchant("   ") == "")
        #expect(TransactionManager.normalizeMerchant("") == "")
    }

    @Test("词边界前缀分桶依赖的那几组归一结果")
    func keysThatTheBucketingReliesOn() {
        // 分桶靠「短名 + 空格」判词边界，所以这几个归一名本身必须是这个形状。
        #expect(TransactionManager.normalizeMerchant("Coop") == "coop")
        #expect(TransactionManager.normalizeMerchant("Coop Pronto") == "coop pronto")
        #expect(TransactionManager.normalizeMerchant("Coopers Bar") == "coopers bar")
        #expect(TransactionManager.normalizeMerchant("Spar") == "spar")
        #expect(TransactionManager.normalizeMerchant("Sparkasse") == "sparkasse")
    }
}

//
//  ScreenshotTextScrubberChineseAddressTests.swift
//  financeTests · v7 · 截图记账抹信息补洞（审查 P0-4）：没写「地址」两个字的中文地址
//
//  审查输入：`收货人：小王⏎上海市浦东新区幸福路88号⏎实付⇥¥42.00`，第二行原样发出去（淘宝 / 京东订单页常常「名字 + 电话」一行、地址单独一行、不写「地址」）。
//  总控的决定：加一条按结构认的规则，抹成 `[address]`：
//    （省 / 市 / 区 / 县 / 镇 / 乡 …）+ 路 / 街 / 大街 / 大道 / 道 / 巷 / 弄 / 胡同 / 里 …（可带「五段」）+ 门牌数字 + 号 / 號（后面可跟 栋 / 幢 / 座 / 楼 / 层 / 单元 / 室 / 号楼 / F）；
//    至少一条成立才算：① 前面有行政区；② 门牌后面紧跟楼 / 室 / 单元这类；③ 这一块（TAB 块）里只有这段地址。只抹认出来的那一段，不抹整行。
//  同步核心 `scrub(_:systemSpans:)` 不依赖系统；异步入口那条跑模拟器里的系统识别。商家、人名、地址一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

private func rows(_ outcome: Scrub.Outcome) -> [String] {
    outcome.text.components(separatedBy: "\n")
}

/// 该抹：整段文字抹完恰好是 `expected`，而且真金额没变。
private func expectScrubbed(_ input: String, to expected: String) {
    let out = scrubbed(input)
    if out.text != expected { Issue.record("没按预期抹：\(input) → \(out.text)") }
    if out.realAmountsChanged { Issue.record("真金额被带走了：\(input)") }
}

/// 不该抹：一个字不变。
private func expectUntouched(_ input: String) {
    let out = scrubbed(input)
    if out.text != input { Issue.record("不该抹的被抹了：\(input) → \(out.text)") }
}

@Suite("ScreenshotTextScrubber：没写「地址」的中文地址（审查 P0-4）")
struct ScreenshotTextScrubberChineseAddressTests {

    // MARK: 审查点名的输入

    @Test func anAddressLineWithoutTheWordAddressIsScrubbedInTheCore() {
        let out = scrubbed("收货人：小王\n上海市浦东新区幸福路88号\n实付\t¥42.00")
        let lines = rows(out)
        #expect(lines.count == 3)
        #expect(lines[0] == "收货人：小王", "全角冒号不转（P0-A）")
        #expect(lines[1] == "[address]")
        #expect(lines[2] == "实付\t¥42.00")
        #expect(out.counts[.address] == 1)
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("42.00"))
    }

    /// 异步入口：模拟器里的系统识别 + 纯规则，同一句话第二行也是 `[address]`。
    @Test func theAsyncEntryScrubsTheSameAddressLine() async {
        let out = await Scrub.scrub("收货人：小王\n上海市浦东新区幸福路88号\n实付\t¥42.00")
        let lines = rows(out)
        #expect(lines.count == 3)
        #expect(lines[1] == "[address]")
        #expect(lines[2] == "实付\t¥42.00")
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("42.00"))
    }

    // MARK: 几种写法

    @Test func shapesWithABuildingUnitAndRoomAreScrubbed() {
        expectScrubbed("北京市朝阳区建国路88号院3号楼2单元501室\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("幸福路88弄6号1203室\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("浙江省杭州市西湖区文三路90号3幢2层\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
    }

    @Test func traditionalCharactersAreScrubbedToo() {
        expectScrubbed("台北市信義區信義路五段7號\n實付\t$42.00", to: "[address]\n實付\t$42.00")
        expectScrubbed("臺北市大安區忠孝東路四段100號3樓\n實付\t$42.00", to: "[address]\n實付\t$42.00")
        expectScrubbed("新竹縣竹北市光明六路東一段100號\n實付\t$42.00", to: "[address]\n實付\t$42.00")
    }

    @Test func aFullWidthHouseNumberIsFoldedAndScrubbed() {
        expectScrubbed("上海市浦东新区幸福路８８号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
    }

    @Test func aRegionAloneIsEnoughEvenWithATrailingShopName() {
        // ① 前面有行政区：只抹地址那一段，后面的字留着
        expectScrubbed("上海市浦东新区幸福路88号小馆\t¥42.00", to: "[address]小馆\t¥42.00")
    }

    @Test func aHouseNumberFollowedByAFloorIsEnoughWithoutARegion() {
        // ② 门牌后面紧跟楼 / 室：不要求行政区
        expectScrubbed("订单 幸福路88号3楼\n实付\t¥42.00", to: "订单 [address]\n实付\t¥42.00")
    }

    @Test func aBlockThatIsOnlyTheRoadAndTheNumberIsScrubbed() {
        // ③ 这一块里只有「路名 + 门牌号」
        expectScrubbed("幸福路88号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("送货\t幸福路 88 号\n实付\t¥42.00", to: "送货\t[address]\n实付\t¥42.00")
    }

    // MARK: 只抹认出来的那一段，不抹整行

    @Test func onlyTheAddressPartOfALineIsErased() {
        expectScrubbed("收货人 小王 上海市浦东新区幸福路88号\n实付\t¥42.00", to: "收货人 小王 [address]\n实付\t¥42.00")
        expectScrubbed("小王\t上海市浦东新区幸福路88号\n实付\t¥42.00", to: "小王\t[address]\n实付\t¥42.00")
    }

    // MARK: 金额不能丢

    @Test func aHouseNumberThatEqualsTheTotalDoesNotCostTheAmount() {
        let out = scrubbed("上海市浦东新区幸福路88号\n实付\t¥88.00")
        #expect(rows(out) == ["[address]", "实付\t¥88.00"])
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("88.00"))
    }

    @Test func theCoreEraseStillWorksNextToALabeledAddressLine() {
        // 标着「地址」的那条（已有）和新规则撞在同一行：合并成一个记号，不叠两层
        let out = scrubbed("收货地址：上海市浦东新区幸福路88号\n实付\t¥42.00")
        #expect(rows(out)[0] == "收货地址：[address]")
        #expect(out.counts[.address] == 1)
    }

    // MARK: 反例：不抹

    @Test func shopNamesAndOrdinaryLinesAreLeftAlone() {
        expectUntouched("幸福路咖啡 88 号店 ¥42.00")
        expectUntouched("88号桌")
        expectUntouched("第3号")
        expectUntouched("幸福路店")
        expectUntouched("订单号 2026")
        expectUntouched("共 3 件")
        // 店名行：地址后面还有「小馆」，没有行政区、没有楼室，这一块里又不只有地址 ⇒ 不是 ①②③ 里任何一条
        expectUntouched("幸福路88号小馆\t¥42.00")
        expectUntouched("幸福路88号小馆")
    }

    @Test func aRoadWordWithoutTheDoorNumberIsLeftAlone() {
        expectUntouched("浦东新区幸福路店\t¥42.00")
        expectUntouched("华联超市\t¥42.00")
        expectUntouched("幸福路\t¥42.00")
        // 路名后面不是门牌数字（中间只许空格）
        expectUntouched("幸福路旁边 88号")
        // 门牌数字后面不是「号」
        expectUntouched("幸福路88店")
    }

    @Test func theAmountLinesAroundAnAddressAreNeverTouched() {
        let text = "上海市浦东新区幸福路88号\n拿铁\t¥32.00\n蛋糕\t¥10.00\n实付\t¥42.00"
        let out = scrubbed(text)
        #expect(rows(out) == ["[address]", "拿铁\t¥32.00", "蛋糕\t¥10.00", "实付\t¥42.00"])
        #expect(!out.realAmountsChanged)
    }

    // MARK: 复核 P2-B：行政区那一段的回溯（一格 160 个「市」、同一行有「号」，ICU 实测一格 2.2 秒）

    private func seconds(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock().now)
        return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
    }

    @Test func aCellOfManyRegionSuffixCharactersIsFast() {
        let cell = String(repeating: "市", count: 159) + "号"                        // 160 个单元，一格
        let text = Array(repeating: cell, count: 3).joined(separator: "\t")
        let started = ContinuousClock().now
        let out = scrubbed(text)
        let elapsed = seconds(since: started)
        #expect(out.counts[.address] == 0, "不是地址：一处都没抹")
        #expect(elapsed < 1, "改前一格 2.2 秒，三格 6 秒多")
    }

    @Test func aCellOfSuffixCharactersWithADoorNumberAndARoadWordIsFast() {
        let cells = [
            String(repeating: "市", count: 150) + "1号",
            String(repeating: "市区省县镇乡", count: 26) + "1号",
            String(repeating: "市", count: 150) + "路1号",
        ]
        let text = cells.joined(separator: "\t")
        let started = ContinuousClock().now
        _ = scrubbed(text)
        #expect(seconds(since: started) < 1)
    }

    @Test func aLineOfThirtyThousandUnitsOfSuffixCellsIsFast() {
        let cell = String(repeating: "市", count: 159) + "号"
        let text = Array(repeating: cell, count: 186).joined(separator: "\t")        // 复核的最坏输入，约 3 万个单元
        let started = ContinuousClock().now
        let out = scrubbed(text)
        #expect(out.counts[.address] == 0)
        #expect(seconds(since: started) < 2, "3 万单元的最坏输入要在 2 秒内抹完")
    }

    /// 行政区那一段改成不回溯之后，常见的几种仍然认得（行政区里夹着「州」「县」这类既可能是行政区后缀、又可能在名字里的字）。
    @Test func commonRegionShapesAreStillRecognised() {
        expectScrubbed("杭州市文三路88号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("深圳市南山区科技南路88号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("内蒙古自治区呼和浩特市新城区迎宾北路7号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("新疆维吾尔自治区乌鲁木齐市天山区解放南路10号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("广东省深圳市南山区粤海街道科苑路15号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
        expectScrubbed("香港特别行政区九龙弥敦道100号\n实付\t¥42.00", to: "[address]\n实付\t¥42.00")
    }
}

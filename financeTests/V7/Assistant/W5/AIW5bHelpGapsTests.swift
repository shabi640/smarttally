//
//  AIW5bHelpGapsTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W5b：帮助补缺（RULINGS H4-96：对方判成「帮助里没写」、三种回答一次都没答对的 66 题）
//
//  先红后绿：只读随 App 打包的那一份帮助（`AssistantHelpIndex.bundled`），在补之前的帮助数据上跑是红的，补完是绿的（实数见 docs/v7/ai/W5b-NOTES.md）。
//  帮助里的数必须是代码里的那个数：拿得到 App 里那个常量 / 那句字的，直接拿来比（App 改了、帮助没跟上就红）；拿不到的写死，注释里写出处。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW5bHelpGapsTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW5bHelpGapsTests {

    private static func allText(_ id: String, _ lang: String) -> String {
        guard let section = AssistantHelpIndex.bundled.section(id) else { return "" }
        return ([section.title.text(lang)] + section.paras.map { $0.body.text(lang) }).joined(separator: "\n")
    }

    // MARK: 原来写错的几处

    /// 开新店页上有「放在…旁边」（`NewShopPage` 的 PLACE 一格），原来写「新店排在街尾」。
    @Test func newShopHelpSaysYouPickWhereItGoes() {
        let zh = Self.allText("shops.create", "zh-Hans"), en = Self.allText("shops.create", "en")
        #expect(zh.contains("新店排在街尾") == false, "\(zh)")
        #expect(en.contains("end of the street") == false, "\(en)")
        #expect(zh.contains("「放在…旁边」") && zh.contains("拖着排"), "\(zh)")
        #expect(en.contains("Next to …") && en.contains("drag it later"), "\(en)")
    }

    /// 搜索页店的选项最多两家、选中的那家也算在里面（`SearchModel.shopChoices(limit: 2)`），原来写「选中的一家，加上两家推荐的店」；
    /// 月份词「8 月」中间带空格不认（`SearchQuery` 的月份词），英文月份认全称和三个字母（sept 不在表里）；24.50 只找正好 24.50。
    @Test func searchHelpSaysTwoShopsAndHowMonthAndAmountWordsWork() {
        let filtersZh = Self.allText("search.filters", "zh-Hans"), filtersEn = Self.allText("search.filters", "en")
        #expect(filtersZh.contains("两家推荐") == false && filtersEn.contains("two suggested") == false)
        #expect(filtersZh.contains("最多两家"), "\(filtersZh)")
        #expect(filtersEn.contains("up to two"), "\(filtersEn)")
        let howZh = Self.allText("search.how", "zh-Hans"), howEn = Self.allText("search.how", "en")
        #expect(howZh.contains("8 月") == false && howZh.contains("8月"), "\(howZh)")
        #expect(howZh.contains("sept 不算") && howEn.contains("sept doesn't count"), "\(howZh)\n\(howEn)")
        #expect(howZh.contains("24.50 只找正好 24.50") && howEn.contains("24.50 only exactly 24.50"), "\(howZh)\n\(howEn)")
    }

    /// 截图记账默认是列表确认（`ConfirmStyle.list`）：读不准的那一格用一句「⚠️ …」点出来；原来写「用橙点标出来」，那是出厂就关掉的卡片样式。
    @Test func scanHelpDescribesTheListNotOrangeDots() {
        let zh = Self.allText("shortcuts.scan", "zh-Hans"), en = Self.allText("shortcuts.scan", "en")
        #expect(zh.contains("橙点") == false, "\(zh)")
        #expect(en.contains("orange dot") == false, "\(en)")
        #expect(zh.contains("「⚠️ …」") && en.contains("\"⚠️ …\""), "\(zh)\n\(en)")
    }

    /// 保修柜底下两颗钮的名字和带过去的备注，跟 App 里的字一样（英文原来写 "Broke, repaired · log it" 和 "… repair"）。
    @Test func warrantyCabinetQuotesTheButtonsAsTheAppShowsThem() {
        let zh = Self.allText("warranty.cabinet", "zh-Hans"), en = Self.allText("warranty.cabinet", "en")
        #expect(zh.contains("「\(StickerCopy.repair("zh-Hans"))」") && en.contains("\"\(StickerCopy.repair("en"))\""), "\(en)")
        #expect(zh.contains("「\(StickerCopy.putAway("zh-Hans"))」") && en.contains("\"\(StickerCopy.putAway("en"))\""), "\(en)")
        #expect(zh.contains("「\(StickerCopy.repairNote("洗衣机", lang: "zh-Hans"))」"), "\(zh)")
        #expect(en.contains("\"\(StickerCopy.repairNote("Washing machine", lang: "en"))\""), "\(en)")
        #expect(en.contains("Broke, repaired") == false)
    }

    // MARK: 补上的数（都是代码里的那个数）

    /// 答案卡先印 3 行（`KeeperAnswerCardModel.collapsedRows`），就地展开到 20 行（`AssistantLimits.readMaxRows`），联网时超过 20 张才有「看全部」。
    @Test func keeperQuestionsHelpSaysHowManyRowsAnAnswerCardShows() {
        let zh = Self.allText("keeper.questions", "zh-Hans"), en = Self.allText("keeper.questions", "en")
        let shown = KeeperAnswerCardModel.collapsedRows, most = AssistantLimits.readMaxRows
        #expect(zh.contains("先印 \(shown) 行") && zh.contains("展开到 \(most) 行") && zh.contains("超过 \(most) 张还有「看全部」"), "\(zh)")
        #expect(en.contains("shows \(shown) rows") && en.contains("expands in place to \(most)") && en.contains("more than \(most) also gets See all"),
                "\(en)")
        // 限定商户按名字里包含这几个字找（`SearchQuery.matches` / `LedgerRowMatcher`）：不认错别字。
        #expect(zh.contains("「星巴克臻选」") && zh.contains("名字打错了就找不到"), "\(zh)")
        #expect(en.contains("\"Starbucks Reserve\"") && en.contains("a misspelt name finds nothing"), "\(en)")
    }

    /// 快捷指令交给 App 的进店页 / 草稿等 10 分钟（`DraftHandoffRouter.ttl`）。
    @Test func shortcutsHelpSaysHowLongAHandoffWaits() {
        let minutes = Int(DraftHandoffRouter.ttl / 60)
        let walletZh = Self.allText("shortcuts.manual_wallet", "zh-Hans"), walletEn = Self.allText("shortcuts.manual_wallet", "en")
        #expect(walletZh.contains("\(minutes) 分钟内有效") && walletEn.contains("for up to \(minutes) minutes"), "\(walletZh)\n\(walletEn)")
        let scanZh = Self.allText("shortcuts.scan", "zh-Hans"), scanEn = Self.allText("shortcuts.scan", "en")
        #expect(scanZh.contains("草稿在 App 里等 \(minutes) 分钟") && scanEn.contains("waits in the app for \(minutes) minutes"), "\(scanZh)\n\(scanEn)")
        // 截到控制中心 / 状态栏：什么都不记，给「打开 App 手动记一笔」（`DraftAudit.nonPaymentCaptureReason` → `SmartLedgerImageIntent`）。
        #expect(scanZh.contains("截到的可能是控制中心或系统界面") && scanZh.contains("「打开 App 手动记一笔」"), "\(scanZh)")
        #expect(scanEn.contains("Control Centre") && scanEn.contains("saves nothing"), "\(scanEn)")
    }

    /// 备注建议最多 4 个，空账本上就是 App 那四个默认的（`ReceiptRules.frequentNotes` / `defaultNotes`）；跟掌柜说的备注最长 80 个字
    /// （写死：`propose_receipt` / `propose_receipt_edit` 的 `AssistantReceiptInput.string(…, max: 80)`）。
    @Test func noteHelpListsTheDefaultSuggestionsAndTheKeeperLimit() {
        let zh = Self.allText("receipt.edit_note", "zh-Hans"), en = Self.allText("receipt.edit_note", "en")
        let zhDefaults = ReceiptRules.defaultNotes(lang: "zh-Hans"), enDefaults = ReceiptRules.defaultNotes(lang: "en")
        #expect(zhDefaults.count == 4 && enDefaults.count == 4)
        #expect(zh.contains("最多 \(zhDefaults.count) 个") && en.contains("at most \(enDefaults.count) suggestions"), "\(zh)\n\(en)")
        for d in zhDefaults { #expect(zh.contains("「\(d)」"), "没提「\(d)」") }
        for d in enDefaults { #expect(en.contains("\"\(d)\""), "no \"\(d)\"") }
        #expect(zh.contains("最长 80 个字") && en.contains("up to 80 characters"), "\(zh)\n\(en)")
    }

    /// 小组件没数据时主屏那张写的字（`StreetWidgetCopy.emptyHint`）；锁屏一行收摊前 / 一张都没记时写的字（`StreetWidgetCopy.lockInline`）。
    @Test func widgetHelpQuotesWhatTheWidgetsSay() {
        let storeZh = Self.allText("storage.where", "zh-Hans"), storeEn = Self.allText("storage.where", "en")
        #expect(storeZh.contains("「\(StreetWidgetCopy.emptyHint("zh-Hans"))」") && storeEn.contains("\"\(StreetWidgetCopy.emptyHint("en"))\""),
                "\(storeZh)\n\(storeEn)")
        let lockZh = Self.allText("widgets.month_lock", "zh-Hans"), lockEn = Self.allText("widgets.month_lock", "en")
        #expect(lockZh.contains("「还没收摊」") && lockZh.contains("「\(StreetWidgetCopy.notOpenYet("zh-Hans"))」"), "\(lockZh)")
        #expect(lockEn.contains("\"not closed\"") && lockEn.contains("\"\(StreetWidgetCopy.notOpenYet("en"))\""), "\(lockEn)")
    }

    // MARK: 删 AA 的小票时欠条怎么办（总控追加：W5b 那一页「顺带发现」的那句）

    /// 删 AA 里你的那份（小票页 `ReceiptWriter.delete`、掌柜联网 / 没联网、单张 / 批量，判据都是 `IOUEngine.deleteCascade`）：
    /// 一笔还款都没有的欠条跟着删，盖了结清或分到过还款的留着；确认单点名（`SplitDebtCascade.lines`），同一条回执一次撤销全部回来。
    /// 原来两节都写「删了欠条还留着」、掌柜删的写「连带删掉还没结清的」—— 和用户 10-01 的裁定「支出没了欠账不能留」相反，也和代码不符。
    @Test func aaDeleteHelpSaysUnpaidIOUsGoWithTheReceipt() {
        let splitZh = Self.allText("aa.split", "zh-Hans"), splitEn = Self.allText("aa.split", "en")
        #expect(splitZh.contains("欠条还留着") == false && splitZh.contains("还没结清的欠条") == false, "\(splitZh)")
        #expect(splitEn.contains("the IOUs remain") == false && splitEn.contains("unsettled IOUs") == false, "\(splitEn)")
        #expect(splitZh.contains("在小票页删、跟掌柜说都一样") && splitZh.contains("一笔还款都没有的欠条跟着一起删")
                && splitZh.contains("还过钱的（收了一部分的、结清的）留着"), "\(splitZh)")
        #expect(splitEn.contains("on the receipt page or via the Keeper, also deletes its IOUs with no repayment yet")
                && splitEn.contains("partly repaid or settled ones stay"), "\(splitEn)")
        let deleteZh = Self.allText("receipt.delete", "zh-Hans"), deleteEn = Self.allText("receipt.delete", "en")
        #expect(deleteZh.contains("欠条也还在") == false && deleteEn.contains("what others owe you stays") == false)
        #expect(deleteZh.contains("一笔还款都没有的欠条跟着一起删，还过钱的留着") && deleteZh.contains("确认弹窗会点名"), "\(deleteZh)")
        #expect(deleteEn.contains("its IOUs with no repayment yet are deleted with it and any with a repayment stay")
                && deleteEn.contains("the confirmation names them"), "\(deleteEn)")
    }

    // MARK: W8 合流带来的两处改字（W5c）

    /// W8 合流后联网的掌柜能比去年同期 / 任意一段、给日均、按手机上缓存的汇率给「≈」参考数（`get_spending.compare`、`per_day`、`get_exchange_rate`），
    /// 没联网的照旧不能（端侧拒绝闸 `KeeperCopy` 的 `.averageOrForecast`「平均和预测我不算」）。原来两节写的是「掌柜不算平均、不比去年同期、不比隔一期」「不折算」
    /// 「汇率只用在外币街上」—— 照 `keeper.what_i_can_do` 分联网 / 没联网两种写。帮助说到的工具能力逐个对着工具定义核（定义里没有就红）。
    @Test func onlineKeeperNumbersAreToldApartFromOnDevice() throws {
        let qZh = Self.allText("keeper.questions", "zh-Hans"), qEn = Self.allText("keeper.questions", "en")
        #expect(qZh.contains("掌柜不算平均") == false && qZh.contains("不折算") == false, "\(qZh)")
        #expect(qEn.contains("doesn't work out averages") == false && qEn.contains("with no conversion") == false, "\(qEn)")
        #expect(qZh.contains("联网时掌柜还能比去年同期、比你说的任意一段，给日均，外币按手机上缓存的汇率给一个「≈」参考数")
                && qZh.contains("没联网时这些都不行，比较只能和紧挨着的上一期比") && qZh.contains("掌柜不做预测"), "\(qZh)")
        #expect(qEn.contains("Online the Keeper can also compare with the same stretch a year ago or any stretch you name, give a daily average")
                && qEn.contains("on-device it can't, and only compares with the period right before") && qEn.contains("It doesn't forecast"), "\(qEn)")
        let rZh = Self.allText("currency.rates", "zh-Hans"), rEn = Self.allText("currency.rates", "en")
        #expect(rZh.contains("汇率只用在外币街上") == false && rEn.contains("are only used for the") == false)
        #expect(rZh.contains("联网的掌柜给外币「≈」参考数时也读同一张表") && rZh.contains("没联网的掌柜不折算")
                && rZh.contains("会说是哪天的汇率"), "\(rZh)")
        #expect(rEn.contains("the online Keeper reads the same table for its ≈ figures") && rEn.contains("on-device it doesn't convert")
                && rEn.contains("says which day's rate it used"), "\(rEn)")

        let definitions = try #require(AssistantToolCatalog.definitions?.arrayValue)
        let spending = try #require(definitions.first { $0["name"]?.stringValue == "get_spending" })
        let compare = (spending["input_schema"]?["properties"]?["compare"]?["enum"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(compare.contains("year_ago") && compare.contains("range"), "\(compare)")
        #expect((spending["description"]?.stringValue ?? "").contains("per_day"))
        #expect(definitions.contains { $0["name"]?.stringValue == "get_exchange_rate" })
    }

    // MARK: W10 合流带来的改字（钱庄的数逐张）

    /// W10（RULINGS H3-91）：街尾招牌、小组件、设置页「N 张欠条」、`get_overview.bank`（`per_iou`）都取钱庄页那一份 `IOUEngine.summary` ——
    /// 逐张、两个方向不相抵、张数就是欠条张数。原来 `num.iou_two_methods` 说招牌按「人 × 币种」轧净（例子「写净额 20」「名字相近的并在一起」），
    /// `street.bank_sign` 说招牌上有欠条张数；招牌实际印的是金库、「金库 · 进账 £x」和左下一行（`StreetCopy.bankLeft`：欠我 / 我欠 / 没有欠条）。
    @Test func bankHelpSaysIOUsAreCountedOneByOneEverywhere() {
        let mZh = Self.allText("num.iou_two_methods", "zh-Hans"), mEn = Self.allText("num.iou_two_methods", "en")
        #expect(mZh.contains("人 × 币种") == false && mZh.contains("街上的牌子写净额 20") == false && mZh.contains("名字相近") == false, "\(mZh)")
        #expect(mEn.contains("net things per person") == false && mEn.contains("shows the net 20") == false
                && mEn.contains("merges similar names") == false, "\(mEn)")
        #expect(mZh.contains("永远不相抵") && mZh.contains("都是这同一个数") && mZh.contains("不会写成净额 20"), "\(mZh)")
        #expect(mEn.contains("never netted") && mEn.contains("all give this same number") && mEn.contains("never a net 20"), "\(mEn)")

        let sZh = Self.allText("street.bank_sign", "zh-Hans"), sEn = Self.allText("street.bank_sign", "en")
        #expect(sZh.contains("和欠条张数") == false && sEn.contains("and the number of IOUs") == false)
        #expect(sZh.contains("欠条张数不在招牌上") && sEn.contains("The IOU count isn't on the sign"), "\(sZh)\n\(sEn)")
        #expect(sZh.contains("「\(StreetCopy.bankTimes(income: "£3,404", lang: "zh-Hans"))」")
                && sEn.contains("\"\(StreetCopy.bankTimes(income: "£3,404", lang: "en"))\""), "\(sZh)\n\(sEn)")
        #expect(sZh.contains("「\(StreetCopy.bankOwed("£286", lang: "zh-Hans"))」") && sZh.contains("「\(StreetCopy.bankIOwe("£300", lang: "zh-Hans"))」")
                && sZh.contains("「\(StreetCopy.bankEmpty(lang: "zh-Hans"))」"), "\(sZh)")
        #expect(sEn.contains("\"\(StreetCopy.bankOwed("£286", lang: "en"))\"") && sEn.contains("\"\(StreetCopy.bankIOwe("£300", lang: "en"))\"")
                && sEn.contains("\"\(StreetCopy.bankEmpty(lang: "en"))\""), "\(sEn)")
    }

    // MARK: 问的东西 App 里没有：照实说一句

    @Test func helpSaysWhatTheAppDoesNotHave() {
        let cases: [(id: String, zh: String, en: String)] = [
            ("statement.view", "也删不掉", "it can't be deleted"),
            ("currency.home_currency", "比特币这类加密货币不在里面", "cryptocurrencies such as Bitcoin aren't in it"),
            ("location.where", "App 里没有清地图缓存的地方", "no way to clear the map cache"),
            ("aa.split", "没有单独的 AA 小结页", "There's no separate AA summary"),
            ("removed.stored_value", "也不能按卡统计花销", "spending can't be totalled by card"),
            ("removed.weekly_review", "也没有一年的固定支出数", "no yearly figure for fixed bills"),
        ]
        for c in cases {
            #expect(Self.allText(c.id, "zh-Hans").contains(c.zh), "\(c.id)：没写「\(c.zh)」")
            #expect(Self.allText(c.id, "en").contains(c.en), "\(c.id): no \"\(c.en)\"")
        }
    }
}

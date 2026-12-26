//
//  STGallery+Board.swift
//  v7 设计层 · 组件画廊 · board 组（告示板、账本格、月结单、图表、金库目标、目录格、新手引导）
//
//  示例数据从 design/v7-street/mockups/screens.html 对应屏抄（09 / 10 / 63 / 51 / 43 / 22 / 53–56），
//  英文按 i18n-en-1/2/3.js（弯引号换成直引号，和稿图的 fixq 一样）。
//  每节自己管宽（bare）：带竖栏的屏（09 / 10 / 63 / 54 / 55）内容区左 16、右 62；整宽屏（.page.full / .ob）左右 16 —— 和稿图同宽才好逐像素比。
//

import SwiftUI

extension STComponentGallery {
    @MainActor static var board: [STGallerySection] {
        [
            STGallerySection(id: "poster", title: "STCorkBoard · STPoster", bare: true) {
                AnyView(boardPage(spine: true) {
                    STCorkBoard {
                        STPoster(when: ST.t("今日", "TODAY"), title: ST.t("记今天的小票", "Log today's receipts"),
                                 sub: ST.t("3 张 · 记了就算，花多少不管", "3 so far · logging counts, spending doesn't"),
                                 pct: 100, reward: ST.t("+3 章 · 已盖", "+3 stamps · done"), done: true)
                        STPoster(when: ST.t("今日", "TODAY"), title: ST.t("收摊", "Close up"),
                                 sub: ST.t("22:00–24:00 打日结单 · 没花钱也收", "22:00–24:00: day close · even on a no-spend day"),
                                 reward: ST.t("+1 封", "+1 seal"), prize: ST.t("到 24:00", "until 24:00"))
                        STPoster(when: ST.t("本月", "MONTH"), title: ST.t("守住本月电力", "Hold this month's power"),
                                 sub: ST.t("剩 £318 · 11.30 结算 · 设了电力才有这题", "£318 left · settles 11.30 · only if you set power"),
                                 pct: 80, reward: ST.t("奖：月结单盖「守」章", "Prize: HELD seal"),
                                 prize: ST.t("只在月结单上", "on the statement"))
                        STPoster(when: ST.t("本周", "WEEK"), title: ST.t("七天都收摊", "Close up all seven days"),
                                 sub: ST.t("5 / 7 · 补收的也算 · 周日结算", "5 / 7 · late closes count · settles Sunday"),
                                 pct: 71, reward: ST.t("奖：灯串亮第 3 段", "Prize: lights, part 3"),
                                 prize: ST.t("11 月 · 2 / 4", "Nov · 2 / 4"))
                        STPoster(when: ST.t("本周", "WEEK"), title: ST.t("给 10 张小票写一句", "Add a note to 10 receipts"),
                                 sub: ST.t("6 / 10 · 写了一句的小票以后好找", "6 / 10 · receipts with notes are easier to find"),
                                 pct: 60, reward: ST.t("每张 +1 章", "+1 stamp each"),
                                 prize: ST.t("1,600 章 → 唱片", "1,600 stamps → Records"))
                        STPoster(when: ST.t("本周", "WEEK"), title: ST.t("补上没写店名的 3 张", "Add the place to 3 receipts"),
                                 sub: ST.t("1 / 3 · 上周有 3 张小票只有金额，所以出这题", "1 / 3 · last week 3 receipts had only an amount, hence this one"),
                                 pct: 33, reward: ST.t("+3 章", "+3 stamp"), ai: true,
                                 prize: ST.t("还差 282 章", "282 stamps to go"))
                    }
                })
            },
            STGallerySection(id: "wall", title: "STWall · STDayCell · STStrip（10 屏）", bare: true) {
                AnyView(boardPage(spine: true) {
                    STWall(days: ledgerDays)
                    STStrip([
                        STStripPart(ST.t("24 天 · £2,098", "24 days · £2,098"), bold: ["£2,098"]),
                        STStripPart(ST.t("收摊 21 · 漏 2", "Closed 21 · missed 2"), bold: ["21", "2"]),
                        STStripPart(ST.t("电力剩 £318", "Power left £318"), bold: ["£318"]),
                    ])
                })
            },
            STGallerySection(id: "wall63", title: "STWall（结账日 20 号 · 12·1 = m1）· STStrip（63 屏）", bare: true) {
                AnyView(boardPage(spine: true) {
                    STWall(days: periodDays)
                    STStrip([
                        STStripPart(ST.t("本期 5 天 · £204", "5 days · £204"), bold: ["£204"]),
                        STStripPart(ST.t("收摊 3 · 漏 0", "Closed 3 · missed 0"), bold: ["3", "0"]),
                        STStripPart(ST.t("电力剩 £996", "Power left £996"), bold: ["£996"]),
                    ])
                })
            },
            STGallerySection(id: "stmt", title: "STStatementShelf · STStatementCard（10 / 63 屏）", bare: true) {
                AnyView(boardPage(spine: true) {
                    STStatementShelf {
                        STStatementCard(month: ST.t("10 月", "Oct"),
                                        sub: ST.t("31 天 · 86 张 · 收摊 31 / 31 · 满", "31 days · 86 receipts · closed 31 / 31 · FULL"),
                                        total: "£2,140",
                                        note: ST.t("电力剩 £288 · 守住了 · 煤气灯亮满", "Power £288 left · held · gas lamp lit"),
                                        held: true)
                        STStatementCard(month: ST.t("9 月", "Sep"),
                                        sub: ST.t("30 天 · 79 张 · 收摊 26 / 30", "30 days · 79 receipts · closed 26 / 30"),
                                        total: "£2,490",
                                        note: ST.t("搬家那个月 · 电力多出 £62 · 黑板牌 3 / 4", "Moving month · £62 over power · A-board 3 / 4"),
                                        full: false)
                    }
                    STStatementShelf {
                        STStatementCard(month: ST.t("10.20 期", "10.20 period"),
                                        sub: ST.t("→ 11.19 · 31 天 · 88 张 · 收摊 29", "→ 11.19 · 31 days · 88 receipts · closed 29"),
                                        total: "£2,180", note: ST.t("守住了 · 剩 £240", "held · £240 left"), full: false, held: true)
                        STStatementCard(month: ST.t("9.20 期", "9.20 period"),
                                        sub: ST.t("→ 10.19 · 30 天 · 81 张 · 收摊 27", "→ 10.19 · 30 days · 81 receipts · closed 27"),
                                        total: "£2,410", note: ST.t("搬家 · 多出 £38", "moving · £38 over"), full: false)
                    }
                })
            },
            STGallerySection(id: "bars12", title: "STChartBox · STBars12（51 屏）", bare: true) {
                AnyView(boardPage(spine: false) {
                    STChartBox(title: ST.t("每月花了多少 · £", "SPENT PER MONTH · £"),
                               right: ST.t("黑 = 收完摊的整月 · 斜纹 = 这个月还没过完", "BLACK = FULL MONTH · STRIPES = IN PROGRESS")) {
                        STBars12(items: trendMonths)
                    }
                })
            },
            STGallerySection(id: "share", title: "STChartBox · STShare（STSegBar + STRanked，51 屏）", bare: true) {
                AnyView(boardPage(spine: false) {
                    STChartBox(title: ST.t("按店 · 10 月 · £2,140", "BY SHOP · OCT · £2,140"),
                               right: ST.t("7 家 · 按大小排", "7 SHOPS · LARGEST FIRST")) {
                        STShare(parts: shareOct)
                    }
                })
            },
            STGallerySection(id: "goal", title: "STGoalCard（43 屏）", bare: true) {
                AnyView(boardPage(spine: false) {
                    STGoalCard(name: ST.t("日本机票", "Japan flights"), by: ST.t("12.15 前", "by 12.15"), have: "£800", want: "£1,200",
                               on: 13, left: ST.t("还差 £400", "£400 to go"),
                               pace: ST.t("按每月 £300 · 2 个月到 · 想赶上再存 £400", "at £300 a month · 2 months · add £400 to make it"))
                    STGoalCard(name: ST.t("应急", "Emergency"), by: ST.t("不急", "no rush"), have: "£1,350", want: "£3,000",
                               on: 9, left: ST.t("还差 £1,650", "£1,650 to go"),
                               pace: ST.t("按每月 £300 · 6 个月到", "at £300 a month · 6 months"))
                    STGoalCard(name: ST.t("换电脑", "New laptop"), by: ST.t("存到了", "done"), have: "£1,500", want: "£1,500",
                               on: 20, left: ST.t("存到了", "saved"), pace: ST.t("月结单盖「存到了」章", "stamped on the statement"),
                               done: true)
                })
            },
            STGallerySection(id: "tiles", title: "STSlots · STItemTiles · STItemTile（22 屏）", bare: true) {
                AnyView(boardPage(spine: false) {
                    STSectionHeader(ST.t("挂着的", "Up now"), right: ST.t("6 个位置 · 点一个换", "6 spots · tap to swap"))
                    STSlots(items: hungItems)
                    STSectionHeader(ST.t("天上", "Sky"), right: ST.t("2 / 6 · 一个月一件应季的，分四周点亮；亮满才进目录", "2 / 6 · one a month, lit weekly; full = catalog"))
                    STItemTiles(items: skyItems)
                    STSectionHeader(ST.t("路灯", "Lamps"), right: ST.t("3 / 5 · 两盏，样式换着来", "3 / 5 · two lamps, swap the style"))
                    STItemTiles(items: lampItems)
                })
            },
            STGallerySection(id: "guide", title: "STGuideBar（53 / 54 屏）", bare: true) {
                AnyView(VStack(spacing: 0) {
                    boardPage(spine: false) {
                        STGuideBar(step: 1, total: 4, title: ST.t("开街", "Open your street"))
                    }
                    boardPage(spine: true) {
                        STGuideBar(step: 2, total: 4, title: ST.t("记第一笔", "First receipt")).stMargin(top: 20)
                    }
                })
            },
            STGallerySection(id: "coach", title: "STCoachBubble（55 屏文档流 · 54 屏绝对定位）", bare: true) {
                AnyView(VStack(spacing: 0) {
                    boardPage(spine: true) {
                        STCoachBubble(ST.t("每晚 22:00 我提醒你收摊：打一张日结单，整条街亮，+1 封。没花钱也收摊，封一样多；忘了第二天补也算。",
                                           "Every night at 22:00 I remind you to Close up: print a day close, the whole street lights up, +1 seal. Close up even if you spent nothing, same seal; forgot? Close it the next day, it still counts."),
                                      bold: ST.isEnglish ? ["22:00", "Close up", "Close up even if you spent nothing"] : ["22:00", "收摊", "没花钱也收摊"],
                                      direction: .up, number: 3, flow: true)
                    }
                    // 54 屏：x 24 / y 528 / w 262 / up / 1；x 24 / y 672 / w 300 / down / 2（这里 y 都减 500）
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        STCoachBubble(ST.t("点一块招牌进店，自己填金额。房子、订阅这两家想设再设。",
                                           "Tap a sign to enter the shop and type the amount yourself. Home and Subs can wait."),
                                      bold: [ST.t("招牌", "sign")], direction: .up, number: 1, width: 262)
                            .offset(x: 24, y: 28)
                        STCoachBubble(ST.t("或者在这儿跟掌柜说一句「星巴克 4.6」——店和时间它填，你看一眼就付。",
                                           "Or tell the Keeper \"Starbucks 4.6\" here: it fills in shop and time, you check and pay."),
                                      bold: [ST.t("跟掌柜说一句", "tell the Keeper")], direction: .down, number: 2, width: 300)
                            .offset(x: 24, y: 172)
                        STCoachBubble(ST.t("箭头靠右的样子（.right）", "Arrow on the right (.right)"),
                                      direction: .down, right: true, width: 230)
                            .offset(x: 140, y: 300)
                    }
                    .frame(width: 402, height: 380, alignment: .topLeading)
                })
            },
            STGallerySection(id: "choice", title: "STChoiceCard（56 屏）", bare: true) {
                AnyView(boardPage(spine: false) {
                    STChoiceCard(title: ST.t("先看看 · 什么都不设", "Just watch · set nothing"),
                                 sub: ST.t("今天几张 · 本月多少 · 比上月同期多多少 · 想设随时说一句", "Today's receipts · this month · vs last month · say the word any time"),
                                 on: true)
                    STChoiceCard(title: ST.t("设本月电力", "Set monthly power"),
                                 sub: ST.t("给这个月定一个数（不含房租订阅）· 月底守住了月结单盖「守」章 · 没守住什么都不扣",
                                           "Pick a figure for the month (rent and subs excluded) · hold it and the statement gets a HELD seal · miss it and nothing is taken"))
                })
            },
            STGallerySection(id: "ob", title: "STObTitle · STObLead · STObSteps · STObKicker · STObLink（53 屏）", bare: true) {
                AnyView(boardPage(spine: false, vertical: 0) {
                    STGuideBar(step: 1, total: 4, title: ST.t("开街", "Open your street"))
                    STObTitle(ST.t("你的钱\n是一条街", "Your money\nis a street"), bold: [ST.t("街", "street")])
                    STObLead(ST.t("记一笔就是进店付款，打一张小票。今天来过的店亮灯，晚上收摊整条街亮。不用设预算、不用建分类，先记就行。",
                                  "Logging a receipt is paying in a shop. Shops you visited today light up; close up at night and the whole street lights. No budget to set, no categories to build. Just log."))
                    STObSteps {
                        STObStep(icon: "store", title: ST.t("记一笔 = 进店打小票", "Log = pay in a shop"),
                                 sub: ST.t("点招牌，或者跟掌柜说一句「星巴克 32」· +1 章", "Tap a sign, or tell the Keeper \"Starbucks 32\" · +1 stamp"))
                        STObStep(icon: "moon", title: ST.t("晚上收摊 = 打日结单", "Close up at night = day close"),
                                 sub: ST.t("22:00 提醒 · 没花钱也收摊 · +1 封", "22:00 reminder · even on a no-spend day · +1 seal"))
                        STObStep(icon: "bolt", title: ST.t("想规划再通电", "Power on when you want to plan"),
                                 sub: ST.t("说一句「这个月电力 1200」· 不说就只看花了多少", "Say \"power 1200 this month\" · or don't, and just watch"))
                    }
                    STObKicker(ST.t("CURRENCY · 主街的币种", "CURRENCY · MAIN STREET"))
                    STNote(ST.t("以后出国再加别的币种，各自一条街，永远不相加。语言跟系统走，设置里能改。",
                                "Add other currencies when you travel; each gets its own street, never summed. Language follows the system; change it in Settings."))
                    STObLink(prefix: ST.t("换过手机？", "New phone? "), link: ST.t("导入备份", "Import a backup"), suffix: " · CSV / JSON")
                    STObTitle(ST.t("想规划着花？\n可选", "Want to plan?\nOptional"), bold: [ST.t("可选", "Optional")])
                })
            },
        ]
    }

    // MARK: - 版式

    /// 稿图的 .page（带竖栏：左 16 右 62）/ .page.full、.ob（左右 16），内容放 STFlow。
    @MainActor private static func boardPage<C: View>(spine: Bool, vertical: CGFloat = 12, @ViewBuilder _ c: () -> C) -> some View {
        STFlow { c() }
            .padding(.leading, ST.M.pageLeading)
            .padding(.trailing, spine ? ST.M.pageTrailingWithSpine : ST.M.pageTrailing)
            .padding(.vertical, vertical)
            .frame(width: ST.M.mockupWidth, alignment: .leading)
    }

    // MARK: - 示例数据（screens.html）

    /// 10 屏 DAYS：11 月 1–30，9 号没登记、23 号没收摊、24 号今天、25 号起还没到；6 号大额、20 号进账。
    private static var ledgerDays: [STWallDay] {
        let amts: [Int: String] = [1: "£52", 2: "£31", 3: "£18", 4: "£64", 5: "£27", 6: "£1,246", 7: "£38", 8: "£45", 10: "£22",
                                   11: "£59", 12: "£36", 13: "£41", 14: "£28", 15: "£33", 16: "£19", 17: "£72", 18: "£24", 19: "£38",
                                   20: "£46", 21: "£30", 22: "£31"]
        return (1...30).map { (d: Int) -> STWallDay in
            if d == 9 { return STWallDay(d: d, amount: "—", state: [.miss]) }
            if d == 23 { return STWallDay(d: d, amount: "£48", state: [.open]) }
            if d == 24 { return STWallDay(d: d, amount: "£49", state: [.today]) }
            if d > 24 { return STWallDay(d: d, state: [.future]) }
            var s: Set<STDayState> = [.sealed]
            if d == 6 { s.insert(.big) }
            if d == 20 { s.insert(.pay) }
            return STWallDay(d: d, amount: amts[d], state: s)
        }
    }

    /// 63 屏 DAYS_P：结账日 20 号，11.20 排到 12.19；12·1 标出来。
    private static var periodDays: [STWallDay] {
        let amts: [Int: String] = [20: "£46", 21: "£30", 22: "£31"]
        var out = (20...30).map { (d: Int) -> STWallDay in
            if d == 23 { return STWallDay(d: d, amount: "£48", state: [.open]) }
            if d == 24 { return STWallDay(d: d, amount: "£49", state: [.today]) }
            if d > 24 { return STWallDay(d: d, state: [.future]) }
            return STWallDay(d: d, amount: amts[d], state: d == 20 ? [.sealed, .pay] : [.sealed])
        }
        out += (1...19).map { (d: Int) -> STWallDay in
            d == 1 ? STWallDay(d: "12·1", state: [.future, .m1]) : STWallDay(d: d, state: [.future])
        }
        return out
    }

    /// 51 屏 MONTHS（m + ' 月'）。
    private static var trendMonths: [STBarItem] {
        let en = ST.isEnglish
        let names = ["Dec", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov"]
        let ms = [12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
        let vs: [Double] = [2380, 2120, 1980, 2260, 2310, 2090, 2440, 2180, 1870, 2490, 2140, 2098]
        let labs: [Int: String] = [8: "£1,870", 9: "£2,490", 10: "£2,140", 11: "£2,098"]
        return (0..<12).map { (i: Int) -> STBarItem in
            STBarItem(month: en ? names[i] : "\(ms[i]) 月", value: vs[i], label: labs[ms[i]], on: ms[i] == 11, part: ms[i] == 11)
        }
    }

    /// 51 屏 SHARE10。
    private static var shareOct: [STSharePart] {
        [
            STSharePart(name: ST.t("房子 · 订阅", "Home · Subs"), amount: "£1,228", pct: 57),
            STSharePart(name: ST.t("吃饭", "Food"), amount: "£388", pct: 18),
            STSharePart(name: ST.t("日用", "Grocery"), amount: "£226", pct: 11),
            STSharePart(name: ST.t("咖啡", "Coffee"), amount: "£96", pct: 4),
            STSharePart(name: ST.t("出行", "Travel"), amount: "£88", pct: 4),
            STSharePart(name: ST.t("买买", "Shopping"), amount: "£79", pct: 4),
            STSharePart(name: ST.t("玩乐", "Fun"), amount: "£35", pct: 2),
        ]
    }

    /// 22 屏 HUNG（挂着的 6 个位置）。
    private static var hungItems: [STItemTileModel] {
        [
            STItemTileModel(icon: "lights", name: ST.t("天上", "Sky"), state: .on, how: ST.t("灯串 2 / 4", "Lights 2 / 4")),
            STItemTileModel(icon: "lampG", name: ST.t("路灯", "Lamps"), state: .on, how: ST.t("煤气灯", "Gas lamp")),
            STItemTileModel(icon: "bench", name: ST.t("地上 · 左", "Ground · left"), state: .on, how: ST.t("长椅", "Bench")),
            STItemTileModel(icon: "postbox", name: ST.t("地上 · 右", "Ground · right"), state: .on, how: ST.t("邮筒", "Postbox")),
            STItemTileModel(icon: "plant", name: ST.t("橱窗", "Window"), state: .on, how: ST.t("盆栽", "Plant")),
            STItemTileModel(icon: "plaqueE", name: ST.t("牌子", "Plaque"), state: .on, how: ST.t("搪瓷牌", "Enamel plaque")),
        ]
    }

    /// 22 屏 ITEMS「天上」。
    private static var skyItems: [STItemTileModel] {
        [
            STItemTileModel(icon: "lights", name: ST.t("灯串", "Lights"), state: .on, how: ST.t("11 月 · 2 / 4 · 挂着", "Nov · 2 / 4 · up")),
            STItemTileModel(icon: "bunting", name: ST.t("彩旗", "Bunting"), state: .have, how: ST.t("8 月 · 亮满了", "Aug · fully lit")),
            STItemTileModel(icon: "snow", name: ST.t("雪花灯", "Snowflakes"), how: ST.t("12 月", "Dec")),
            STItemTileModel(icon: "stars", name: ST.t("星星灯", "Star lights"), how: ST.t("1 月", "Jan")),
            STItemTileModel(icon: "balloons", name: ST.t("气球", "Balloons"), how: ST.t("4 月", "Apr")),
            STItemTileModel(icon: "umbrellas", name: ST.t("伞串", "Umbrellas"), how: ST.t("5 月", "May")),
        ]
    }

    /// 22 屏 ITEMS「路灯」。
    private static var lampItems: [STItemTileModel] {
        [
            STItemTileModel(icon: "lampC", name: ST.t("经典路灯", "Classic lamp"), state: .have, how: ST.t("50 章", "50 stamps")),
            STItemTileModel(icon: "lampG", name: ST.t("煤气灯", "Gas lamp"), state: .on, how: ST.t("10 月 · 挂着", "Oct · up")),
            STItemTileModel(icon: "lampB", name: ST.t("球形灯", "Globe lamp"), state: .have, how: ST.t("1,200 章", "1,200 stamps")),
            STItemTileModel(icon: "lampN", name: ST.t("霓虹管", "Neon tube"), how: ST.t("2 个满月", "2 full months")),
            STItemTileModel(icon: "lampH", name: ST.t("挂灯", "Hanging lamp"), how: ST.t("2 月", "Feb")),
        ]
    }
}

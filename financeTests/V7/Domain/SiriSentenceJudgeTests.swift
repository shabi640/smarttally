//
//  SiriSentenceJudgeTests.swift
//  financeTests · v7 · Siri「一句话记账」老路（RULINGS 第 202–204、210 条；文120–文127）
//
//  钉的是：① 三种不记（AA、存钱、别人替你付）的判据、先后和回话；② 「帮 / 替 X 垫」读人（公司类词不读）；
//  ③ 确认框 / 记好之后的回话（借出不印「🏷️」、没读到商户 / 没读到是谁、末尾的「⇄」一行）；④ 来源 = 快捷指令。
//  `perform()` 没有单测能跑，所以拼回话、判拒绝都是纯静态函数。⛔ 不起真模型、不碰同意 / 订阅 / 店面存储。
//  回话里的英文走 `L()`，直引号（`ST.straightQuotes`），期望串也写直引号。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct SiriSentenceJudgeTests {

    // MARK: ① 三种不记

    @Test("说 AA / 分摊 → 不记（文120）", arguments: [
        "和小王 AA 了 100，我出 50", "AA 的晚饭 120", "我先垫了 120，AA", "麻辣烫 88 各付一半",
        "Pizza 30, went dutch", "Curry 45, split three ways",
    ])
    func splitIsNotLogged(_ sentence: String) {
        #expect(SiriSentenceJudge.notLogged(sentence) == .split, "\(sentence)")
    }

    @Test("说存钱 → 不记（文121）", arguments: ["今天存了 200", "存了 500 进存钱罐", "put 200 aside", "moved 100 to savings"])
    func savingsIsNotLogged(_ sentence: String) {
        #expect(SiriSentenceJudge.notLogged(sentence) == .savings, "\(sentence)")
    }

    /// 题 373 A：往一张卡里放钱（储值卡充值）不算存钱，照旧当普通花销记（确认框上看得到金额）。
    @Test("存钱那一族里往卡里放钱的不算存钱（373 A）", arguments: ["存了 200 到健身卡", "健身卡充值 500", "充了 300 到健身卡", "topped up my gym card 40"])
    func cardTopUpIsNotSavings(_ sentence: String) {
        #expect(SiriSentenceJudge.notLogged(sentence) == nil, "\(sentence)")
        #expect(!SiriSentenceJudge.isSavings(sentence), "\(sentence)")
    }

    @Test("别人替你付 → 不记（文126）", arguments: [
        "小王帮我垫了 24", "同事替我付了 50 午饭", "朋友帮我先垫了 30",
        "Tom fronted me 30", "Mum paid for me, 25", "Sam covered me 12", "Tom fronted for me, £30",
    ])
    func paidForYouIsNotLogged(_ sentence: String) {
        #expect(SiriSentenceJudge.notLogged(sentence) == .paidForYou, "\(sentence)")
    }

    // 戊 1（2026-12-16 补，RULINGS 203）：别人替你付的，别漏成 1.0 的「垫」= 报销（方向记反）。表里的例句 + 每族自己想的三句。

    @Test("别人替你付（中文）：帮 / 替 / 给 + 我 / 我们 + 垫，人 + 垫，我们 / 咱们，繁体，句首没写是谁", arguments: [
        "小王给我垫了 24", "同事帮我们垫了 300", "小王幫我墊了 24", "朋友替我墊付了 50", "昨天小王给我先垫了 30",
        "老婆替我们付了 80", "帮我垫了 24",
        "室友垫了 60", "小王先垫了 24", "小王垫付了 120", "他垫了 18", "我老公垫的 800", "午饭是小王垫的 24", "让小王垫了 50",
        // 自己想的（每族三句）
        "室友替我垫付了 80", "我哥帮我垫了 200", "阿明幫我們墊了 90",                     // 帮我 / 替我 / 給我們
        "老李昨天垫了 45", "我妈垫的 300", "她刚才已经垫了 66",                              // 人 + 副词 + 垫
        "闺蜜替咱们付了 120", "男朋友给我们垫付了 500", "邻居先帮我垫了 15",                  // 咱们 / 付 / 先
    ])
    func paidForYouChinese(_ sentence: String) {
        #expect(SiriSentenceJudge.isPaidForYou(sentence), "\(sentence)")
        #expect(SiriSentenceJudge.notLogged(sentence) == .paidForYou, "\(sentence)")
    }

    @Test("不是别人替你付（中文）：我替别人垫、请你帮我付、公司付工资、不是人名的字", arguments: [
        "我帮小王垫了 50", "给小王垫了 24", "我给同事垫付了 300", "帮我同事垫了 50", "帮我的同事垫了 50", "替我妈垫了 100",
        "帮我妈付了 200 药费", "我和同事垫了 300", "同事聚餐我垫了 300", "同事聚餐垫了 300", "朋友结婚垫了份子钱 500", "帮我们组垫了 300",
        "小费垫了 20", "老板垫了 200", "公司垫付了 120", "小王让我垫了 24", "老婆床垫 2000", "妈妈垫子 20", "请帮我付一下 30",
        "公司给我付了工资 3000",
        // 自己想的
        "我替同事垫了 40", "我帮老王垫付了 90", "给老李垫了 30",                          // 我垫给别人
        "小张让我垫了 20", "同学聚会我先垫了 100", "高铁垫了 300",                            // 我垫 / 不是人
        "老师傅修车 120", "小吃垫了 8", "给他垫了 18",                                        // 不是人 / 给他垫
    ])
    func notPaidForYouChinese(_ sentence: String) {
        #expect(!SiriSentenceJudge.isPaidForYou(sentence), "\(sentence)")
        #expect(SiriSentenceJudge.notLogged(sentence) != .paidForYou, "\(sentence)")
    }

    @Test("别人替你付（英文）", arguments: [
        "Tom fronted 30 for me", "Tom fronted £30 for us", "Tom paid £20 for me", "Sam paid 45 for us", "My friend Tom paid 30 for me",
        "She paid 18 for my ticket", "Sam covered 12 for me", "Tom covered my lunch 12", "Anna covered us 60", "Tom's already paid 30 for me",
        "My sister picked up the bill for us 80",
        "Tom fronted me 30", "Mum paid for me, 25", "Sam covered me 12", "Tom fronted for me, £30",
        // 自己想的
        "Jack paid 15 for me", "My brother's paid 40 for us", "Priya covered us 25",
        "Lunch 12, Dan paid for our lunch", "He covered my coffee 4", "My wife already paid 60 for us",
    ])
    func paidForYouEnglish(_ sentence: String) {
        #expect(SiriSentenceJudge.isPaidForYou(sentence), "\(sentence)")
    }

    @Test("不是别人替你付（英文）：我 / 我们自己付、没主语、主语是时间 / 饭、我付给别人", arguments: [
        "I've paid 30 for us", "I just paid 30 for us", "paid 30 for us", "Just paid 12 for my lunch", "Yesterday paid 30 for our dinner",
        "We paid 60 for our dinner", "Tom and I paid 60 for our dinner", "I paid Tom 30 for my ticket", "Paid Tom 20 for my ticket",
        "I got lunch for us 40", "Got coffee for me and Sam 8", "I covered Sam 12", "Uber 12 for me and Tom", "Lunch 12 yesterday",
        // 自己想的
        "I paid 15 for us", "My girlfriend and I paid 80 for our dinner", "Dinner 30 for us",
        "Today paid 20 for my train", "We've covered 40 for our groceries", "Tom paid 30 for his own lunch",
    ])
    func notPaidForYouEnglish(_ sentence: String) {
        #expect(!SiriSentenceJudge.isPaidForYou(sentence), "\(sentence)")
    }

    @Test("不该拦的：我替别人付、开口求人的话、普通花销", arguments: [
        "我帮小王垫了 50", "帮同事垫了 50", "我先垫了 120", "请帮我付一下 30", "I fronted 50 for Sam", "fronted 50 for Sam",
        "星巴克 32", "Starbucks 4.50", "Lunch 12 yesterday",
    ])
    func ordinarySentencesPassThrough(_ sentence: String) {
        #expect(SiriSentenceJudge.notLogged(sentence) == nil, "\(sentence)")
    }

    /// 先后：AA → 存钱 → 别人替你付；「我先垫了 120，AA」听 AA。
    @Test("三种同时出现时先听 AA，再听存钱，最后别人替你付")
    func order() {
        #expect(SiriSentenceJudge.notLogged("小王帮我垫了 24，我们 AA") == .split)
        #expect(SiriSentenceJudge.notLogged("Tom fronted me 30, split three ways") == .split)
        #expect(SiriSentenceJudge.notLogged("今天存了 200，Tom paid for me") == .savings)
    }

    /// 在 `LedgerSentenceRules.refusal(for:)` 之后：同一句要是 1.0 已经有拒绝话术，那一句先说（`perform` 里的顺序）。
    @Test("三种不记的句子本身不是 1.0 的拒绝句（排在它之后才轮得到）", arguments: ["和小王 AA 了 100，我出 50", "今天存了 200", "小王帮我垫了 24"])
    func notAnOldRefusal(_ sentence: String) {
        #expect(LedgerSentenceRules.refusal(for: sentence) == nil, "\(sentence)")
    }

    @Test("回话逐字（文120 / 文121 / 文126，中英）")
    func texts() {
        #expect(SiriSentenceJudge.text(.split, lang: "zh-Hans") == "AA 请回 App 记：在钱庄 · 借还记一张欠条，选「AA 一顿饭」；也可以跟掌柜说「4 个人 AA 96」。")
        #expect(SiriSentenceJudge.text(.split, lang: "en") == "Log splits in the app: in Bank · IOUs, start a New IOU and pick Split a meal, or tell the Keeper \"4 people split 96\".")
        #expect(SiriSentenceJudge.text(.savings, lang: "zh-Hans") == "存钱目标在钱庄 · 金库里设。")
        #expect(SiriSentenceJudge.text(.savings, lang: "en") == "Savings goals live in Bank · Vault.")
        #expect(SiriSentenceJudge.text(.savings, lang: "en") == KeeperCopy.elsewhere(.vault, "en"), "存钱那句不抄第二份")
        #expect(SiriSentenceJudge.text(.paidForYou, lang: "zh-Hans") == "别人替你付的请回 App 记：在钱庄 · 借还记一张欠条，选「AA 一顿饭」，谁付的选「别人付的」。")
        #expect(SiriSentenceJudge.text(.paidForYou, lang: "en") == "Log what someone paid for you in the app: in Bank · IOUs, start a New IOU, pick Split a meal, then set Paid by to someone else.")
        // 拒绝话术的老规矩：点名做不到的事、不拟人（回话里不说「我」）。
        for kind in SiriSentenceJudge.NotLogged.allCases {
            #expect(!SiriSentenceJudge.text(kind, lang: "zh-Hans").contains("我"), "\(kind)")
        }
    }

    // 庚（2026-12-16，RULINGS 202 / 203 补）：「垫」的方向。句子表（所有者定的期望）+ 自己想的 20 句。
    // P = 别人替我付（拒绝）；F = 我替别人垫（不拒绝，读得出这个人；"-" = 读不出，照旧报销）；N = 两样都不是（不拒绝）。

    nonisolated private static let directionRowsZh: [(String, String, String)] = [
        ("F", "同事小王", "帮同事小王垫了 50"), ("F", "室友小李", "替室友小李垫了 120"), ("F", "朋友小张", "给朋友小张垫了 30"),
        ("F", "一个朋友", "帮一个朋友垫了 50"), ("F", "两个同事", "帮两个同事垫了 60"), ("F", "-", "替老王他们垫了 80"),
        ("F", "-", "帮小王他们垫了 90"), ("F", "-", "帮小王、小李垫了 60"), ("F", "我的好朋友", "帮我的好朋友垫了 50"),
        ("F", "我最好的朋友", "帮我最好的朋友垫了 50"), ("F", "女朋友的妈妈", "帮女朋友的妈妈垫了 200"), ("F", "我女朋友", "帮我女朋友垫了 50"),
        ("F", "我妈", "替我妈垫了 300"), ("F", "我妈的朋友", "帮我妈的朋友垫了 30"), ("F", "我爸", "我给我爸垫了 100"),
        ("F", "我妈", "给我妈垫了药费 88"), ("F", "隔壁小陈", "昨天替隔壁小陈垫了 25"), ("F", "隔壁的小陈", "帮隔壁的小陈垫了 25"),
        ("F", "楼下老李", "帮楼下老李垫了快递费 12"), ("F", "新来的同事", "中午帮新来的同事垫了 35"), ("F", "合租的小刘", "帮合租的小刘垫了水电 140"),
        ("F", "合租室友", "帮合租室友垫了 30"), ("F", "修车的老王", "帮修车的老王垫了 100"), ("F", "大学同学", "帮大学同学垫了 200"),
        ("F", "前同事", "替前同事垫了 45"), ("F", "小赵", "我先帮小赵垫的 60"), ("F", "小王他妈", "给小王他妈垫了 100"),
        ("F", "好朋友", "帮好朋友垫了 20"), ("F", "同组的同事", "给同组的同事垫了 18"), ("F", "同事小陳", "幫同事小陳墊了 50"),
        ("F", "小王", "帮忙给小王垫了 33"), ("F", "老同学", "帮老同学垫了 70"), ("F", "我室友小李", "帮我室友小李垫了 120"),
        ("F", "几个朋友", "给几个朋友垫了 180"), ("F", "小王和他女朋友", "帮小王和他女朋友垫了 90"), ("F", "同事", "替同事买咖啡垫了 30"),
        ("F", "小王", "帮小王的午饭垫了 22"), ("F", "Tom", "替 Tom 垫了 30"), ("F", "-", "帮部门垫了 200"),
        ("F", "-", "帮公司垫了 300"), ("P", "", "小王垫了 24"), ("P", "", "小王先垫了 24"),
        ("P", "", "我同事垫的午饭 30"), ("P", "", "我老公垫了 120"), ("P", "", "让小王垫了 50"),
        ("P", "", "小王帮我垫了 24"), ("P", "", "小王给我垫了 24"), ("P", "", "小王替我们垫了 96"),
        ("P", "", "老板帮我垫了 200"), ("P", "", "房东帮我垫了水费 80"), ("P", "", "我妈帮我付了 300"),
        ("P", "", "她帮我付了 20"), ("P", "", "室友小李垫了 120"), ("P", "", "同事小王先垫的 50"),
        ("P", "", "昨天小王垫了 30"), ("P", "", "午饭老李垫的 45"), ("P", "", "早上他帮我垫了 10"),
        ("P", "", "午饭是同事垫的 35"), ("P", "", "朋友替我垫了 60"), ("P", "", "饭钱小王先垫了 40"),
        ("P", "", "这顿我朋友垫的 60"), ("P", "", "打车费同事垫了 18"), ("P", "", "给孩子报班我老公垫了 500"),
        ("P", "", "给小王买生日蛋糕同事垫了 40"), ("P", "", "给小王的礼物，同事垫了 50"), ("N", "", "买了床垫 800"),
        ("N", "", "垫了 120"), ("N", "", "我垫了 120"), ("N", "", "我先垫了 120"),
        ("N", "", "我和同事垫了 50"), ("N", "", "我和室友小李垫了 50"), ("N", "", "我跟小王一起垫了 80"),
        ("N", "", "公司垫了 300"), ("N", "", "给我付了工资 3000"), ("N", "", "帮我付一下 20"),
        ("N", "", "请帮我垫 20"), ("N", "", "给老婆买坐垫 60"), ("N", "", "给小王买鼠标垫 40"),
        ("N", "", "给猫买了尿垫 30"), ("N", "", "老公的瑜伽垫 120"), ("N", "", "给孩子买餐垫 25"),
        ("N", "", "帮小王买了汽车脚垫 99"), ("N", "", "小王还我垫的 50"), ("N", "", "同事还了我垫的午饭 30"),
        ("N", "", "小王把我垫的 50 还了"), ("N", "", "朋友转我垫付的 80"),
        // 自己想的（两个方向各半，口语）
        ("F", "室友小周", "我帮室友小周垫了房租 900"), ("F", "表姐", "昨天晚上替表姐垫了 66"), ("F", "隔壁组的小赵", "今天中午给隔壁组的小赵垫了 28"),
        ("F", "我弟", "帮我弟垫了学费 300"), ("F", "老张他爸", "替老张他爸垫了药费 200"), ("F", "男朋友的室友", "晚上帮男朋友的室友垫了 40"),
        ("F", "小周", "给小周垫付了 70，他说周末还"), ("P", "", "打车费是室友小周垫的 30"), ("P", "", "小赵昨天先垫了房租 900"),
        ("P", "", "我姐垫了 120"), ("P", "", "吃饭的时候同事老刘垫的 56"), ("P", "", "给孩子买书，我爱人垫了 120"),
        ("P", "", "老同学老刘先垫了 77"), ("P", "", "给小王买蛋糕我老公先垫了 60"),
    ]

    nonisolated private static let directionRowsEn: [(String, String, String)] = [
        ("P", "", "Tom paid 20 for me"), ("P", "", "Tom paid for me 20"), ("P", "", "My friend covered me 20"),
        ("P", "", "Priya covered us 25"), ("P", "", "Sam picked up lunch for us 40"), ("P", "", "dad paid 30 for my ticket"),
        ("P", "", "Tom fronted me 30"), ("P", "", "she got lunch for me 12"), ("P", "", "Jack paid 15 for my ticket"),
        ("P", "", "They got coffee for us 8"), ("N", "", "Tom paid me 30 for my bike"), ("N", "", "Sam paid me back 20 for our dinner"),
        ("N", "", "Client paid 500 for my design work"), ("N", "", "Work paid 40 for my train"), ("N", "", "Got paid 500 for my shift"),
        ("N", "", "I paid 20 for us"), ("N", "", "Paid 20 for our lunch"), ("N", "", "Just paid 30 for my phone"),
        ("N", "", "Yesterday paid 40 for our tickets"), ("N", "", "Rent paid 800 for my flat"), ("N", "", "Insurance paid 200 for my phone"),
        ("N", "", "Vinted paid 15 for my jacket"), ("N", "", "eBay paid 30 for my shoes"), ("N", "", "Mum paid me 50 for my birthday"),
        ("N", "", "Tom paid us 40 for our sofa"), ("N", "", "My tenant paid 800 for my flat"), ("N", "", "Dad paid me back 30 for our lunch"),
        ("N", "", "Customer paid 60 for my painting"), ("F", "Sam", "fronted 50 for Sam"), ("F", "Sam", "I fronted 30 for my friend Sam"),
        ("F", "Priya", "fronted lunch for Priya 20"), ("F", "Sam", "fronted the tickets for Sam 60"), ("F", "-", "fronted the deposit for our flat 500"),
        ("F", "-", "fronted 50 for my work trip"), ("N", "", "I paid 20 for Tom"),
        // 自己想的
        ("P", "", "Anna fronted 40 for me and Tom"), ("P", "", "My flatmate covered the deposit for us 300"), ("N", "", "Freelance client paid 300 for my logo"),
        ("N", "", "Mum paid us back 25 for the shopping"), ("F", "Marta", "I fronted dinner for Marta 50"), ("F", "Joe", "fronted the cab for my flatmate Joe 18"),
    ]

    private static func checkDirection(_ row: (String, String, String)) {
        let (want, name, s) = row
        #expect(SiriSentenceJudge.isPaidForYou(s) == (want == "P"), "\(s)")
        if want == "P" {
            #expect(SiriSentenceJudge.notLogged(s) == .paidForYou, "\(s)")
        } else {
            #expect(SiriSentenceJudge.notLogged(s) != .paidForYou, "\(s)")
        }
        if want == "F" { #expect((SiriSentenceJudge.frontedForName(s) ?? "-") == name, "\(s)") }
    }

    @Test("垫的方向（中文）：我替别人垫不拒绝并读得出人，别人替我垫拒绝", arguments: directionRowsZh)
    func directionChinese(_ row: (String, String, String)) { Self.checkDirection(row) }

    @Test("垫的方向（英文）：paid me / 机构付款不拒绝，fronted … for X 读得出人", arguments: directionRowsEn)
    func directionEnglish(_ row: (String, String, String)) { Self.checkDirection(row) }

    /// 庚：「垫」字在别的词里（鼠标垫 / 坐垫 / 尿垫）1.0 的判据不能读成报销，否则「给小王买鼠标垫 40」会被 `readingFrontedFor` 记成借给谁。
    @Test("给 X 买 …垫（鼠标垫 / 坐垫 / 尿垫）不是报销（所以不会被记成借给谁）", arguments: ["给小王买鼠标垫 40", "给老婆买坐垫 60", "给猫买了尿垫 30"])
    func padNounsAreNotReimbursable(_ sentence: String) {
        #expect(LedgerSentenceRules.kind(for: sentence) != .reimbursable, "\(sentence)")
    }

    // MARK: ② 「垫」读人

    @Test("帮 / 替 X 垫 → 读出 X", arguments: [
        ("帮同事垫了 50", "同事"), ("替小王垫付了 120", "小王"), ("帮小王先垫了 30", "小王"), ("帮朋友付了 40 的饭", "朋友"),
        ("fronted 50 for Sam", "Sam"), ("fronted £50 for Sam", "Sam"), ("Fronted 50 quid for Sam", "Sam"),
        ("fronted 50 for my friend Sam", "Sam"), ("fronted 20 for my colleague", "colleague"), ("fronted for Sam, 40", "Sam"),
    ])
    func readsThePerson(_ sentence: String, _ who: String) {
        #expect(SiriSentenceJudge.frontedForName(sentence) == who, "\(sentence)")
    }

    // 戊 2（2026-12-16 补，RULINGS 202）：名字别多吃（欠条上的人名不能成了「同事买咖啡」）。
    @Test("替 / 帮 / 给 谁垫：名字只读到动作、时间、吃喝车票这类词之前", arguments: [
        ("替同事买咖啡垫了 30", "同事"), ("帮小王买了杯奶茶垫了 18", "小王"), ("帮小王在超市垫了 30", "小王"), ("帮小王昨天垫了 30", "小王"),
        ("替小王午饭垫了 24", "小王"), ("帮小王的午饭垫了 24", "小王"), ("帮同事打车垫了 45", "同事"), ("幫同事買咖啡墊了 30", "同事"),
        ("帮我妈妈交水电费垫了 100", "我妈妈"), ("帮我妈垫了 100", "我妈"), ("帮女朋友的妈妈垫了 200", "女朋友的妈妈"),
        ("帮小王和小李垫了 60", "小王和小李"), ("替 Tom 垫了 30", "Tom"), ("帮 Tom 买票垫了 30", "Tom"),
        ("给小王垫了 24", "小王"), ("给同事先垫了 60", "同事"), ("給小王墊了 24", "小王"),
        ("给小王垫付了 120", "小王"), ("替 Tom 垫付了 30", "Tom"),
        // 自己想的（每族三句）
        ("替室友买药垫了 50", "室友"), ("帮老王打车垫了 25", "老王"), ("給同學買票墊了 40", "同學"),
        ("帮闺蜜订房垫了 300", "闺蜜"), ("帮朋友的哥哥垫了 80", "朋友的哥哥"), ("帮我爸交电费垫了 200", "我爸"),
        ("给 Anna 垫了 25", "Anna"), ("给室友昨天垫了 33", "室友"), ("替邻居先垫了 15", "邻居"),
    ])
    func nameStopsBeforeTheAction(_ sentence: String, _ who: String) {
        #expect(SiriSentenceJudge.frontedForName(sentence) == who, "\(sentence)")
    }

    @Test("名字读不出（大家 / 部门 / 团队 / 我们组 / 我）或「给」是付给 / 转给 / 借给 → 不读（照旧报销）", arguments: [
        "帮大家买咖啡垫了 60", "帮部门买奶茶垫了 120", "帮我们组垫了 300", "给团队垫了 200", "给我垫了 50",
        // 自己想的
        "帮全家订票垫了 500", "替大伙买饭垫了 90", "给我们垫了 40",
        "付给小王 50", "转给小王垫了 30", "借给小王 200",
    ])
    func nameNotReadable(_ sentence: String) {
        #expect(SiriSentenceJudge.frontedForName(sentence) == nil, "\(sentence)")
    }

    @Test("「给 X 垫付了 N」「替 Tom 垫付了 N」读得出金额，读数文本把「垫付」当「垫」", arguments: [
        ("给小王垫付了 120", "小王", 120.0), ("替 Tom 垫付了 30", "Tom", 30.0), ("給小王墊付了 80", "小王", 80.0),
        ("替室友买药垫付了 50", "室友", 50.0), ("给 Anna 垫付了 25", "Anna", 25.0),
    ])
    func newShapesReadTheAmount(_ said: String, _ who: String, _ amount: Double) {
        #expect(SiriSentenceJudge.frontedForName(said) == who, "\(said)")
        let d = rulesRead(SiriSentenceJudge.readingText(said))
        #expect(d.amount == amount, "\(said) → \(String(describing: d.amount))")
        #expect(d.kind == .reimbursable, "\(said)")
        let after = SiriSentenceJudge.readingFrontedFor(d, utterance: said)
        #expect(after.kind == .loan && after.merchant == who && after.amount == amount, "\(said)")
    }

    @Test("X 是公司 / 单位 / 老板 / 领导 / 财务 / 报销，或句里说到这些词 → 不读（照旧报销）", arguments: [
        "帮老板垫了 200", "帮领导垫了 200", "帮公司垫了 300", "帮财务垫了 80", "帮单位垫了 100", "替公司垫付了 500",
        "帮同事垫了 50，找公司报销", "帮同事垫了 50，能报销", "帮同事垫了 50，老板说回头给",
        "fronted 50 for work", "fronted 50 for the boss", "fronted 30 for the company", "fronted 30 for Sam at the office",
        "fronted 40 for Sam, on expenses", "fronted 40 for Sam, will claim it", "fronted 30 for the office lunch",
    ])
    func companyWordsAreNotRead(_ sentence: String) {
        #expect(SiriSentenceJudge.frontedForName(sentence) == nil, "\(sentence)")
    }

    @Test("只说「垫了」没说替谁 → 不读（照旧报销）", arguments: [
        "我先垫了 120", "垫了 50", "帮忙垫了 50", "帮我垫了 50", "fronted 50", "fronted £30 for the team lunch", "fronted 50 for lunch", "fronted 20 for him",
    ])
    func noPersonNoRead(_ sentence: String) {
        #expect(SiriSentenceJudge.frontedForName(sentence) == nil, "\(sentence)")
    }

    // MARK: ②' 「垫付」读不出金额（1.0 把「人名 + 付了 N」的数收起来）

    /// 1.0 的纯规则层读一句话（零模型调用；和 `RulesOnlyKeeperModel.sentence` 同一个入口）。
    private func rulesRead(_ sentence: String) -> LedgerSentenceDraft {
        LedgerSentenceRules.resolve(utterance: sentence, raw: [:], categories: ["Dining", "Groceries", "Other"],
                                    currencies: ["GBP"], accounts: [], homeCurrency: "GBP")
    }

    @Test("替 / 帮 X 垫付了 N：中文四例（替 / 帮 / 帮忙给 / 繁体）读出 X，读数文本把「垫付」当「垫」，1.0 读得出金额、档位是报销", arguments: [
        ("替小王垫付了 120", "小王", "替小王垫了 120"),
        ("帮小王垫付了 120", "小王", "帮小王垫了 120"),
        ("帮忙给小王垫付了 120", "小王", "帮忙给小王垫了 120"),
        ("幫小王墊付了 120", "小王", "帮小王垫了 120"),
    ])
    func fronting垫付ReadsTheAmount(_ said: String, _ who: String, _ reading: String) {
        #expect(SiriSentenceJudge.frontedForName(said) == who, "\(said)")
        #expect(SiriSentenceJudge.readingText(said) == reading, "\(said)")
        let d = rulesRead(SiriSentenceJudge.readingText(said))
        #expect(d.amount == 120, "\(said) → \(String(describing: d.amount))")
        #expect(d.kind == .reimbursable, "\(said)")
        // 读出 X 之后照旧走「借给 X」那条路（原话读 X，不是读数文本）。
        let after = SiriSentenceJudge.readingFrontedFor(d, utterance: said)
        #expect(after.kind == .loan && after.merchant == who && after.amount == 120, "\(said)")
    }

    @Test("没读出替谁垫 / 是公司 / 没说垫 → 读数文本原样（「小王垫付了 120」「公司垫付了 120」「帮朋友付了 40 的饭」照旧）", arguments: [
        "小王垫付了 120", "公司垫付了 120", "帮朋友付了 40 的饭", "帮老板垫付了 200", "帮同事垫付了 50，找公司报销",
        "我先垫付了 120", "帮忙垫付了 50", "星巴克 32", "fronted 50 for Sam",
    ])
    func readingTextLeavesOtherSentencesAlone(_ said: String) {
        #expect(SiriSentenceJudge.readingText(said) == said, "\(said)")
    }

    private func reimbursableDraft(merchant: String? = "Pret") -> LedgerSentenceDraft {
        LedgerSentenceDraft(merchant: merchant, amount: 50, amountToken: nil, amountCandidateCount: 1, currency: "GBP",
                            day: .today, daySaid: false, category: "Dining", categoryWasUserSelected: false,
                            categoryEvidence: .merchantRule, kind: .reimbursable, note: "x", taxRelevant: true)
    }

    @Test("草稿是报销、读出了 X → 改成借出：商户 = X、清掉分类，别的格不动")
    func reimbursableBecomesLoan() {
        let before = reimbursableDraft()
        let after = SiriSentenceJudge.readingFrontedFor(before, utterance: "帮同事垫了 50")
        #expect(after.kind == .loan && after.merchant == "同事")
        #expect(after.category == nil && after.categoryEvidence == .noEvidence && !after.categoryWasUserSelected && !after.shared)
        #expect(after.amount == before.amount && after.currency == before.currency && after.note == before.note && after.taxRelevant == before.taxRelevant)
        #expect(after.transactionDraft(today: Date()).entryKind == LedgerEntryKind.loanOut.rawValue, "照「借给张三 500」那条路落：借出")
    }

    @Test("不是报销档、或没读出 X、或是公司那一类 → 草稿原样")
    func otherDraftsAreUntouched() {
        let reimb = reimbursableDraft()
        #expect(SiriSentenceJudge.readingFrontedFor(reimb, utterance: "我先垫了 120") == reimb)
        #expect(SiriSentenceJudge.readingFrontedFor(reimb, utterance: "帮老板垫了 200") == reimb)
        var plain = reimbursableDraft(); plain.kind = nil
        #expect(SiriSentenceJudge.readingFrontedFor(plain, utterance: "帮同事垫了 50") == plain)
        var loan = reimbursableDraft(); loan.kind = .loan
        #expect(SiriSentenceJudge.readingFrontedFor(loan, utterance: "帮同事垫了 50") == loan)
    }

    // MARK: ③ 确认框和记好之后的回话

    private func draft(merchant: String? = "同事", kind: LedgerQueryKind? = .loan, category: String? = nil) -> LedgerSentenceDraft {
        LedgerSentenceDraft(merchant: merchant, amount: 50, amountToken: nil, amountCandidateCount: 1, currency: "GBP",
                            day: .today, daySaid: true, category: category, kind: kind)
    }

    private var now: Date { Date(timeIntervalSince1970: 1_787_000_000) }

    @Test("借出的确认框：不印「🏷️」，印「⇄ 欠条」（中英）")
    func loanSummaryHasNoShopLine() {
        for (lang, iou) in [("zh-Hans", "⇄ 欠条"), ("en", "⇄ IOU")] {
            let text = LogSentenceIntent.summaryText(draft(), lang: lang, now: now, calendar: .current)
            #expect(!text.contains("🏷️"), "\(lang): \(text)")
            #expect(text.contains("🏠 同事") && text.contains("💰") && text.contains("📅") && text.contains(iou), "\(lang): \(text)")
        }
    }

    @Test("借出没读出是谁：印「🏠 别人」和「（没读到是谁）」（文125）")
    func loanWithoutNameSaysSo() {
        let zh = LogSentenceIntent.summaryText(draft(merchant: nil), lang: "zh-Hans", now: now, calendar: .current)
        #expect(zh.contains("🏠 别人") && zh.contains("（没读到是谁）") && !zh.contains("没读到商户") && !zh.contains("未知商户") && !zh.contains("🏷️"), "\(zh)")
        let en = LogSentenceIntent.summaryText(draft(merchant: nil), lang: "en", now: now, calendar: .current)
        #expect(en.contains("🏠 someone") && en.contains("(no name found)") && !en.contains("no merchant found") && !en.contains("🏷️"), "\(en)")
    }

    @Test("没读到商户的普通花销：换文122，不再承诺「保存后补」")
    func noMerchantLineIsShort() {
        let zh = LogSentenceIntent.summaryText(draft(merchant: nil, kind: nil, category: "Dining"), lang: "zh-Hans", now: now, calendar: .current)
        #expect(zh.hasSuffix("（没读到商户）") && !zh.contains("保存后") && zh.contains("未知商户") && zh.contains("🏷️"), "\(zh)")
        let en = LogSentenceIntent.summaryText(draft(merchant: nil, kind: nil, category: "Dining"), lang: "en", now: now, calendar: .current)
        #expect(en.hasSuffix("(no merchant found)") && !en.contains("afterwards") && en.contains("Unknown merchant"), "\(en)")
    }

    @Test("报销的确认框照旧印「🏷️」，印「⇄ 等报销」")
    func reimbursableSummary() {
        let zh = LogSentenceIntent.summaryText(draft(merchant: "Pret", kind: .reimbursable, category: "Dining"), lang: "zh-Hans", now: now, calendar: .current)
        #expect(zh.contains("🏷️") && zh.contains("⇄ 等报销"), "\(zh)")
        let en = LogSentenceIntent.summaryText(draft(merchant: "Pret", kind: .reimbursable, category: "Dining"), lang: "en", now: now, calendar: .current)
        #expect(en.contains("⇄ Awaiting claim"), "\(en)")
    }

    private let body = "🏠 Pret\n💰 £50.00\n🏷️ Dining\n📅 18 Aug 2026"

    @Test("记好之后的回话：借出去掉「🏷️」、末尾加「⇄ 欠条」；报销末尾加「⇄ 等报销」；普通一个字不动")
    func receiptDialog() {
        let loan = LogSentenceIntent.receiptDialogText(prefix: "Saved", body: body, entryKind: LedgerEntryKind.loanOut.rawValue, suffix: nil, lang: "zh-Hans")
        #expect(loan == "Saved\n🏠 Pret\n💰 £50.00\n📅 18 Aug 2026\n⇄ 欠条")
        let loanEn = LogSentenceIntent.receiptDialogText(prefix: "Saved", body: body, entryKind: LedgerEntryKind.loanOut.rawValue, suffix: "tip", lang: "en")
        #expect(loanEn == "Saved\n🏠 Pret\n💰 £50.00\n📅 18 Aug 2026\n⇄ IOU\n\ntip")
        let claim = LogSentenceIntent.receiptDialogText(prefix: "Saved", body: body, entryKind: LedgerEntryKind.reimbursable.rawValue, suffix: nil, lang: "zh-Hans")
        #expect(claim == "Saved\n\(body)\n⇄ 等报销")
        let claimEn = LogSentenceIntent.receiptDialogText(prefix: "Saved", body: body, entryKind: LedgerEntryKind.reimbursable.rawValue, suffix: nil, lang: "en")
        #expect(claimEn.hasSuffix("⇄ Awaiting claim"))
        let plain = LogSentenceIntent.receiptDialogText(prefix: "Saved", body: body, entryKind: nil, suffix: "tip", lang: "en")
        #expect(plain == "Saved\n\(body)\n\ntip", "普通花销：和改之前逐字相同（前缀 + 正文 + 洞察尾巴）")
    }

    @Test("文127：钱进来那句（中英）；缺金额那句不变")
    func moneyInLine() {
        #expect(LogSentenceIntent.notConfirmableText(utterance: "小王还了我 200", lang: "zh-Hans")
                == "看起来是钱进来了，这一笔没有记。进账、借来的钱在 App 的钱庄里记；是你付出去的，就说「我付了……」再记一次。")
        #expect(LogSentenceIntent.notConfirmableText(utterance: "小王还了我 200", lang: "en")
                == "This looks like money coming in, so nothing was logged. Log income or money you borrowed in the app's Bank; if you paid it, say \"I paid …\" and try again.")
        #expect(LogSentenceIntent.notConfirmableText(utterance: "Starbucks coffee", lang: "zh-Hans") == "请补充金额，例如「咖啡 32」。")
    }

    // MARK: ④ 来源

    private func makeContext() throws -> ModelContext {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        try ctx.save()
        return ctx
    }

    @Test("来源：传了就写（快捷指令 = shortcut、截图 = ocr），不传还是空（别的调用点不变）")
    func sourceIsWrittenWhenGiven() throws {
        let ctx = try makeContext()
        let d = draft(merchant: "BAKERY STALL 0712", kind: nil).transactionDraft(today: Date())
        let withSource = try TransactionSharedLogic.saveAndFinish(draft: d, rule: .none, context: ctx, isAutoRecord: false,
                                                                  categoryIsExplicit: false, source: ReceiptSource.shortcut)
        #expect(withSource.transaction.source == "shortcut")
        var other = d; other.merchant = "BAKERY STALL 0713"
        let ocr = try TransactionSharedLogic.saveAndFinish(draft: other, rule: .none, context: ctx, isAutoRecord: false,
                                                           categoryIsExplicit: false, source: ReceiptSource.ocr)
        #expect(ocr.transaction.source == "ocr")
        other.merchant = "BAKERY STALL 0714"
        let none = try TransactionSharedLogic.saveAndFinish(draft: other, rule: .none, context: ctx, isAutoRecord: false, categoryIsExplicit: false)
        #expect(none.transaction.source == nil)
    }
}

//
//  W1bTableTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W1b：把没联网那条路的例句表打出来（交付说明 `docs/v7/ai/W1b-NOTES.md` 第 4 节照它填）
//
//  一段，每行 `W1B|编号|原句|没联网这一轮|联网第一跳`：清单与对照句（`W1aCorpus.all`，74 条）、对方 51 句（`W1aCorpus.win`）、
//  W1b 另加的同族说法（`W1bCorpus.extras`，X 组）。没联网 = 不同意、手机有 Apple 智能（端侧那只模型是只跑 1.0 规则层的替身）。
//  打到控制台，同时作为附件 `w1b-table.tsv` 记进 xcresult；设了环境变量 `W1B_TABLE_OUT`（测试跑法前缀 `TEST_RUNNER_`）就再写一份到那个路径。
//  改前那一列是在基准 302b0f4d 上临时加同一份探针跑的（W1b-NOTES 第 4 节写了怎么来的）。⛔ 两只模型都是规则层替身，不跑真 Claude / Apple 智能。
//

import Testing
import Foundation
import SwiftData
@testable import finance

/// W1b 另加的例句：清单那几族的同族说法（进账 / 借还 / 还… / 贴纸 / 电力 / 日子 / 币种 / AA / 问账），编号 X-001…，与探针那一趟同序。
enum W1bCorpus {
    static let extras: [W1aCase] = [
        // 进账
        "工资 3200", "利息 4.2", "妈妈转了 200", "老公转了我 5000", "收到工资 3200", "工资到账 3200", "发工资了 3200", "红包 200",
        "收到红包 200", "奖金 500", "卖了旧相机 80", "salary 3200", "got paid 3200", "Mum sent me 50", "200 from Mum", "小王转给我 50",
        "转账 50 给小王", "我转了小王 200", "抢了个红包 8", "公司发了奖金 500", "存款利息 4.2", "工资卡 200",
        // 借
        "问小王借了 500", "小王借给我 500", "我欠小李 24", "I borrowed 50 from Tom", "Tom lent me 50", "我跟小李借了 200",
        "借给小李 200", "lent Tom 50", "小王跟我借了 500 块", "Sam borrowed 20 from me",
        // 还
        "小李还了我 200", "还了小王 200", "还给小王 200", "还了 200", "小王还我 50", "Li paid me back 20", "paid Wang back 20",
        // B5
        "还买了水 3 块", "还吃了碗面 18", "还小王 100", "还王明 100", "还花呗 300", "还车贷 2000", "先还小王 100", "还清小王 300",
        "小李帮我付了 24", "小李替我付了午饭 30", "帮我垫了 24", "我帮小李付了 24", "还喝了杯奶茶 18", "还打了车 25", "还交了电费 68",
        "还有咖啡 3", "还阿明 24", "还Sam 20", "还妈妈 200",
        // 贴纸
        "这张贴税", "刚才那笔报销", "mark that as tax", "that one is tax", "这笔是线上的", "刚才那张算报销吗", "这个算线上", "这个报销",
        // 电力
        "电力 1200 就行", "预算 100", "set the budget to 1500", "power bank 25", "吃饭预算 300", "咖啡预算还剩多少", "不要咖啡预算了",
        "budget airline ticket 89", "每月预算 3000", "Food budget 300", "coffee budget left?", "超预算了 50", "预算 1200 吧",
        // 日子
        "11 月 8 号星巴克 32", "Nov 8 Tesco 12.40", "明天的电影票 30", "下个月的房租 800", "3 days ago lunch 12", "8号线地铁 3",
        "上周五打车 20", "周五打车 20", "上周三 星巴克 32", "8日 Tesco 32", "the 8th Tesco 12.40", "Tesco 12.40 on Nov 8",
        // 币种
        "午饭 15 块", "咖啡 3.5 镑", "拉面 1200 日元", "火锅 200 人民币", "午饭 $15", "午饭 15 美元", "晚饭 €30", "Ramen ¥1200",
        "coffee 3 dollars", "taxi 20 USD", "火锅 200 RMB", "拉面 1200 円", "dinner 45 EUR", "taxi 15 quid",
        // 多个数
        "午饭 15 咖啡 3.5 打车 20",
        // AA
        "Nando's 96 AA", "split the bill 60", "lunch with Tom 15", "AA 120", "AA制 吃饭 120", "membership AA 145",
        // 问
        "8 号那天买了什么", "11 月 8 号买了什么", "这个月咖啡喝了多少", "上个月花了多少", "今天花了多少", "昨天花了多少",
        // 杂
        "打车 15", "算了", "买了杯咖啡", "Coffee 3.5", "Tesco 12.40",
    ].enumerated().map { W1aCase(String(format: "X-%03d", $0.offset + 1), $0.element) }
}

@Suite(.v7Serial) @MainActor
struct W1bTableTests {

    /// 造表的工具，不是断言行为的测试：每句例句都要重新种一遍稿图夹具，放在整套单测里一条就要跑很久、占着全机唯一的模拟器
    /// （2026-11-14 实测：整套单测 41 分钟，取样时正在跑它）。给了 `W1B_TABLE_OUT`（测试跑法前缀 `TEST_RUNNER_`）才跑，平常是「跳过」；
    /// 同一批例句的行为由本目录别的套件逐句断言。
    @Test(.enabled(if: ProcessInfo.processInfo.environment["W1B_TABLE_OUT"] != nil))
    func printTheTable() async throws {
        var lines: [String] = ["W1B|编号|原句|没联网这一轮|联网第一跳"]
        for c in W1aCorpus.all + W1aCorpus.win + W1bCorpus.extras {
            let device = try await W1aHarness.device(c)
            let cloud = try await W1aHarness.cloud(c)
            lines.append("W1B|\(c.id)|\(Self.label(c))|\(device.summary)|\(cloud.path?.rawValue ?? "?")")
        }
        let text = lines.joined(separator: "\n") + "\n"
        print(text)
        Attachment.record(text, named: "w1b-table.tsv")
        if let path = ProcessInfo.processInfo.environment["W1B_TABLE_OUT"] { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
        #expect(lines.count == W1aCorpus.all.count + W1aCorpus.win.count + W1bCorpus.extras.count + 1)
    }

    private static func label(_ c: W1aCase) -> String {
        let setup = c.setup.isEmpty ? "" : "（先说「\(c.setup.joined(separator: "」「"))」）"
        return setup + c.said
    }
}

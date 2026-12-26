//
//  STGallery+Lists.swift
//  v7 设计层 · 组件画廊 · lists 组（列表 / 开关 / 抽屉 / 搜索 / 筛选 / 几条街 / 图标格 / 常去 / 日期格 / 选店 /
//  日期条 / 时间 / 贴纸 / 欠条图 / 合并）
//
//  示例数据从 screens.html 对应屏抄（中英两份：ST.t；英文按 i18n-en-1/2/3.js，英文里的弯引号换直引号）。
//  弹层里的那几节（days / pick / datestrip / tagpick / iou）套 `.environment(\.stInSheet, true)` + 面板底
//  （夜街 --panel、白天 --white，顶上一道 3px 荧光黄 / 黑线，padding 10px 16px 34px —— kit.css `.sheet`）。
//

import SwiftUI

extension STComponentGallery {
    @MainActor static var lists: [STGallerySection] {
        [
            STGallerySection(id: "list", title: "STList · STListRow · STSwitch（16 设置）") {
                AnyView(Group {
                    STSectionHeader(ST.t("营业", "Hours"), right: "HOURS").stMargin(top: 0, bottom: 8)
                    STList {
                        STListRow(label: ST.t("22:00 收摊提醒", "22:00 closing reminder"),
                                  small: ST.t("每天一条，当天收过就不发 · 点开看锁屏上长什么样",
                                              "One a day, skipped once you've closed · tap to see it on the lock screen"),
                                  toggle: .constant(true), onTap: {})
                        STListRow(label: ST.t("周一换告示", "New board every Monday"), toggle: .constant(true))
                        STListRow(label: ST.t("街上的东西", "Street items"),
                                  small: ST.t("6 个位置 · 有了 11 / 32 · 换着挂", "6 spots · own 11 / 32 · swap any time"),
                                  value: ST.t("目录", "Catalog"), onTap: {})
                        STListRow(label: ST.t("音效 · 打小票的声音", "Sound · receipt printer"), toggle: .constant(true))
                    }
                    STSectionHeader(ST.t("电力和额度", "Power and limits"), right: ST.t("POWER · 可选", "POWER · OPTIONAL"))
                    STList {
                        STListRow(label: ST.t("本月电力（总额度）", "Monthly power (total)"),
                                  small: ST.t("£1,200 · 不含房租和订阅 · 不设就只看花了多少", "£1,200 · excludes rent and subs · unset = just watch"),
                                  value: "£1,200", onTap: {})
                        STListRow(label: ST.t("按店定额度", "Limits by shop"),
                                  small: ST.t("2 家定了 · 咖啡 £120 · 买买 £150 · 其他没定，一样记",
                                              "2 set · Coffee £120 · Shopping £150 · others unset, logged the same"),
                                  value: "2 / 10", onTap: {})
                        STListRow(label: ST.t("固定账单", "Fixed bills"),
                                  small: ST.t("房租 1,200 · 6 号 / Netflix 15.99 · 6 号 / 电费 62 · 24 号 先问我 / Spotify 停了",
                                              "Rent 1,200 · 6th / Netflix 15.99 · 6th / Electricity 62 · 24th ask me / Spotify paused"),
                                  value: ST.t("3 条", "3"), onTap: {})
                    }
                    STSectionHeader(ST.t("账本", "Ledger"), right: "LEDGER")
                    STList(compact: true) {
                        STListRow(label: ST.t("结账日 · 一个月从几号开始", "Month starts on"),
                                  small: ST.t("现在 1 号 · 自然月 · 发薪日 20 号的人改成 20 号，电力也从那天算",
                                              "Now the 1st · calendar month · paid on the 20th? Switch to the 20th and power restarts that day"),
                                  value: ST.t("1 号", "1st"), onTap: {})
                        STListRow(label: ST.t("店 · 9 家 + 1 家自己开的", "Shops · 9 + 1 of your own"),
                                  small: ST.t("开新店、改名、合并、关店、排顺序；关店不删小票", "Open, rename, merge, close, reorder; closing keeps receipts"),
                                  value: ST.t("10 家", "10 shops"), onTap: {})
                        STListRow(label: ST.t("主币种 · 英镑街", "Main currency · £ street"),
                                  small: ST.t("别的币种各自一条街，永远不相加 · 日元街 1 条", "Each currency is its own street, never summed · 1 yen street"),
                                  value: "GBP", onTap: {})
                        STListRow(label: ST.t("小票带位置", "Location on receipts"),
                                  small: ST.t("记的时候顺手存一下，只存在手机里；线上的不存", "Saved when you log, on this phone only; not for online"),
                                  toggle: .constant(true))
                        STListRow(label: ST.t("补记也盖章", "Late entries get stamps"),
                                  small: ST.t("小票上标「补记」，不扣不加", "Marked LATE on the receipt, nothing added or taken"),
                                  toggle: .constant(false))
                    }
                })
            },
            STGallerySection(id: "shops", title: "STListRow acts · grip · off（29 店的管理）") {
                AnyView(Group {
                    shopsList(lift: nil)
                    STSectionHeader(ST.t("关掉的店", "Closed shops"), right: ST.t("1 家", "1 shop"))
                    STList {
                        STListRow(label: ST.t("宠物", "Pets"),
                                  small: ST.t("9 月关的 · 3 张小票还在 · 搜得到", "closed Sep · 3 receipts kept · searchable"),
                                  acts: [STListAct(ST.t("再开", "reopen"), style: .lime)], off: true)
                    }
                })
            },
            STGallerySection(id: "reorder", title: "STListRow lift · STListHole（36 拖着排）") {
                AnyView(shopsList(lift: ST.t("吃饭", "Food")))
            },
            STGallerySection(id: "rules", title: "STListRow cmp · warn（57 规则 · 67 保修柜）") {
                AnyView(Group {
                    STSectionHeader(ST.t("咖啡铺", "Coffee shop"), right: ST.t("3 条", "3")).stMargin(top: 0, bottom: 8)
                    STList {
                        ruleRow(ST.t("星巴克", "Starbucks"), ST.t("掌柜学的 · 08.03 · 用过 41 次", "learned · 08.03 · used 41 times"))
                        ruleRow("Costa", ST.t("掌柜学的 · 09.12 · 用过 6 次", "learned · 09.12 · used 6 times"))
                        ruleRow("Pret", ST.t("你定的 ·「以后 Pret 都记到咖啡铺」· 用过 9 次", "set by you · \"always file Pret under Coffee\" · used 9 times"))
                    }
                    STList {
                        STListRow(label: ST.t("洗衣机 · Bosch", "Washing machine · Bosch"),
                                  small: ST.t("房子铺 · 2025.01.14 买 · £449 · 保到 2027.01.14", "Home shop · bought 2025.01.14 · £449 · until 2027.01.14"),
                                  value: ST.t("还有 51 天", "51 days left"), warn: true, onTap: {})
                        STListRow(label: ST.t("吸尘器 · Dyson", "Vacuum · Dyson"),
                                  small: ST.t("房子铺 · 2025.09.05 买 · £399 · 保到 2027.09.05", "Home shop · bought 2025.09.05 · £399 · until 2027.09.05"),
                                  value: ST.t("还有 9 个月", "9 months left"), onTap: {})
                    }
                    .stMargin(top: 14)
                })
            },
            STGallerySection(id: "search", title: "STSearchBar · STFilters（31 搜索 · 57 搜商家）") {
                AnyView(Group {
                    STSearchBar(text: .constant(ST.t("星巴克", "Starbucks")), placeholder: "", isEditable: false)
                        .stMargin(top: 0)
                    STFilters(items: [
                        .label(ST.t("店", "Shops")), .chip(ST.t("咖啡", "Coffee")), .chip(ST.t("吃饭", "Food")),
                        .chip(ST.t("全部", "All"), id: "shop-all"),
                        .label(ST.t("月", "Month")), .chip(ST.t("11 月", "Nov")), .chip(ST.t("10 月", "Oct")),
                        .chip(ST.t("全部", "All"), id: "month-all"),
                    ], selected: [ST.t("咖啡", "Coffee"), ST.t("11 月", "Nov")])
                    STFilters(items: [
                        .label(ST.t("标记", "Tags")), .chip(ST.t("补记", "LATE")), .chip("AA"), .chip(ST.t("线上", "Online")),
                        .chip(ST.t("退款", "Refund")), .chip(ST.t("税", "Tax")), .chip(ST.t("保", "Warranty")),
                        .label(ST.t("金额", "Amount")), .chip("> £20"),
                    ])
                    STSearchBar(text: .constant(""), placeholder: ST.t("搜商家", "Search places"), isEditable: false)
                        .stMargin(top: 24)
                })
            },
            STGallerySection(id: "drawers", title: "STDrawers（10 / 63 账本）") {
                AnyView(Group {
                    STDrawers(items: [
                        STDrawerItem(ST.t("近 12 个月", "Last 12 months"), small: ST.t("平均 £2,205 · 占比", "avg £2,205 · shares")),
                        STDrawerItem(ST.t("鞋盒 · 报税", "Shoebox · Tax"), small: ST.t("23 张 · £1,842", "23 · £1,842")),
                        STDrawerItem(ST.t("保修柜", "Warranties"), small: ST.t("6 件 · 最近 2 个月", "6 items · next in 2 mo")),
                    ])
                    .padding(.trailing, ST.M.spineWidth)   // 稿里在带竖栏的账本页上：内容宽 402 − 16 − 62 = 324
                })
            },
            STGallerySection(id: "streets", title: "STStreetSwitcher（25 日元街）") {
                AnyView(Group {
                    STStreetSwitcher(items: [
                        STStreetItem(ST.t("£ 英镑街", "£ Pound street"), id: "GBP"),
                        STStreetItem(ST.t("¥ 日元街 · 10.03 起", "¥ Yen · from 10.03"), id: "JPY"),
                    ], selected: "JPY")
                    .padding(.trailing, ST.M.spineWidth)   // 25 屏带竖栏：内容宽 324
                    // 只有一条街：什么都不画
                    STStreetSwitcher(items: [STStreetItem("£", id: "GBP")], selected: "GBP")
                })
            },
            STGallerySection(id: "icongrid", title: "STIconGrid（24 开新店）") {
                AnyView(STIconGrid(names: STIcon.newShopGrid, selected: "gym").stMargin(top: 0))
            },
            STGallerySection(id: "chips", title: "STChips（12 店页 · 常去）") {
                AnyView(STChips(items: [
                    STChip(name: ST.t("Nando’s", "Nando's"), count: 4), STChip(name: "Pret", count: 3),
                    STChip(name: ST.t("楼下面馆", "Noodle bar"), count: 2), STChip(name: "Deliveroo", count: 2),
                    STChip(name: "Wagamama", count: 1),
                ]).stMargin(top: 0))
            },
            STGallerySection(id: "days", title: "STDayGrid（35 改日期 · 62 结账日，弹层里）", bare: true) {
                AnyView(STListsSheetPanel {
                    STDayGrid(selected: 6).stMargin(top: 0)
                    STFilters(items: [
                        .chip(ST.t("1 号 · 自然月", "1st · calendar")), .chip(ST.t("20 号 · 发薪日", "20th · payday")),
                        .chip(ST.t("月底", "Month end")), .chip(ST.t("自己选 ↓", "pick ↓")),
                    ], selected: [ST.t("20 号 · 发薪日", "20th · payday")])
                    .stMargin(top: 24)
                    STDayGrid(selected: 20, endOfMonth: false)
                    STDayGrid(selected: nil, endOfMonth: true)
                })
            },
            STGallerySection(id: "pick", title: "STShopPicker · 弹层里的 STList（33 选店 · 58 换店）", bare: true) {
                AnyView(STListsSheetPanel {
                    STShopPicker(items: [
                        STShopPickItem(.eat, sub: ST.t("12 次 · £388", "12 visits · £388")),
                        STShopPickItem(.daily, sub: ST.t("8 次 · £226", "8 visits · £226")),
                        STShopPickItem(.go, sub: ST.t("15 次 · £88", "15 visits · £88")),
                        STShopPickItem(.buy, sub: ST.t("3 次 · £138 · 额度 £150", "3 visits · £138 · limit £150")),
                        STShopPickItem(.play, sub: ST.t("本月还没来过", "not yet this month")),
                        STShopPickItem(.gym, sub: ST.t("2 次 · £60 · 自己开的", "2 visits · £60 · yours")),
                    ], selected: STShopCat.eat.rawValue, scrollable: false)   // ImageRenderer 渲不出 ScrollView：画廊用照稿裁掉的版本
                    .stMargin(top: 0)
                    STList {
                        STListRow(label: ST.t("以后「Nando’s」都记到这家店", "Always file \"Nando's\" here"),
                                  small: ST.t("成一条规则 · 掌柜下次直接带你去 · 设置 → 掌柜的规则里能改",
                                              "Becomes a rule · the Keeper takes you straight there next time · edit under Settings → Keeper's rules"),
                                  toggle: .constant(true))
                    }
                })
            },
            STGallerySection(id: "datestrip", title: "STDateStrip · STTimePicker · 弹层里的 STFilters（40 改时间）", bare: true) {
                AnyView(STListsSheetPanel {
                    STDateStrip(days: [
                        STDateStripDay(day: "18", weekday: "WED"), STDateStripDay(day: "19", weekday: "THU"),
                        STDateStripDay(day: "20", weekday: "FRI"), STDateStripDay(day: "21", weekday: "SAT"),
                        STDateStripDay(day: "22", weekday: "SUN"), STDateStripDay(day: "23", weekday: "MON"),
                        STDateStripDay(day: "24", weekday: "TUE"),
                    ], selected: "23")
                    .stMargin(top: 0)
                    STTimePicker(hour: 12, minute: 30)
                    STFilters(items: [
                        .label(ST.t("更早", "Earlier")), .chip(ST.t("选个日期", "pick a date")),
                        .label(ST.t("快捷", "Quick")), .chip(ST.t("刚才", "just now")), .chip(ST.t("昨晚", "last night")),
                    ])
                })
            },
            STGallerySection(id: "tagpick", title: "STTagPicker（64 贴纸，弹层里）", bare: true) {
                AnyView(STListsSheetPanel {
                    STTagPicker(items: [
                        STTagPickItem(ST.t("税", "Tax"), sub: ST.t("报税用 · 进鞋盒", "for tax · into the Shoebox"), id: "tax"),
                        STTagPickItem(ST.t("保", "Warranty"), sub: ST.t("有保修 · 进保修柜", "has a warranty · into Warranties"), id: "warranty"),
                        STTagPickItem(ST.t("线上", "Online"), sub: ST.t("不上地图", "off the map"), id: "online"),
                        STTagPickItem("AA", sub: ST.t("拆成欠条 → 钱庄", "split into IOUs → Bank"), id: "aa"),
                        STTagPickItem(ST.t("报销", "CLAIM"), sub: ST.t("垫付的 → 钱庄", "paid for work → Bank"), id: "claim"),
                        STTagPickItem(ST.t("退款", "Refund"), sub: ST.t("绿色 +", "green +"), id: "refund"),
                    ], selected: ["tax"])
                    .stMargin(top: 0)
                })
            },
            STGallerySection(id: "iou", title: "STIOUCard（37 欠条图，弹层里）", bare: true) {
                AnyView(STListsSheetPanel {
                    STIOUCard(who: ST.t("阿明", "Ming"), amount: "£24.00",
                              what: ST.t("Nando’s 晚饭 · 四人平分 · 11.22 · 还了点「还了」，我这边自动收",
                                         "Nando's dinner · split four ways · 11.22 · tap \"paid\" when done and I'll record it"),
                              no: "No.IOU-0012")
                    .stMargin(top: 0)
                })
            },
            STGallerySection(id: "merge", title: "STMergeRow · STMergeArrow（30 合并；招牌是画廊里的替身）") {
                AnyView(STMergeRow {
                    STListsShopSignStandIn(cat: .coffee, small: ST.t("MERGE · 要并进去的", "MERGE · FROM"))
                    STMergeArrow()
                    STListsShopSignStandIn(cat: .eat, small: ST.t("INTO · 并进这家", "INTO · THIS SHOP"))
                    STTag(ST.t("换一家", "change"), style: .ghost)
                }
                .stMargin(top: 0))
            },
        ]
    }

    /// 29 / 36：店的管理那张列表（lift = 被提起来的那家；36 里虚线空位在第 2 行之前）。
    @MainActor private static func shopsList(lift: String?) -> some View {
        let rows: [(String, String)] = [
            (ST.t("咖啡", "Coffee"), ST.t("9 次 · £42 · 额度 £120", "9 visits · £42 · limit £120")),
            (ST.t("日用", "Grocery"), ST.t("8 次 · £226", "8 visits · £226")),
            (ST.t("出行", "Travel"), ST.t("15 次 · £88", "15 visits · £88")),
            (ST.t("吃饭", "Food"), ST.t("12 次 · £388", "12 visits · £388")),
            (ST.t("买买", "Shopping"), ST.t("3 次 · £138 · 额度 £150", "3 visits · £138 · limit £150")),
            (ST.t("玩乐", "Fun"), ST.t("本月还没来过", "not yet this month")),
            (ST.t("健身", "Gym"), ST.t("2 次 · £60 · 自己开的", "2 visits · £60 · yours")),
            (ST.t("房子", "Home"), ST.t("固定账单 · 自动", "fixed bills · auto")),
            (ST.t("订阅", "Subs"), ST.t("固定账单 · 自动", "fixed bills · auto")),
        ]
        let acts = [STListAct(ST.t("改名", "rename")), STListAct(ST.t("合并", "merge")), STListAct(ST.t("关店", "close"))]
        return STList {
            ForEach(rows.indices, id: \.self) { i in
                if lift != nil && i == 1 { STListHole() }
                STListRow(label: rows[i].0, small: rows[i].1, acts: acts, lift: rows[i].0 == lift, grip: true, onTap: {})
            }
            STListRow(label: ST.t("钱庄", "Bank"), small: ST.t("借还 · AA · 报销 · 不能关", "IOUs · splits · claims · can't close"),
                      acts: [STListAct(ST.t("改名", "rename"))], grip: true)
        }
        .stMargin(top: 0)
    }

    /// 57：一条规则（.li.cmp，acts = 换店 / 删，第三列空）。
    @MainActor private static func ruleRow(_ name: String, _ sub: String) -> some View {
        STListRow(label: name, small: sub, acts: [STListAct(ST.t("换店", "move")), STListAct(ST.t("删", "delete"))], cmp: true)
    }
}

/// 画廊里的弹层面板（kit.css `.sheet`：--panel 底、顶上 3px 荧光黄线、padding 10px 16px 34px；
/// 白天 --white 底、黑线）。弹层壳本身是 STBottomSheet（主线），这里只为预览「在弹层里」的配色。
private struct STListsSheetPanel<Content: View>: View {
    let content: Content

    @Environment(\.colorScheme) private var scheme

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let light = scheme == .light
        STFlow { content }
            .padding(.horizontal, 16)
            .padding(.top, 10 + 3)
            .padding(.bottom, 34)
            .frame(width: ST.M.mockupWidth)
            .background(light ? ST.Color.white : ST.Color.panel)
            .overlay(alignment: .top) {
                Rectangle().fill(light ? ST.Color.black : ST.Color.lime).frame(height: 3)
            }
            .environment(\.stInSheet, true)
    }
}

/// 30 屏招牌的替身（kit.css `.shopsign`）：真的 STShopSign 归主线，画廊只为看合并那一排的版式。
private struct STListsShopSignStandIn: View {
    let cat: STShopCat
    let small: String

    @Environment(\.stEnglish) private var en
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let light = scheme == .light
        HStack(spacing: 10) {
            STIcon(cat.icon, size: 19, strokeWidth: 2.4)
                .foregroundStyle(ST.Color.black)
                .frame(width: 32, height: 32)
                .background(ST.Color.lime)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: small)
                    .stType(.mono(9, lh: 1, em: en ? 0.12 : 0.2))
                    .foregroundStyle(light ? ST.Color.hex(0x6A6A70) : ST.Color.hex(0xA9A8A1))
                    .fixedSize()
                Text(verbatim: cat.name(english: en))
                    .stType(.sans(.black, en ? 15 : 18, lh: 1, em: en ? 0.06 : 0.12))
                    .foregroundStyle(light ? ST.Color.black : ST.Color.lime)
                    .fixedSize()
            }
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 15))
        .background(light ? ST.Color.pureWhite : ST.Color.black)
        .stBorder(3, light ? ST.Color.black : ST.Color.lime)
    }
}

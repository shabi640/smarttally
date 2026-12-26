//
//  STGallery+Main.swift
//  v7 设计层 · 画廊：主线那组（黑块、街、小票、进店、弹层、覆盖层）的示例 —— 数据照 screens.html 抄
//

import SwiftUI

extension STComponentGallery {
    // 稿图 01 / 02 的街（screens.html SHOPS + DECO）
    @MainActor static func streetShops(plan: Bool = false, after: Bool = false) -> [STShopFrontModel] {
        let e = ST.isEnglish
        return [
            STShopFrontModel(.coffee, amount: after ? "£74" : "£42", times: e ? (after ? "10 visits" : "9 visits") : (after ? "10 次" : "9 次"),
                             state: .lit, neon: true, left: plan ? (e ? (after ? "£46 left" : "£78 left") : (after ? "剩 £46" : "剩 £78")) : nil),
            STShopFrontModel(.daily, amount: "£226", times: e ? "8 visits" : "8 次", state: .lit),
            STShopFrontModel(.go, amount: "£88", times: e ? "15 visits" : "15 次", state: .lit),
            STShopFrontModel(.eat, amount: "£388", times: e ? "12 visits" : "12 次"),
            STShopFrontModel(.buy, amount: "£138", times: e ? "3 visits" : "3 次", state: plan ? .low : .normal, left: plan ? (e ? "£12 left" : "剩 £12") : nil),
            STShopFrontModel(.play, amount: "£0", times: e ? "not yet" : "还没来过", state: .dim),
            STShopFrontModel(.gym, amount: "£60", times: e ? "2 visits · yours" : "2 次 · 自己开的"),
            STShopFrontModel(.home, amount: "1,200", times: e ? "6th · auto" : "6 号 · 自动", state: .fixed, flag: e ? "FIXED" : "固定"),
            STShopFrontModel(.sub, amount: "£16", times: "Netflix", state: .fixed, flag: e ? "FIXED" : "固定"),
            STShopFrontModel(.bank, amount: "£2,150", times: e ? "Vault · income £3,404" : "金库 · 进账 £3,404",
                             flag: e ? "INCOME · IOUs · VAULT" : "进账 · 借还 · 金库", left: e ? "owed £286" : "欠我 £286"),
        ]
    }

    @MainActor static func streetDeco(after: Bool = false) -> STStreetDecorations {
        let e = ST.isEnglish
        return STStreetDecorations(lamps: [1, 4], lampStyle: .gas, bench: true, benchAt: 2, post: true, postAt: 3,
                                   sky: .init(lit: 2, of: 4, label: e ? "Nov · Lights 2 / 4" : "11 月 · 灯串 2 / 4"),
                                   plaque: e ? ["SINCE 08.01 · 116 days", "\(after ? "1,323" : "1,318") receipts · 86 seals", "Items 11 / 32"]
                                             : ["SINCE 08.01 · 116 天", "\(after ? "1,323" : "1,318") 张 · 86 封", "东西 11 / 32"],
                                   window: "plant")
    }

    @MainActor static var todayRows: [STReceiptRowModel] {
        let e = ST.isEnglish
        return [
            STReceiptRowModel(tm: "08:12", n: e ? "Starbucks" : "星巴克", s: e ? "Coffee · morning latte" : "咖啡 · 早上的拿铁", amount: "4.60"),
            STReceiptRowModel(tm: "12:40", n: "Tesco", s: e ? "Grocery · milk and fruit" : "日用 · 牛奶和水果", amount: "38.20"),
            STReceiptRowModel(tm: "13:30", n: "TfL", s: e ? "Travel · Tube" : "出行 · 地铁", amount: "6.70"),
        ]
    }

    @MainActor static var stops: [STMapPoint] {
        let e = ST.isEnglish
        return [
            STMapPoint(x: 58, y: 38, label: e ? "08:12 Starbucks · Soho" : "08:12 星巴克 · Soho"),
            STMapPoint(x: 124, y: 110, label: "12:40 Tesco"),
            STMapPoint(x: 214, y: 50, label: e ? "13:30 Oxford Circus" : "13:30 Oxford Circus 站"),
            STMapPoint(x: 302, y: 136, label: e ? "14:03 Starbucks · Holborn" : "14:03 星巴克 · Holborn", side: .left),
        ]
    }

    @MainActor static var main: [STGallerySection] {
        let e = ST.isEnglish
        return [
            STGallerySection(id: "today", title: "STTodayBlock · STPowerBar", spine: true, top: 0) {
                AnyView(Group {
                    STChannelHeader(no: "01", title: e ? "Street" : "街区", sub: e ? "11.24 TUE · Day 24" : "11.24 TUE · 第 24 天") {
                        STStampCounter(n: "1,318", bars: 8)
                    }
                    STTodayBlock(big: "£49.50", n: e ? "3 receipts" : "3 张小票", stampsLine: e ? "3 stamps" : "3 个章", stamps: 3,
                                 capL: STStripPart(e ? "This month £2,098 · +£86 vs last month" : "本月 £2,098 · 比上月同期 +£86"),
                                 capR: STStripPart(e ? "Closed 21 / 23 days" : "收摊 21 / 23 天")) {
                        STTag(e ? "OPEN" : "营业中", style: .lime)
                    }
                    STPowerBar(left: "£318", of: "1,200", days: 6, perDay: "£53", pace: e ? "STEADY" : "节奏稳", on: 5)
                })
            },
            STGallerySection(id: "night", title: "STTodayBlock（晚上）· 电力两种状态", spine: true) {
                AnyView(Group {
                    STTodayBlock(big: "£81.50", n: e ? "4 receipts" : "4 张小票", stampsLine: e ? "5 stamps" : "5 个章", stamps: 5,
                                 capL: STStripPart(e ? "This month £2,130 · +£118 vs last month" : "本月 £2,130 · 比上月同期 +£118"),
                                 capR: STStripPart(e ? "Closed 22 / 23 days" : "收摊 22 / 23 天"),
                                 button: e ? "Close up · print day close" : "收摊 · 打日结单", buttonIcon: "moon") {
                        STTag(e ? "NOT CLOSED" : "还没收摊", style: .orange)
                    }
                    STPowerBar(left: "£42", of: "1,200", days: 6, perDay: "£7", pace: e ? "TIGHT" : "快见底", on: 1, state: .low)
                    STPowerBar(on: 0, pace: e ? "RAN OUT" : "见底了", state: .out,
                               capL: STStripPart(e ? "£0 left / 1,200" : "剩 £0 / 1,200", bold: ["£0"]),
                               capR: STStripPart(e ? "6 days to go" : "还有 6 天"))
                })
            },
            STGallerySection(id: "blk", title: "STBlackBlock", spine: true) {
                AnyView(Group {
                    STBlackBlock(k: e ? "SHOP · THIS MONTH · LIMIT SET" : "SHOP · 本月 · 定了额度", big: "£73.80",
                                 side: e ? "10 visits\navg £7.4" : "10 次\n平均一次 £7.4",
                                 capL: STStripPart(e ? "Limit £120 · £46.20 left · 6 days" : "额度 £120 · 剩 £46.20 · 还有 6 天"),
                                 capR: STStripPart(e ? "Same time last month £68" : "上月同期 £68")) {
                        STTag(e ? "£46.20 LEFT" : "剩 £46.20", style: .lime)
                    } body: {
                        STSegments(on: 8)
                    }
                    STBlackBlock(k: e ? "IOUs" : "IOU · 欠条", big: "£286", side: e ? "owed to me\n4 IOUs" : "别人欠我\n4 张欠条",
                                 capL: STStripPart(e ? "I owe £300 · 1" : "我欠别人 £300 · 1 张"),
                                 capR: STStripPart(e ? "Back this month £24 · paid £200" : "本月收回 £24 · 还了 £200")) {
                        STTag(e ? "NOT SPENDING · NOT POWER" : "不算花掉 · 不算电力", style: .ghost)
                    }
                })
            },
            STGallerySection(id: "street", title: "STStreetRow（01 看看派）", spine: true) {
                AnyView(Group {
                    STStreetRow(shops: streetShops(), decorations: streetDeco(), scrollable: false)
                    STPaperNote(small: e ? "11.23 · YESTERDAY NOT CLOSED" : "11.23 · 昨天没收摊",
                                text: STStripPart(e ? "3 receipts £48.50 are all here, just close it up; a late close still earns a seal."
                                                    : "3 张小票 £48.50 都在，补一下就行，补的也算一个封。",
                                                  bold: e ? ["£48.50", "a late close still earns a seal"] : ["£48.50", "补的也算一个封"]),
                                button: e ? "Close up 11.23" : "收摊 11.23", buttonIcon: "seal")
                })
            },
            STGallerySection(id: "street-plan", title: "STStreetRow（02 规划派：额度那行）", spine: true) {
                AnyView(STStreetRow(shops: streetShops(plan: true), decorations: streetDeco(), scrollable: false))
            },
            STGallerySection(id: "shopfronts", title: "STShopFront 六种状态") {
                AnyView(VStack(alignment: .leading, spacing: 34) {
                    HStack(alignment: .bottom, spacing: 9) {
                        STShopFront(model: STShopFrontModel(.eat, amount: "£388", times: e ? "12 visits" : "12 次", window: "plant"))
                        STShopFront(model: STShopFrontModel(.buy, amount: "£138", times: e ? "3 visits" : "3 次", state: .low, left: e ? "£12 left" : "剩 £12"))
                        STShopFront(model: STShopFrontModel(.play, amount: "£0", times: e ? "not yet" : "还没来过", state: .dim))
                        STShopFront(model: STShopFrontModel(.coffee, amount: "£120", times: e ? "19 visits" : "19 次", state: .out, left: e ? "£0 left" : "剩 £0"))
                    }
                    HStack(alignment: .bottom, spacing: 9) {
                        STShopFront(model: STShopFrontModel(.home, amount: "1,200", times: e ? "electricity · due today" : "电费 · 今天到日子", timesShort: e ? "due today" : "今天到日子", state: .fixed,
                                                            flag: e ? "DUE TODAY" : "到日子了", flagStyle: .orange))
                        STShopFront(model: STShopFrontModel(.sub, amount: "£16", times: "Netflix", state: .fixed, flag: e ? "FIXED" : "固定"))
                        STShopFront(model: STShopFrontModel(.go, amount: "£88", times: e ? "15 visits" : "15 次", state: .lit, window: "plant"))
                        STShopFront(model: STShopFrontModel(.bank, amount: "£2,150", times: e ? "Vault" : "金库", left: e ? "owed £286" : "欠我 £286"))
                    }
                }.padding(.top, 30))
            },
            STGallerySection(id: "streetbits", title: "STLamp 五种 · STSkyLights · 邮筒 · 长椅 · 牌子") {
                AnyView(Group {
                    STSkyLights(lit: 2, of: 4, label: e ? "Nov · Lights 2 / 4" : "11 月 · 灯串 2 / 4").stDefaultMargin(top: 10, bottom: 36)
                    HStack(alignment: .bottom, spacing: 18) {
                        ForEach(STLamp.Style.allCases, id: \.self) { st in STLamp(lit: true, style: st) }
                        ForEach([STLamp.Style.classic, .gas], id: \.self) { st in STLamp(lit: false, style: st) }
                        STBench(); STPostbox()
                    }
                    .padding(.top, 20)
                    STCurb()
                    STPlaque(parts: e ? ["SINCE 11.01 · Day 1", "0 receipts · 0 seals", "Items 0 / 32"] : ["SINCE 11.01 · 第 1 天", "0 张 · 0 封", "东西 0 / 32"])
                })
            },
            STGallerySection(id: "receipt", title: "STReceipt（今天 / 昨天）", spine: true) {
                AnyView(Group {
                    STSectionHeader(e ? "Today's receipts" : "今天的小票", right: e ? "3 · route ›" : "3 张 · 路线 ›")
                    STReceipt(head: e ? "RECEIPT · 11.24" : "RECEIPT · 11.24", headR: "No.0411", rows: todayRows, total: ("TOTAL", "£49.50"))
                    STSectionHeader(e ? "Yesterday" : "昨天", right: e ? "3 · closed" : "3 张 · 已收摊")
                    STReceipt(head: "RECEIPT · 11.23", headR: "No.0409", rows: [
                        STReceiptRowModel(tm: "12:30", n: e ? "Nando's" : "Nando’s", s: e ? "Food · with colleagues" : "吃饭 · 和同事", amount: "24.50", tag: e ? "LATE" : "补记"),
                        STReceiptRowModel(tm: "20:15", n: "Amazon", s: e ? "Shopping · big one" : "买买 · 大额", amount: "59.00", kind: .big),
                        STReceiptRowModel(tm: "21:02", n: "Zara", s: e ? "Shopping · refund" : "买买 · 退款回来", amount: "35.00", kind: .income),
                    ], total: ("TOTAL", "£48.50"), stamp: e ? "SEALED" : "已 封", stampLime: true)
                })
            },
            STGallerySection(id: "receipt14", title: "STReceipt（14 一张小票：顶上小地图、PAID + 章）") {
                AnyView(STReceipt(head: "RECEIPT · 11.23", headR: "NO.0409",
                                  rows: [STReceiptRowModel(tm: "12:30", n: e ? "Nando's" : "Nando’s", s: e ? "Food shop · with colleagues" : "吃饭铺 · 和同事", amount: "24.50", tag: e ? "LATE" : "补记")],
                                  total: ("PAID", "£24.50"), stamp: e ? "LOGGED" : "已 记",
                                  meta: [(e ? "GBP · card · in person" : "GBP · 卡 · 线下", e ? "12th visit to Food this month" : "本月第 12 次来吃饭铺")]) {
                    STMapWrap(inReceipt: true) { STMapBox(points: [STMapPoint(x: 150, y: 44, label: "Nando’s · Soho")], mini: true, h: 64) }
                })
            },
            STGallerySection(id: "dayclose", title: "STReceipt（04 日结单 rc.long）") {
                AnyView(STReceipt(head: "DAILY CLOSE · 11.24 TUE", headR: "No.D-0324",
                                  lines: e ? [("Receipts", "4 · £81.50"), ("Walked", "3.1 km · 4 stops in person · 0 online"), ("Went to", "Coffee · Grocery · Travel"),
                                              ("With a note", "2 · +2 stamps"), ("Late", "0"), ("Biggest", "Tesco £38.20"), ("Power", "£286 left · 6 days · steady")]
                                           : [("小票", "4 张 · £81.50"), ("走了", "3.1 km · 线下 4 站 · 线上 0 张"), ("去了", "咖啡 · 日用 · 出行"),
                                              ("写了一句的", "2 张 · 多盖 2 个章"), ("补记的", "0 张"), ("最大一张", "Tesco £38.20"), ("电力", "剩 £286 · 还有 6 天 · 节奏稳")],
                                  total: ("SEALED", "£81.50"), stamp: e ? "SEALED" : "已 封", stampLime: true,
                                  meta: [(e ? "8 days in a row · 22 seals this month" : "连续收摊 8 天 · 本月 22 封", e ? "See you at 22:00" : "明天 22:00 再来")], long: true) {
                    STMapWrap(inReceipt: true) { STMapBox(points: stops, mini: true, h: 86) }
                })
            },
            STGallerySection(id: "map", title: "STMapBox（26 路线）") {
                AnyView(STMapWrap { STMapBox(points: stops) })
            },
            STGallerySection(id: "keeper", title: "STKeeperBubble · STPaperNote（列表）", spine: true) {
                AnyView(Group {
                    STKeeperBubble(e ? "This is your street. Tap a sign to enter a shop, or just tell me \"Starbucks 32\"."
                                     : "这是你的街。点一块招牌进店，或者跟我说一句「星巴克 32」。记一张小票，那家店的灯就亮；晚上收摊，整条街都亮。", paper: true)
                    STKeeperBubble(e ? "12th visit this month, £388 in all, £402 same time last month."
                                     : "这家店本月第 12 次，一共 £388，上月同期 £402。昨天的账今天补，一样盖章。",
                                   bold: e ? ["12th", "£388"] : ["12", "£388"])
                    STPaperNote(small: e ? "HOW · HOW IT WORKS" : "HOW · 怎么玩",
                                items: e ? ["One receipt = one stamp; a note adds one", "Close up at night = one seal"]
                                         : ["记一张小票 = 盖一个章；写一句再加一个", "晚上收摊 = 一个封，没花钱也收摊"])
                })
            },
            STGallerySection(id: "ask", title: "STQuestionCard · STAnswerBlock · STKeeperChips（15）", spine: true) {
                AnyView(Group {
                    STQuestionCard(small: e ? "YOU · 14:06" : "YOU · 14:06", text: e ? "How much coffee this month" : "这个月咖啡喝了多少")
                    STAnswerBlock(k: e ? "COFFEE · NOV TO DATE" : "COFFEE · 11 月到今天", big: "£73.80",
                                  text: STStripPart(e ? "10 receipts, 7 at Starbucks. £6 more than this time last month." : "10 张小票，星巴克 7 张。比上月同期多 £6 —— 下午那杯是最近才有的。这家店额度 £120 还剩 £46.20。",
                                                    bold: e ? ["10 receipts"] : ["10 张小票"]))
                    STKeeperChips(e ? ["Last month?", "Power left?", "Limit to £150"] : ["上个月呢", "电力还剩多少", "额度改成 £150"], limeLast: true)
                })
            },
            STGallerySection(id: "shopin", title: "STShopSign · STAmountBox · STField · STNumPad（06）") {
                AnyView(Group {
                    HStack {
                        STShopSign(category: .eat, small: e ? "SHOP · ENTER" : "SHOP · 进店")
                        Spacer()
                        STSquareButton(icon: "x")
                    }
                    STAmountBox(currency: "£ GBP", amount: nil)
                    STFields {
                        STField(k: "SHOP", v: nil, placeholder: e ? "Which shop" : "哪家店")
                        STField(k: "TIME", v: e ? "Today 14:03" : "今天 14:03")
                        STField(k: "NOTE", v: e ? "Starbucks" : "星巴克", tag: e ? "KEEPER" : "掌柜填的")
                    }
                    STNumPad()
                })
            },
            STGallerySection(id: "shoppage", title: "STShopPayPage（07 掌柜带路）", bare: true) {
                AnyView(STShopPayPage(icon: "cup", name: e ? "Coffee" : "咖啡",
                                      keeperText: STStripPart(e ? "\"Starbucks 32\" — filled in. Pay and I'll print the receipt." : "「星巴克 32」—— 帮你填好了：咖啡铺，£32。付完我给你打小票。",
                                                              bold: ["£32"]),
                                      currency: "£ GBP", amount: "32.00", go: e ? "Pay £32.00 → Coffee" : "付款 £32.00 → 咖啡") {
                    STField(k: "SHOP", v: "Starbucks", tag: e ? "KEEPER" : "掌柜填的")
                    STField(k: "TIME", v: e ? "Today 14:03" : "今天 14:03")
                    STField(k: "NOTE", v: e ? "afternoon with colleagues" : "下午和同事", tag: e ? "KEEPER" : "掌柜填的")
                }
                .frame(width: 402, height: 874))
            },
            STGallerySection(id: "sheet", title: "STBottomSheet + STSheetHost（32 改名）", bare: true) {
                AnyView(ZStack(alignment: .bottom) {
                    ST.Color.page
                    STSheetHost(isPresented: .constant(true)) {
                        STBottomSheet(title: e ? "Rename · Coffee shop" : "改名 · 咖啡铺", sub: e ? "Signs, receipts and history all follow" : "招牌、小票、回执都跟着改",
                                      foot: e ? "Renaming earns no stamp and costs none" : "改名不加章也不扣章") {
                            STFields {
                                STField(k: e ? "NAME" : "NAME", v: e ? "Coffee & tea" : "咖啡茶", cursor: true)
                            }
                        } buttons: {
                            STButton(e ? "Cancel" : "取消", style: .paper, small: true, expand: true)
                            STButton(e ? "Done" : "改好", icon: "check", style: .lime, small: true, expand: true)
                        }
                    }
                }
                .frame(width: 402, height: 520))
            },
            STGallerySection(id: "dayclosed", title: "STPrintedOverlay（04 收摊 · 日结单打出来）", bare: true) {
                AnyView(STPrintedOverlay(lead: (e ? "CLOSED" : "CLOSED · 收摊", e ? "The street lights up" : "街上的灯亮了"),
                                         gain: e ? "+1 seal" : "+1 封", gain2: e ? "5 stamps today" : "今天 5 章") {
                    STReceipt(head: "DAILY CLOSE · 11.24 TUE", headR: "No.D-0324",
                              lines: e ? [("Receipts", "4 · £81.50"), ("Walked", "3.1 km · 4 stops in person · 0 online"), ("Went to", "Coffee · Grocery · Travel"),
                                          ("With a note", "2 · +2 stamps"), ("Late", "0"), ("Biggest", "Tesco £38.20"), ("Power", "£286 left · 6 days · steady")]
                                       : [("小票", "4 张 · £81.50"), ("走了", "3.1 km · 线下 4 站 · 线上 0 张"), ("去了", "咖啡 · 日用 · 出行"),
                                          ("写了一句的", "2 张 · 多盖 2 个章"), ("补记的", "0 张"), ("最大一张", "Tesco £38.20"), ("电力", "剩 £286 · 还有 6 天 · 节奏稳")],
                              total: ("SEALED", "£81.50"), stamp: e ? "SEALED" : "已 封", stampLime: true,
                              meta: [(e ? "8 days in a row · 22 seals this month" : "连续收摊 8 天 · 本月 22 封", e ? "See you at 22:00" : "明天 22:00 再来")], long: true) {
                        STMapWrap(inReceipt: true) { STMapBox(points: stops, mini: true, h: 86) }
                    }
                } buttons: {
                    STButton(e ? "See the street" : "看看街区", icon: "store", style: .paper, small: true, expand: true)
                    STButton(e ? "OK" : "好", style: .lime, small: true, expand: true)
                }
                .frame(width: 402, height: 874))
            },
            STGallerySection(id: "printed", title: "STPrintedOverlay（08 打小票）", bare: true) {
                AnyView(STPrintedOverlay(gain: e ? "+1 stamp" : "+1 章") {
                    STReceipt(head: "RECEIPT · 11.24", headR: "No.0412",
                              rows: [STReceiptRowModel(tm: "14:03", n: e ? "Starbucks" : "星巴克", s: e ? "Coffee · afternoon with colleagues" : "咖啡 · 下午和同事", amount: "32.00")],
                              total: ("PAID", "£32.00"), stamp: e ? "LOGGED" : "已 记",
                              meta: [(e ? "Coffee this month £73.80 · 10" : "咖啡铺本月 £73.80 · 10 次", e ? "4th today · £81.50" : "今天第 4 张 · £81.50"),
                                     (e ? "Limit £120 · £46.20 left" : "这家店额度 £120 · 剩 £46.20", e ? "Power £286 left" : "本月电力 剩 £286"),
                                     (e ? "Add a note +1 stamp" : "写一句再 +1 章", "")])
                } buttons: {
                    STButton(e ? "Undo" : "撤销", icon: "undo", style: .paper, small: true, expand: true)
                    STButton(e ? "OK" : "好", style: .lime, small: true, expand: true)
                }
                .frame(width: 402, height: 874))
            },
        ]
    }
}

//
//  MockupScreensDuo.swift
//  finance · v7 iPhone Duo 适配 · 单元 D7a：稿图 147–165、175–184、226–236 的夹具屏（41 屏；`166-duo-ia` 是宽板、不是屏、不注册）
//
//  是什么：`-v7Screen <id>` / `paylog://mock/<id>` 在 Duo 上摆这 41 屏要跑的 prepare。每屏 =「掌柜那半」（左格 / 下格那一边：会话流里放什么）
//  +「App 那半」（右格 / 上格那一边：街区 / 账本 / 掌柜带去的页 / 弹层 / 覆盖层 / 订阅页 / 引导）。两半都**优先直接调现有手机屏的 prepare**
//  （按 id 查注册表、不复制别人的代码）；表里写了「不用那屏的 prepare、直接压」的（158、160、180、181、182）照表直接压路由。
//
//  和契约的关系（`docs/v7/duo/CONTRACT.md` §9）：prepare 在**单格排法下跑**，跑完再换回进来时的排法：
//      let target = router.arrangement          // 壳此刻的排法（Duo 内屏横 / 竖 = .dual；外屏 / 分屏 = .single）
//      router.setArrangement(.single)           // 手机屏的 prepare 一个都不用改
//      … 掌柜那半 … App 那半 … 掌柜条里的字 …
//      router.setArrangement(target)            // 走 §3.3「一格 → 两格」的换算：掌柜栈有页 ⇒ 掌柜层显示着；在别的频道 ⇒ 掌柜栈清空
//      179 要的 `requestKeeperFocus()` 只在 target == .dual 时、放在这一句之后；
//      231 / 232 要的 `showKeeperChat()`（引导里把掌柜对话请到左格 / 下格看答案）也一样：只在 target == .dual 时、放在这一句之后（一格时它会 `go(.keeper)`，所以不能放进 body）
//  壳 D4 接好之前 Duo 上没人设两格，`target` 恒为 `.single`，跑出来是外屏那一格的样子 —— 这是预期的，不是毛病。
//  频道一律显式设，不指望掌柜那半顺手切：单测里不在夹具模式，74 的 `World.story` 之类一进来就 return、什么都不切。
//  掌柜条里打的字（`router.keeperText`）在频道都切完之后才设。
//
//  数据（⚠️ 只在夹具模式 `-v7Fixture mockup` 下真写；单测里不在夹具模式，下面标「夹具」的写不进去，靠读代码保证不重复）：
//  · 74 写一张 14:03 的「星巴克 32」（`ReceiptWriter.pay`）+ 章 + 回执 + 学一条「星巴克 → 咖啡」的规则；电力还没设就设上（同 02 屏）。
//    ⇒ 凡是掌柜那半是 74 的屏（156 158 161 180 184），App 那半**一律不能再调**会 `seedAfterKeeperEntry` 的 08 / 15-ask / 52-log
//    （那会再写一张 14:03 的星巴克 32）。158 要打出来的就是 74 付掉的那一张，从库里按「14:03 · £32」找回它的 id（找不到见 `paidReceiptID`）。
//  · 02 = 电力 £1,200（`seedPowerPlan`，同一行删了再插、重复调不会多）+ 收 11.23（`closeIfOpen`，收过就不再收）。
//  · 08 / 15-ask = `seedAfterKeeperEntry`（库里已有那一行就不写；它自己写一张 14:03 的星巴克 32）。
//  · 60 / 10-ledger = `seedPowerPlan`（同上）。07 / 14 / 73 / 86 / 90 不写库（07 只拨钟到 14:03；73 / 86 / 90 只动会话流）。
//  · 53 / 56 / 99 把订阅的假实现换到「没订过」（全局状态，不是库）；53 / 54 / 55 / 56 在夹具模式下还把设置里「走完过引导」清掉。
//  · 54 / 55 / 56 在夹具模式下清库重种成「第一天」（55 / 56 再记一张 4.60 的星巴克）：这三屏只有 App 那半、各只调一次，不会重复。
//  · 226–236（第 24–29 件，1.1 折叠屏第 ③ 轮）：226 在 55 的基础上夹具模式下真收一天（`StreetActions.closeDay`，同 U1 的 04；只在夹具模式、不调 `next()`，底下停在第 3 步）；
//    227 开 `.power` 弹层（不写库）；228 / 229 / 235 要带 `-v7U11Sheet currency | replace | failed`（`OnboardingStartPage.openDebugSheet`，调试构建）；
//    229 的两个数是夹具库里的张数（`replace` 取手机上现有张数），不是稿图的 1,318 → 1,315 / 10 家；230b 靠 `scrollPageToEnd()`（UIKit 那一层、只在夹具模式下）页面出来后滚到底；
//    231 / 232 在 54 之上放一句「收摊提醒开着吗」+ 掌柜答句（U6 15-ask 现成的那两句，不写库）；233 / 234 掌柜那半是 222、要带 `-v7ForceDegraded 1`（空内存库 + 降级）；236 同 230、姿态是分屏。
//  会话流 `KeeperChat.shared` 是全局的一份：154 用 90 先清空；其余屏是启动后第一件事，库和会话流都是空的。
//
//  还没接的（照 `docs/v7/duo/UNITS.md`）：
//  · **等 D3b / D4（设计层改旧件 + 壳）**：两格 / 一格的真实版式；152 / 159 页眉的方钮搬到条上（D3b 让组件改发 `STRailTool`、D4 的 `STDuoPageChrome` 画在条上）；
//    179 的 `keeperFocusRequest`（键盘真弹起来要壳接它，实拍还要在 Device Hub 里断开硬件键盘 —— D7b）；
//    `-v7DuoWaitFamily` 一类「等族定了再跑 prepare」的启动参数（脚本端 `duo-shoot-all.sh` 顶上 `WAIT_FAMILY_ARGS`，名字以 D4 为准）。
//  · **等 D5（页面）**：149 / 157 进店页的 compact 档、150 / 158 出票在格里滚。
//  · **等 D6（订阅页与引导）**：153 / 164 订阅页的外屏收紧与两格撑满；175–178 引导的两格摆法；176 手机 54 压的两个气泡在 Duo 稿图里是左格里的两句话、
//    不是覆盖层 —— 这里先 `hideOverlay()`，运行时 `OnboardingFlow.syncCoach` 会不会再把气泡补出来要 D6 接着看。
//
//  每屏的 id 写成字面量（`compare.py` 的 `parse_registry` 只认 `MockupScreen(id: "字面量")` 与 `static let ids = [ … ]`，认不到会被标「未接线」）。
//  `screens` 数组的顺序 = 稿图 `design/v7-street/mockups/screens.html` 里这 41 屏出现的顺序（147 148 154 149 …，不是编号顺序）；单测钉着。
//

import Foundation
import SwiftData
import UIKit

// MARK: - 拍的时候摆哪种姿态

/// 拍这一屏时要把 Duo 摆成哪种样子；rawValue 就是 `scripts/v7/duo/duo-shot.sh` 的姿态参数。
/// 不是 D1 的 `STPosture`（那是壳判样子用的）：这个只给夹具和实拍脚本看，规则见 `init?(screenID:)`。
enum MockupDuoPose: String, CaseIterable, Sendable {
    /// 合上 · 外屏（一格带竖条）。
    case out
    /// 打开平放 · 内屏横着用（左右两格）。
    case inLand = "in-land"
    /// 打开 · 设备横着 · 内屏竖着用（上下两格）。
    case inPort = "in-port"
    /// 半开（折痕 active，样子仍是左右两格）。
    case half
    /// 分屏 · 我们在左半边（一格带竖条，竖条在左；要多窗口变体构建；163、236）。
    case splitLeft = "split-left"

    /// 从屏号定姿态（出处：`docs/v7/duo/D7a-NOTES.md` ②；`docs/v7/duo/UNITS.md` D7a 一行「按屏号里的 out / in / inp / split 摆姿态」；脚本 `duo-shoot-all.sh`、`duo-report.py`、`scripts/v7/shots/matrix.py` 用同一条规则）：
    /// `-duo-out-` → out；`-duo-inp-` → in-port；`-duo-in-fold` → half；`-duo-in-split` / `-duo-split-` → split-left（236 的屏号是 `-duo-split-`）；其余 `-duo-in-` → in-land。
    /// 不带 `-duo-` 的屏号（手机屏）= nil。
    init?(screenID id: String) {
        guard id.contains("-duo-") else { return nil }
        if id.contains("-duo-out-") { self = .out }
        else if id.contains("-duo-inp-") { self = .inPort }
        else if id.contains("-duo-in-fold") { self = .half }
        else if id.contains("-duo-in-split") || id.contains("-duo-split-") { self = .splitLeft }
        else if id.contains("-duo-in-") { self = .inLand }
        else { return nil }
    }

    /// 壳在这个姿态下给路由的排法：外屏 / 分屏 = 一格，其余 = 两格（横着左右、竖着上下，路由不分）。
    var arrangement: STArrangement {
        switch self {
        case .out, .splitLeft: return .single
        case .inLand, .inPort, .half: return .dual
        }
    }

    /// 两格是不是上下排（内屏竖着）。
    var isStacked: Bool { self == .inPort }
}

// MARK: - 41 屏

enum MockupScreensDuo {

    static let screens: [MockupScreen] = [
        // 147 外屏 · 街区。掌柜那半 —；App 那半 02-plan（走它自己的 go(.street)）。
        MockupScreen(id: "147-duo-out-street") { router, context in
            run(router) {
                phone("02-plan", router, context)
            }
        },
        // 148 外屏 · 掌柜。掌柜那半 73-chat-draft；没有 App 那半 ⇒ 跑完显式回掌柜频道。
        MockupScreen(id: "148-duo-out-keeper") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                router.go(.keeper)
            }
        },
        // 154 内屏 · 刚打开。掌柜那半 90-chat-empty（清会话流）；App 那半 02-plan。
        MockupScreen(id: "154-duo-in-street") { router, context in
            run(router) {
                phone("90-chat-empty", router, context)
                phone("02-plan", router, context)
            }
        },
        // 149 外屏 · 进店付款。掌柜那半 73；App 那半 07-shop-ai，压在**掌柜栈**上（稿图 ✕ 回 148）：先回掌柜频道、清栈，07 的 push 才落进去。
        MockupScreen(id: "149-duo-out-shop-in") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                carry(router)
                phone("07-shop-ai", router, context)
            }
        },
        // 150 外屏 · 打小票。掌柜那半 —；App 那半 08-receipt（它不会自己回街区，先 go(.street)）。数据：08 写星巴克 32 一张（没有 74，不重复）。
        MockupScreen(id: "150-duo-out-receipt") { router, context in
            run(router) {
                street(router)
                phone("08-receipt", router, context)
            }
        },
        // 151 外屏 · 弹层（改金额）。掌柜那半 —；App 那半 60-amount，压在街区栈上（先 go(.street)）。
        MockupScreen(id: "151-duo-out-sheet") { router, context in
            run(router) {
                street(router)
                phone("60-amount", router, context)
            }
        },
        // 152 外屏 · 一张小票。掌柜那半 —；App 那半 14-entry，压在街区栈上（先 go(.street)）。
        MockupScreen(id: "152-duo-out-entry") { router, context in
            run(router) {
                street(router)
                phone("14-entry", router, context)
            }
        },
        // 155 内屏 · 说一句。掌柜那半 73-chat-draft；App 那半 02-plan。
        MockupScreen(id: "155-duo-in-draft") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                phone("02-plan", router, context)
            }
        },
        // 156 内屏 · 付完。掌柜那半 74-chat-paid（写 14:03 的星巴克 32，夹具）；App 那半 02-plan（只设电力、收 11.23，不再写那一笔）⇒ 咖啡铺多了 74 付的那一笔。
        MockupScreen(id: "156-duo-in-paid") { router, context in
            run(router) {
                phone("74-chat-paid", router, context)
                phone("02-plan", router, context)
            }
        },
        // 157 内屏 · 改一下 / 点招牌。掌柜那半 73；App 那半 07-shop-ai，压在**掌柜栈**上（草稿卡「改一下」带去的；✕ 回 155）⇒ 两格时掌柜层显示着。
        MockupScreen(id: "157-duo-in-shop-in") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                carry(router)
                phone("07-shop-ai", router, context)
            }
        },
        // 158 内屏 · 打小票。掌柜那半 74（写 14:03 的星巴克 32，夹具）；App 那半**不**调 08 的 prepare（它再 `seedAfterKeeperEntry` 就多一张），
        // 直接打出 74 付掉的那一张（`paidReceiptID` 从库里找）。
        MockupScreen(id: "158-duo-in-receipt") { router, context in
            run(router) {
                phone("74-chat-paid", router, context)
                street(router)
                router.show(.printed(receiptID: paidReceiptID(context)))
            }
        },
        // 159 内屏 · 问一个数。掌柜那半 15-ask（写 afterStarbucks、设电力，夹具；起一个异步任务让规则层答第一句）；App 那半 10-ledger（再设一次电力，同一行）。
        MockupScreen(id: "159-duo-in-ledger") { router, context in
            run(router) {
                phone("15-ask", router, context)
                phone("10-ledger", router, context)
            }
        },
        // 160 内屏 · 掌柜带你去。掌柜那半 86-chat-help；App 那半**只压 .bills 一页**到掌柜栈（不用 27-bills 的 prepare：它压 设置 → 账单 两页；稿图返回钮回 154）。
        MockupScreen(id: "160-duo-in-go") { router, context in
            run(router) {
                phone("86-chat-help", router, context)
                carry(router)
                router.push(.bills)
            }
        },
        // 161 内屏 · 弹层（改金额）。掌柜那半 74（夹具）；App 那半 60-amount，压在街区栈上（先 go(.street)）；60 只设电力、不写那一笔。
        MockupScreen(id: "161-duo-in-sheet") { router, context in
            run(router) {
                phone("74-chat-paid", router, context)
                street(router)
                phone("60-amount", router, context)
            }
        },
        // 162 内屏 · 半折。同 155（掌柜 73 + App 02-plan）；姿态是 half，由脚本摆。
        MockupScreen(id: "162-duo-in-fold") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                phone("02-plan", router, context)
            }
        },
        // 165 内屏竖着 · 街区。同 155（掌柜 73 + App 02-plan）；姿态是 in-port（上下两格）。
        MockupScreen(id: "165-duo-inp-street") { router, context in
            run(router) {
                phone("73-chat-draft", router, context)
                phone("02-plan", router, context)
            }
        },
        // 153 外屏 · 订阅页。掌柜那半 —；App 那半 99-paywall（它自己 go(.street) 再压订阅页）。
        MockupScreen(id: "153-duo-out-paywall") { router, context in
            run(router) {
                phone("99-paywall", router, context)
            }
        },
        // 164 内屏 · 订阅页（第一次打开）。掌柜那半 —；App 那半 99-paywall ⇒ 订阅页在街区栈顶，两格时撑满两格（等 D6）。
        MockupScreen(id: "164-duo-in-paywall") { router, context in
            run(router) {
                phone("99-paywall", router, context)
            }
        },
        // 163 内屏 · 分屏（我们在左半边）。同 147（02-plan）；姿态是 split-left，要多窗口变体构建（`scripts/v7/duo/build-multiscene-variant.sh`）。
        MockupScreen(id: "163-duo-in-split") { router, context in
            run(router) {
                phone("02-plan", router, context)
            }
        },
        // 175 内屏 · 新手引导 1 / 4。掌柜那半 —（引导：掌柜还没出场）；App 那半 53-ob-start（把订阅换到「没订过」、startOnboarding(.start)）。
        MockupScreen(id: "175-duo-in-ob-1") { router, context in
            run(router) {
                phone("53-ob-start", router, context)
            }
        },
        // 176 内屏 · 新手引导 2 / 4。App 那半 54-ob-say，然后 hideOverlay()：手机 54 压的两个气泡，在 Duo 稿图 176 里是左格里的两句话、不是覆盖层。
        // 54 设的掌柜条里那句（引导示例）留着。数据：夹具模式下 54 清库重种成「第一天」。
        MockupScreen(id: "176-duo-in-ob-2") { router, context in
            run(router) {
                phone("54-ob-say", router, context)
                router.hideOverlay()
            }
        },
        // 177 内屏 · 新手引导 3 / 4。App 那半 55-ob-close（夹具：第一天 + 一张 4.60 的星巴克）。
        MockupScreen(id: "177-duo-in-ob-3") { router, context in
            run(router) {
                phone("55-ob-close", router, context)
            }
        },
        // 178 内屏 · 新手引导 4 / 4。App 那半 56-ob-power（把订阅换到「没订过」；夹具：同 55 的数据）。
        MockupScreen(id: "178-duo-in-ob-4") { router, context in
            run(router) {
                phone("56-ob-power", router, context)
            }
        },
        // 179 内屏 · 系统键盘弹起。掌柜那半 73；App 那半 02-plan；掌柜条里打着半句（频道都切完之后才设）。
        // 两格时再让掌柜条拿焦点（`requestKeeperFocus`：键盘真弹起来等 D4 接 `keeperFocusRequest`；实拍要先在 Device Hub 里断开硬件键盘 —— D7b）。
        MockupScreen(id: "179-duo-in-keyboard") { router, context in
            run(router, requestsKeeperFocus: true) {
                phone("73-chat-draft", router, context)
                phone("02-plan", router, context)
                router.keeperText = noteText()
            }
        },
        // 180 内屏 · 左格页眉「回执」开在右格。掌柜那半 74（夹具）；App 那半**只压 .history 一页**到掌柜栈（不调 52-log 的 prepare：它会再 `seedAfterKeeperEntry`）。
        MockupScreen(id: "180-duo-in-log") { router, context in
            run(router) {
                phone("74-chat-paid", router, context)
                carry(router)
                router.push(.history)
            }
        },
        // 181 内屏 · 合上之前。掌柜那半 86-chat-help + 掌柜条里打着半句；App 那半只压 .bills 一页到掌柜栈（同 160）。
        MockupScreen(id: "181-duo-in-typing") { router, context in
            run(router) {
                phone("86-chat-help", router, context)
                carry(router)
                router.push(.bills)
                router.keeperText = electricityText()
            }
        },
        // 182 外屏 · 这时合上。同 181（排法是 single：掌柜栈 [.bills] 在外屏那一格里显示）。
        MockupScreen(id: "182-duo-out-after-close") { router, context in
            run(router) {
                phone("86-chat-help", router, context)
                carry(router)
                router.push(.bills)
                router.keeperText = electricityText()
            }
        },
        // 183 外屏 · 按返回。掌柜那半 86 + 同样那半句；没有 App 那半 ⇒ 掌柜栈空、显式回掌柜频道。
        MockupScreen(id: "183-duo-out-back") { router, context in
            run(router) {
                phone("86-chat-help", router, context)
                carry(router)
                router.keeperText = electricityText()
            }
        },
        // 184 内屏竖着 · 弹层盖整块屏。同 161（掌柜 74 + App 60-amount）；姿态是 in-port，App 格那一侧开着弹层 ⇒ App 格临时撑满整块屏（契约 §4 stacked 一行）。
        MockupScreen(id: "184-duo-inp-sheet") { router, context in
            run(router) {
                phone("74-chat-paid", router, context)
                street(router)
                phone("60-amount", router, context)
            }
        },
        // 226 内屏 · 引导第 3 步按了「收摊」，日结单打在右半。App 那半 55-ob-close（夹具：第一天 + 一张 4.60 的星巴克），再真收一天：
        // 同 `OnboardingClosePage.closeToday`（`StreetActions.closeDay`，写日结单 + 封、打出 `.dayClosed` 覆盖层），但不调 `next()`，底下停在第 3 步；
        // 只在夹具模式下收（同 U1 04：一条 `paylog://mock/226-…` 不能往真库里写）。收的是 `DayCloseEngine.currentDayKey()`（55 的钟在 11.01）。
        MockupScreen(id: "226-duo-in-ob-3-slip") { router, context in
            run(router) {
                phone("55-ob-close", router, context)
                if MockupScreensU11.fixtureMode {
                    StreetActions.closeDay(dayKey: DayCloseEngine.currentDayKey(), router: router, context: context, feedback: false)
                }
            }
        },
        // 227 内屏 · 引导第 4 步选了「设本月电力」，电力弹层开在右半。App 那半 56-ob-power，再 `present(.power)`（同 `OnboardingPowerPage` 的 onPower；不写库）。
        MockupScreen(id: "227-duo-in-ob-4-power") { router, context in
            run(router) {
                phone("56-ob-power", router, context)
                router.present(.power)
            }
        },
        // 228 内屏 · 引导第 1 步点了币种那排的「更多」，选主币种的弹层开在右半。App 那半 53-ob-start；弹层靠启动参数 `-v7U11Sheet currency`（调试构建）。
        MockupScreen(id: "228-duo-in-ob-1-currency") { router, context in
            run(router) {
                phone("53-ob-start", router, context)
            }
        },
        // 229 内屏 · 引导第 1 步「导入备份」选好了、手机上已有账：「用这份备份换掉手机上的账？」。同 228；`-v7U11Sheet replace`。
        // ⚠️ 两个数是夹具库里手机上现有的张数（DEBUG 的 `replace` 取的），不是稿图的 1,318 → 1,315 / 10 家：对稿时知道就行。
        MockupScreen(id: "229-duo-in-ob-1-replace") { router, context in
            run(router) {
                phone("53-ob-start", router, context)
            }
        },
        // 230 外屏 · 引导第 2 步（刚进来）：两个气泡跟在街下面（一格带条时 `OnboardingFlow` 摆）。App 那半 54-ob-say，再 `hideOverlay()`（54 开的浮动气泡；先收免得实拍等它）。
        MockupScreen(id: "230-duo-out-ob-2") { router, context in
            run(router) {
                phone("54-ob-say", router, context)
                router.hideOverlay()
            }
        },
        // 230b 外屏 · 同 230，滚到底（往上滚 42 / 英文 54）：页面出来后在 UIKit 那一层把竖向滚动区滚到底（`scrollPageToEnd()`，只在夹具模式下）。
        // 仓库里没有「夹具让页面一打开就滚到某处」的现成口子；SwiftUI 那头加 `.defaultScrollAnchor` 会让 `OnboardingStreetPages.o` 的类型深度变深（量过：峰值 41008 → 43328 B），所以不动页面类型。
        MockupScreen(id: "230b-duo-out-ob-2-end") { router, context in
            run(router) {
                phone("54-ob-say", router, context)
                router.hideOverlay()
            }
            scrollPageToEnd()
        },
        // 231 内屏 · 引导第 2 步，在右半的掌柜条里问了一句不是记账的话：左格换成掌柜的对话（「收摊提醒开着吗」→ 答句，U6 15-ask 现成的两句、不写库），
        // 条回到左格底下（已经说过了，条是空的）；右格还是引导的街，两个气泡跟在街下面、② 不带尖角。`peeksKeeper`：两格 + 引导开着时 `showKeeperChat()` 把掌柜对话请到左格。
        MockupScreen(id: "231-duo-in-ob-2-ask") { router, context in
            run(router, peeksKeeper: true) {
                phone("54-ob-say", router, context)
                askAboutTheReminder(router)
            }
        },
        // 232 内屏竖着 · 同一刻：上格是引导第 2 步（两个气泡跟在街下面、看不到），下格是掌柜的对话，那行字在下格的条下面。同 231。
        MockupScreen(id: "232-duo-inp-ob-2-ask") { router, context in
            run(router, peeksKeeper: true) {
                phone("54-ob-say", router, context)
                askAboutTheReminder(router)
            }
        },
        // 233 外屏 · 账本没打开 · 掌柜页：去处条钉在掌柜条上面。掌柜那半 222-ledger-down-keeper（「星巴克 32」→「账本现在打不开，什么都没写。」）；要带 `-v7ForceDegraded 1`。
        MockupScreen(id: "233-duo-out-ledger-down") { router, context in
            run(router) {
                phone("222-ledger-down-keeper", router, context)
            }
        },
        // 234 内屏 · 账本没打开：去处条只在左格（掌柜那一格）；右格是空账的街区（没有条、没有去处条）。掌柜那半 222；App 那半回街区（空账靠 `-v7ForceDegraded 1`）。
        MockupScreen(id: "234-duo-in-ledger-down") { router, context in
            run(router) {
                phone("222-ledger-down-keeper", router, context)
                street(router)
            }
        },
        // 235 内屏 · 引导第 1 步「导入备份」没导进来：「没导进来」（CSV 那句 + 换一个文件 / 好）开在右半。同 228；`-v7U11Sheet failed`。
        MockupScreen(id: "235-duo-in-ob-1-failed") { router, context in
            run(router) {
                phone("53-ob-start", router, context)
            }
        },
        // 236 分屏 · 引导第 2 步：排法同外屏（230），条在左外侧。同 230；姿态是 split-left，要多窗口变体构建（`scripts/v7/duo/build-multiscene-variant.sh`）。
        MockupScreen(id: "236-duo-split-ob-2") { router, context in
            run(router) {
                phone("54-ob-say", router, context)
                router.hideOverlay()
            }
        },
    ]

    // MARK: - 姿态

    /// 这一屏拍的时候摆哪种姿态（手机屏 / 不认识 = nil）。
    static func pose(of id: String) -> MockupDuoPose? { MockupDuoPose(screenID: id) }

    /// 这一屏拍的时候壳给路由的排法（手机屏 / 不认识 = nil）。
    static func arrangement(of id: String) -> STArrangement? { pose(of: id)?.arrangement }

    /// 每屏的姿态（id → 姿态），拍的脚本和单测都看这一份的规则。
    static var poses: [String: MockupDuoPose] {
        var out: [String: MockupDuoPose] = [:]
        for screen in screens { if let pose = pose(of: screen.id) { out[screen.id] = pose } }
        return out
    }

    // MARK: - 掌柜条里打的字（181–183 稿图写的是 Spotify，夹具用品类名：RULINGS G3-5）

    /// 179 掌柜条里打着的半句（稿图：「把备注写成：下午和同事」）。
    @MainActor static func noteText(lang: String = MockupFixture.defaultLang) -> String {
        L("把备注写成：下午和同事", "Note: afternoon with coworkers", lang)
    }

    /// 181–183 掌柜条里打着的半句（稿图写「把 Spotify 那条也」，真公司名换成品类名；夹具的固定账单里有「电费 / Electricity」那一条）。
    @MainActor static func electricityText(lang: String = MockupFixture.defaultLang) -> String {
        L("把电费那条也", "Also the electricity one", lang)
    }

    // MARK: - 跑法

    /// 单格下跑完 `body`，再换回进来时的排法（契约 §9）。`requestsKeeperFocus`：只在换回来的排法是两格时、放在换算之后让掌柜条拿焦点（179）。
    /// `peeksKeeper`：同样只在两格时、放在换算之后 `showKeeperChat()` —— 引导开着时它把 `onboardingKeeperPeek` 置真（掌柜对话请到左格 / 下格；231、232）；
    /// 一格时它会 `go(.keeper)`，所以不能放进 `body`、也不能在一格时调。
    @MainActor private static func run(_ router: AppRouter, requestsKeeperFocus: Bool = false, peeksKeeper: Bool = false, _ body: () -> Void) {
        let target = router.arrangement
        router.setArrangement(.single)
        body()
        router.setArrangement(target)
        if requestsKeeperFocus && target == .dual { router.requestKeeperFocus() }
        if peeksKeeper && target == .dual { router.showKeeperChat() }
    }

    /// 按 id 跑一屏现有手机屏的 prepare。注册表里找不到就打一行警告、什么都不动（单测会在「引用的手机屏都在注册表里」那条红）。
    @MainActor private static func phone(_ id: String, _ router: AppRouter, _ context: ModelContext) {
        let phones = MockupScreenRegistry.all().filter { !$0.id.contains("-duo-") }
        guard let screen = MockupScreenRegistry.screen(id: id, in: phones) else {
            print("⚠️ MockupScreensDuo：注册表里没有手机屏「\(id)」，这一半没跑")
            return
        }
        screen.prepare(router, context)
    }

    /// App 那半在街区栈上：先回街区、清栈。
    @MainActor private static func street(_ router: AppRouter) {
        router.go(.street)
        router.popToRoot()
    }

    /// App 那半在**掌柜栈**上（掌柜带去的页）：先回掌柜频道、清栈，之后的 push 才落进掌柜栈；换成两格时 §3.3 让它变成掌柜层。
    @MainActor private static func carry(_ router: AppRouter) {
        router.go(.keeper)
        router.popToRoot()
    }

    /// 230b：页面出来之后把它的竖向滚动区滚到底（夹具用）。页面内容是异步读库之后才撑高的，所以隔几次各滚一回（0.7 / 1.5 / 3 / 5 秒；滚到底这件事重复做没有副作用）。
    /// 只在夹具模式下做（`-v7Fixture mockup`；单测里不在夹具模式，什么都不排，免得动到别的测试的窗口）。
    /// 找法：当前窗口里所有看得见、内容比自己高的 `UIScrollView`，取面积最大的那个（外屏那一格里就是引导页的 ScrollView；街的横滚区内容不比自己高，不参选）。
    @MainActor private static func scrollPageToEnd() {
        guard MockupScreensU11.fixtureMode else { return }
        for delay in [0.7, 1.5, 3.0, 5.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
                var best: UIScrollView?
                var bestArea: CGFloat = 0
                func visit(_ v: UIView) {
                    if let sv = v as? UIScrollView, !sv.isHidden, sv.alpha > 0.01, sv.window != nil,
                       sv.contentSize.height > sv.bounds.height + 1, sv.bounds.height * sv.bounds.width > bestArea {
                        best = sv
                        bestArea = sv.bounds.height * sv.bounds.width
                    }
                    for k in v.subviews { visit(k) }
                }
                for w in windows { visit(w) }
                guard let sv = best else { return }
                let bottom = sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom
                sv.setContentOffset(CGPoint(x: sv.contentOffset.x, y: bottom), animated: false)
            }
        }
    }

    /// 231 / 232：引导第 2 步里在掌柜条说了一句不是记账的话、掌柜答完了。会话流里放「收摊提醒开着吗」+ 掌柜那句（U6 15-ask 第二轮现成的两句，只往会话流里放、不写库），
    /// 掌柜条里的字清空（已经说过了）；54 打在条里的「星巴克 4.6」和浮动气泡都不要。
    @MainActor private static func askAboutTheReminder(_ router: AppRouter) {
        let lang = MockupFixture.defaultLang
        router.hideOverlay()
        KeeperMockup.line(L("收摊提醒开着吗", "Is the closing reminder on", lang),
                          KeeperSay(KeeperMockup.reminderLine(lang: lang)), at: StreetClock.now())
        router.keeperText = ""
    }

    /// 158 要打出来的那一张：74 付掉的 14:03 · £32 的星巴克（`ReceiptWriter.pay` 写的，id 是新生成的），从库里找。
    /// 找不到（单测里 74 不写库）时用 `IDs.afterStarbucks`（08 打的那一张的 id）：夹具模式下顺手 `seedAfterKeeperEntry` 补出来
    /// （只在 74 没写成时才会走到这里，所以不会和 74 那一笔重复）；单测里不写库，覆盖层照样摆出来。
    @MainActor private static func paidReceiptID(_ context: ModelContext) -> UUID {
        let at = MockupFixture.date(2026, 11, 24, 14, 3)
        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        let paid = all.first { (t: Transaction) -> Bool in
            t.id != MockupFixture.IDs.afterStarbucks && t.date == at && abs(t.amount - 32) < 0.005
        }
        if let paid { return paid.id }
        if V7LaunchOptions.isMockupFixture { try? MockupFixture.seedAfterKeeperEntry(context: context) }
        return MockupFixture.IDs.afterStarbucks
    }
}

//
//  AssistantWriteToolsPagesCopy.swift
//  finance · v7 AI 接口批 · 用现有页面办的五个写入：去处条、回执卡小字、确认小票上的字、给模型的一句（单元 C3）
//
//  稿图 87 的三行是母本（中文 screens.html 1045–1054，英文 i18n-en-4.js 168–176）：
//  · 去处条：「开新店 · 宠物」/「填好了 · 还没开张 · 点这儿回到那一页」（"New shop · Pets" / "filled in · not open yet · tap to go back there"）；
//  · 回执卡：「阿明 还了 £24.00」/「14:32 · 在欠条的弹层上按的「收到了」· 钱庄欠我 £262」（"Ming paid back £24.00" / "14:32 · on the IOU sheet · owed to me £262"）；
//  · 等着：沿用 `KeeperChatCopy.busy` / `sheetOpenNotInterrupting`（A1 / B1 已定）。
//  英文一律直引号（`ST.straightQuotes`）；给模型的 message 用用户的语言、一句、⛔ 不带内部类型名。
//

import Foundation

enum AssistantWriteToolsPagesCopy {

    // MARK: - 去处条 / 回执卡

    /// 去处条小字：「填好了 · 还没按「开张」· 点这儿回到那一页」；开店那一句照稿图 87 写「还没开张」。只开了页没填格子的写「打开了」。
    static func handoffSub(tap: String, prefilled: Bool, _ lang: String) -> String {
        let head = prefilled ? L("填好了", "filled in", lang) : L("打开了", "opened", lang)
        let notYet = tap == L("开张", "Open", lang) ? L("还没开张", "not open yet", lang) : L("还没按「\(tap)」", "\"\(tap)\" not tapped yet", lang)
        return dots([head, notYet, L("点这儿回到那一页", "tap to go back there", lang)])
    }

    /// 用「 · 」连起来；前一段以「」」收尾时照稿图 87 写「」· 」（「…按的「收到了」· 钱庄欠我 £262」，中文直角引号后不再空一格）。
    static func dots(_ parts: [String]) -> String {
        var out = ""
        for part in parts {
            if out.isEmpty { out = part; continue }
            out += (out.hasSuffix("」") ? "· " : " · ") + part
        }
        return out
    }

    /// 回执卡小字中间那段：「在欠条的弹层上按的「收到了」」/ "on the IOU sheet"（英文稿不印钮名）。
    static func pressedOn(_ place: String, tap: String, _ lang: String) -> String {
        L("在\(place)上按的「\(tap)」", "on the \(place)", lang)
    }

    static func byKeeper(_ lang: String) -> String { L("掌柜做的", "by the Keeper", lang) }

    static func placeNewShop(_ lang: String) -> String { L("开新店那页", "new-shop page", lang) }
    static func placeRename(_ lang: String) -> String { L("改名的弹层", "rename sheet", lang) }
    static func placeMerge(_ lang: String) -> String { L("合并那页", "merge page", lang) }
    static func placeClose(_ lang: String) -> String { L("关店的弹层", "close-shop sheet", lang) }
    static func placeBillPage(_ lang: String) -> String { L("账单页", "bill page", lang) }
    static func placeDeleteBill(_ lang: String) -> String { L("删账单的弹层", "delete-bill sheet", lang) }
    static func placeDueBill(_ lang: String) -> String { L("到期的弹层", "due-bill sheet", lang) }
    static func placeIOU(_ lang: String) -> String { L("欠条的弹层", "IOU sheet", lang) }
    static func placeClaim(_ lang: String) -> String { L("报销的弹层", "claim sheet", lang) }
    static func placeSave(_ lang: String) -> String { L("存钱的弹层", "vault sheet", lang) }
    static func placeWithdraw(_ lang: String) -> String { L("取钱的弹层", "vault sheet", lang) }
    static func placeNewGoal(_ lang: String) -> String { L("新目标的弹层", "new-goal sheet", lang) }
    static func placeWarranty(_ lang: String) -> String { L("保修的弹层", "warranty sheet", lang) }

    // MARK: - 去处条标题 / 确认小票标题

    static func newShopTitle(_ name: String, _ lang: String) -> String { L("开新店 · \(name)", "New shop · \(name)", lang) }
    static func renameTitle(_ old: String, _ new: String, _ lang: String) -> String { L("改名 · \(old) → \(new)", "Rename · \(old) → \(new)", lang) }
    static func mergeTitle(_ a: String, _ b: String, _ lang: String) -> String { L("合并 · \(a) → \(b)", "Merge · \(a) → \(b)", lang) }
    static func closeTitle(_ name: String, _ lang: String) -> String { L("关店 · \(name)", "Close · \(name)", lang) }
    static func reopenTitle(_ name: String, _ lang: String) -> String { L("再开 · \(name)", "Reopen · \(name)", lang) }
    static func newBillTitle(_ name: String, _ lang: String) -> String { L("加固定账单 · \(name)", "New fixed bill · \(name)", lang) }
    static func editBillTitle(_ name: String, _ lang: String) -> String { L("改固定账单 · \(name)", "Edit fixed bill · \(name)", lang) }
    static func deleteBillTitle(_ name: String, _ lang: String) -> String { L("删固定账单 · \(name)", "Delete fixed bill · \(name)", lang) }
    static func skipBillTitle(_ name: String, _ lang: String) -> String { L("这月没有 · \(name)", "None this month · \(name)", lang) }
    static func stopTitle(_ name: String, _ lang: String) -> String { L("停掉 · \(name)", "Pause · \(name)", lang) }
    static func resumeTitle(_ name: String, _ lang: String) -> String { L("再开 · \(name)", "Resume · \(name)", lang) }
    static func postTitle(_ name: String, _ lang: String) -> String { L("打这张 · \(name)", "Print this one · \(name)", lang) }
    static func saveTitle(_ name: String, _ lang: String) -> String { L("往金库存 · \(name)", "Save to vault · \(name)", lang) }
    static func withdrawTitle(_ name: String, _ lang: String) -> String { L("取出来 · \(name)", "Take out · \(name)", lang) }
    static func newGoalTitle(_ name: String, _ lang: String) -> String { L("新目标 · \(name)", "New goal · \(name)", lang) }
    static func editGoalTitle(_ name: String, _ lang: String) -> String { L("改目标 · \(name)", "Edit goal · \(name)", lang) }
    static func deleteGoalTitle(_ name: String, _ lang: String) -> String { L("删目标 · \(name)", "Delete goal · \(name)", lang) }
    static func newWarrantyTitle(_ name: String, _ lang: String) -> String { L("登记保修 · \(name)", "Register warranty · \(name)", lang) }
    static func editWarrantyTitle(_ name: String, _ lang: String) -> String { L("改保修 · \(name)", "Edit warranty · \(name)", lang) }

    // MARK: - 后果行的标签

    static func amountLabel(_ lang: String) -> String { L("金额", "Amount", lang) }
    static func nameLabel(_ lang: String) -> String { L("名字", "Name", lang) }
    static func noteLabel(_ lang: String) -> String { L("备注", "Note", lang) }
    static func dayLabel(_ lang: String) -> String { L("日子", "Day", lang) }
    static func shopLabel(_ lang: String) -> String { L("店", "Shop", lang) }
    static func modeLabel(_ lang: String) -> String { L("到日子", "On the day", lang) }
    static func powerLabel(_ lang: String) -> String { L("电力", "Power", lang) }
    static func nextLabel(_ lang: String) -> String { L("下一张", "Next", lang) }
    static func printedLabel(_ lang: String) -> String { L("已打的小票", "Printed receipts", lang) }
    static func laterLabel(_ lang: String) -> String { L("以后", "From now on", lang) }
    static func missedLabel(_ lang: String) -> String { L("停着那几期", "Paused months", lang) }
    static func datedLabel(_ lang: String) -> String { L("记在", "Dated", lang) }
    static func skipLabel(_ lang: String) -> String { L("跳过", "Skip", lang) }
    static func leftLabel(_ lang: String) -> String { L("还剩", "Left", lang) }
    static func originalLabel(_ lang: String) -> String { L("欠条", "IOU", lang) }
    static func deletesLabel(_ lang: String) -> String { L("删掉", "Deletes", lang) }
    static func receivedLabel(_ lang: String) -> String { L("到账", "Received", lang) }
    static func shortLabel(_ lang: String) -> String { L("差的", "Short", lang) }
    static func dropLabel(_ lang: String) -> String { L("不报了", "Dropped", lang) }
    static func newShopLabel(_ lang: String) -> String { L("新店", "New shop", lang) }
    static func limitLabel(_ lang: String) -> String { L("额度", "Limit", lang) }
    static func followsLabel(_ lang: String) -> String { L("跟着换", "Follows", lang) }
    static func movesLabel(_ lang: String) -> String { L("搬过去", "Moves", lang) }
    static func rulesLabel(_ lang: String) -> String { L("规则", "Rules", lang) }
    static func receiptsLabel(_ lang: String) -> String { L("小票", "Receipts", lang) }
    static func billsLabel(_ lang: String) -> String { L("固定账单", "Fixed bills", lang) }
    static func signLabel(_ lang: String) -> String { L("招牌", "Sign", lang) }
    static func saveIntoLabel(_ lang: String) -> String { L("存进", "Into", lang) }
    static func takeOutLabel(_ lang: String) -> String { L("取出", "Out of", lang) }
    static func notSpendLabel(_ lang: String) -> String { L("算不算花销", "Spending?", lang) }
    static func newGoalLabel(_ lang: String) -> String { L("新目标", "New goal", lang) }
    static func targetLabel(_ lang: String) -> String { L("目标", "Target", lang) }
    static func deadlineLabel(_ lang: String) -> String { L("截止", "By", lang) }
    static func autoSaveLabel(_ lang: String) -> String { L("自动存", "Auto-save", lang) }
    static func savedLabel(_ lang: String) -> String { L("存着的", "Saved", lang) }
    static func regretLabel(_ lang: String) -> String { L("后悔了", "Changed your mind", lang) }
    static func itemLabel(_ lang: String) -> String { L("东西", "Item", lang) }
    static func boughtLabel(_ lang: String) -> String { L("买的", "Bought", lang) }
    static func untilLabel(_ lang: String) -> String { L("保到", "Until", lang) }
    static func serialLabel(_ lang: String) -> String { L("序列号", "Serial", lang) }
    static func remindLabel(_ lang: String) -> String { L("到期提醒", "Reminder", lang) }
    static func putAwayLabel(_ lang: String) -> String { L("收起来", "Put away", lang) }
    static func putBackLabel(_ lang: String) -> String { L("放回去", "Put back", lang) }

    // MARK: - 后果行的值

    static func monthlyOn(_ day: Int, next: String, _ lang: String) -> String {
        L("每月 \(day) 号 · 下一张 \(next)", "monthly on the \(BankKit.ordinal(day)) · next \(next)", lang)
    }
    static func monthlyDay(_ day: Int, _ lang: String) -> String { L("每月 \(day) 号", "monthly on the \(BankKit.ordinal(day))", lang) }
    static func dayChange(_ from: Int, _ to: Int, _ lang: String) -> String {
        L("每月 \(from) 号 → \(to) 号 · 下个月起", "the \(BankKit.ordinal(from)) → the \(BankKit.ordinal(to)) · from next month", lang)
    }
    static func countsInPower(_ on: Bool, _ lang: String) -> String { on ? L("算进电力", "counts toward power", lang) : L("不算电力", "outside power", lang) }
    static func modeValue(auto: Bool, _ lang: String) -> String { auto ? L("自动打小票", "prints by itself", lang) : L("先问我", "asks me first", lang) }
    static func futureOnly(_ lang: String) -> String { L("只影响以后打的小票", "only future receipts", lang) }
    static func emptyNote(_ lang: String) -> String { L("（清空）", "(cleared)", lang) }
    static func printedStay(_ lang: String) -> String { L("一张不动", "all stay", lang) }
    static func receiptsStay(_ n: Int, _ lang: String) -> String { L("\(n) 张留着", "\(n) stay", lang) }
    static func noMorePrints(_ day: Int, _ lang: String) -> String {
        L("\(day) 号不再自动打，也不问", "no more prints on the \(BankKit.ordinal(day)), no asking", lang)
    }
    static func missedNotBackfilled(_ lang: String) -> String { L("不补", "not back-filled", lang) }
    static func today(_ md: String, _ lang: String) -> String { L("今天 · \(md)", "today · \(md)", lang) }
    static func skipValue(_ day: String, _ lang: String) -> String { L("\(day) 那一期，一张不打", "the \(day) one, nothing printed", lang) }
    static func settledValue(_ lang: String) -> String { L("0 · 结清", "0 · settled", lang) }
    static func iouGoes(_ who: String, _ money: String, repayments: Int, _ lang: String) -> String {
        repayments > 0 ? L("\(who) \(money) 那张 + 只挂在它上面的还款", "\(who) \(money) and repayments on it only", lang)
                       : L("\(who) \(money) 那张", "\(who) \(money)", lang)
    }
    static func backToShop(_ money: String, shop: String, day: String, _ lang: String) -> String {
        L("\(money) 记回\(shop) · 算 \(day) 那天", "\(money) back to \(shop) · dated \(day)", lang)
    }
    static func allBackToShop(_ money: String, shop: String, _ lang: String) -> String {
        L("\(money) 全记回\(shop)", "\(money) all back to \(shop)", lang)
    }
    static func bankOwesMe(_ money: String, _ lang: String) -> String { L("钱庄欠我 \(money)", "owed to me \(money)", lang) }
    static func iStillOwe(_ money: String, _ lang: String) -> String { L("我还欠 \(money)", "I still owe \(money)", lang) }
    static func perMonth(_ money: String, _ lang: String) -> String { L("\(money) / 月", "\(money) / month", lang) }
    static func noLimit(_ lang: String) -> String { L("没设", "none", lang) }
    static func renameFollows(_ lang: String) -> String {
        L("小票、月结单、掌柜的猜词、招牌", "receipts, statements, the Keeper's guesses, the sign", lang)
    }
    static func movesAll(_ n: Int, into: String, _ lang: String) -> String {
        L("\(n) 张小票（全部时段、全部币种）→ \(into)", "\(n) receipts (all time, every currency) → \(into)", lang)
    }
    static func limitVoid(_ money: String, _ lang: String) -> String { L("\(money) / 月作废", "\(money) / month voided", lang) }
    static func rulesFollow(_ n: Int, into: String, _ lang: String) -> String { L("\(n) 条改指\(into)", "\(n) now point to \(into)", lang) }
    static func receiptsKept(_ n: Int, _ lang: String) -> String { L("\(n) 张都留着，只是招牌收起来", "all \(n) stay; only the sign comes down", lang) }
    static func receiptsAllThere(_ n: Int, _ lang: String) -> String { L("\(n) 张一直都在", "all \(n) still there", lang) }
    /// 关店时没有别的店可指（W3 · 清单 D8 ①；同关店弹层「以后掌柜重新猜」）。原来的「N 条还指着它（可改）」不再用：关店弹层会改指别家。
    static func rulesGuessedAfresh(_ n: Int, _ lang: String) -> String {
        L("\(n) 条以后掌柜重新猜", "\(n) get guessed afresh", lang)
    }
    static func billsStay(_ n: Int, _ lang: String) -> String { L("\(n) 条还记在这家", "\(n) still filed here", lang) }
    static func signBack(_ lang: String) -> String { L("回到街上", "back on the street", lang) }
    static func notSpendValue(_ lang: String) -> String { L("不算花销，也不算进账", "neither spending nor income", lang) }
    static func toGo(_ money: String, _ lang: String) -> String { L("还差 \(money)", "\(money) to go", lang) }
    static func goalReached(_ lang: String) -> String { L("存到了", "goal reached", lang) }
    static func vaultLeft(_ money: String, _ lang: String) -> String { L("还剩 \(money)", "\(money) left", lang) }
    static func savedStays(_ money: String, _ lang: String) -> String {
        L("\(money) 留在金库，一张不动", "\(money) stays in the vault, untouched", lang)
    }
    static func undoInHistory(_ lang: String) -> String { L("回执里能撤销", "undo it in History", lang) }
    static func none(_ lang: String) -> String { L("不填", "none", lang) }
    static func untilValue(_ md: String, days: Int, _ lang: String) -> String {
        L("\(md) · 还有 \(days) 天", "\(md) · \(days) days left", lang)
    }
    static func onOff(_ on: Bool, _ lang: String) -> String { on ? L("开", "on", lang) : L("关", "off", lang) }
    static func putAwayValue(_ lang: String) -> String { L("进「过保的」那一节", "moves to Expired", lang) }
    static func warrantyGoes(linked: Bool, _ lang: String) -> String {
        linked ? L("这一件的保修 · 小票不删", "this warranty · the receipt stays", lang) : L("这一件的保修", "this warranty", lang)
    }

    // MARK: - 提前打（`propose_bill(post)`，规格「不许做的」第 1 条）

    static func earlyWarn(_ day: String, _ lang: String) -> String {
        L("还没到日子（本该 \(day)）· 按了就是提前打，这一期算打过了", "Not due yet (due \(day)) · tapping prints it early; this month counts as done", lang)
    }
    static func earlyAutoWarn(_ day: String, _ lang: String) -> String {
        L("这条到 \(day) 会自己打 · 现在按了就是提前打，这一期算打过了",
          "This one prints itself on \(day) · tapping prints it early; this month counts as done", lang)
    }

    // MARK: - 给模型的一句（出错）

    static func noRouter(_ lang: String) -> String { L("现在没有界面，开不了页面。", "There's no screen to open a page on right now.", lang) }
    static func notDoneOnPage(_ lang: String) -> String { L("页面上还没办成。", "It wasn't done on the page.", lang) }
    static func needsAction(_ allowed: [String], _ lang: String) -> String {
        L("要给 action：\(allowed.joined(separator: " / "))。", "action is required: \(allowed.joined(separator: " / ")).", lang)
    }
    static func badAction(_ raw: String, _ allowed: [String], _ lang: String) -> String {
        L("不认识的 action「\(raw)」，只有 \(allowed.joined(separator: " / "))。", "Unknown action \"\(raw)\"; use \(allowed.joined(separator: " / ")).", lang)
    }
    static func needs(_ key: String, _ lang: String) -> String { L("要给 \(key)。", "\(key) is required.", lang) }
    static func badCurrency(_ raw: String, _ lang: String) -> String { L("不认识的币种「\(raw)」。", "Unknown currency \"\(raw)\".", lang) }
    static func badDay(_ lang: String) -> String { L("day 要是 1 到 31 的整数（31 = 月底）。", "day must be a whole number 1–31 (31 = month end).", lang) }
    static func badMode(_ raw: String, _ lang: String) -> String { L("mode 只有 auto / ask，没有「\(raw)」。", "mode is auto or ask, not \"\(raw)\".", lang) }
    static func badYears(_ lang: String) -> String { L("years 只能是 1 / 2 / 3 / 5。", "years must be 1, 2, 3 or 5.", lang) }
    static func untilOrYears(_ lang: String) -> String { L("until 和 years 只给一个。", "Give until or years, not both.", lang) }
    static func badAutoSave(_ lang: String) -> String { L("auto_save 要是 0 或更大的数。", "auto_save must be 0 or more.", lang) }
    static func alreadySo(_ lang: String) -> String { L("已经是这样了，不用改。", "It's already like that.", lang) }
    static func nothingToEdit(_ lang: String) -> String { L("没说要改什么。", "Nothing to change was given.", lang) }
    static func oneAtATime(_ lang: String) -> String {
        L("账单页是一格一格改的，一次只改一样。", "The bill page edits one field at a time; change one thing per call.", lang)
    }
    static func monthlyOnly(_ lang: String) -> String { L("固定账单只有每月一次，没有每周、每年。", "Fixed bills are monthly only; no weekly or yearly.", lang) }
    static func currencyOnlyOnAdd(_ lang: String) -> String { L("币种只在加一条的时候定，改不了。", "The currency is set when adding; it can't change.", lang) }
    static func incomeHasNoShop(_ lang: String) -> String { L("固定进账不进店。", "Fixed income doesn't go into a shop.", lang) }
    static func incomeHasNoPower(_ lang: String) -> String { L("固定进账不算电力。", "Fixed income doesn't count toward power.", lang) }
    static func billStopped(_ name: String, _ lang: String) -> String { L("\(name) 停着，先再开。", "\(name) is paused; resume it first.", lang) }
    static func alreadyStopped(_ name: String, _ lang: String) -> String { L("\(name) 已经停着了。", "\(name) is already paused.", lang) }
    static func alreadyRunning(_ name: String, _ lang: String) -> String { L("\(name) 本来就在跑。", "\(name) is already running.", lang) }
    static func billChanged(_ lang: String) -> String { L("这条账单在预览之后变了 · 没有自动重试", "the bill changed after the preview · no retry", lang) }
    static func needsIOU(_ lang: String) -> String { L("要给 id，或者 person（再加 currency）。", "Give id, or person (plus currency).", lang) }
    static func alreadySettled(_ lang: String) -> String { L("这张已经结清了。", "That one is already settled.", lang) }
    static func overpaid(_ money: String, _ lang: String) -> String { L("比欠的多了，最多 \(money)。", "More than what's left; \(money) at most.", lang) }
    static func belowRepaid(_ money: String, _ lang: String) -> String { L("不能比已经还的 \(money) 还少。", "Can't go below the \(money) already repaid.", lang) }
    static func claimAlreadyPaid(_ lang: String) -> String { L("这张报销已经到账了。", "That claim is already paid.", lang) }
    static func claimAlreadyPaidCantDrop(_ lang: String) -> String { L("已经到账的报销不能再「不报了」。", "A paid claim can't be dropped.", lang) }
    static func claimOverpaid(_ money: String, _ lang: String) -> String { L("比垫的多了，最多 \(money)。", "More than you paid; \(money) at most.", lang) }
    static func cannotDeleteShop(_ lang: String) -> String {
        L("v7 不能删店：可以关店（小票都留着，招牌收起来），或者并进另一家。", "Shops can't be deleted: close it (receipts stay, the sign comes down) or merge it into another.", lang)
    }
    static func bankIsNotAShop(_ lang: String) -> String { L("钱庄不是一家店，不能改名、合并或关。", "The Bank isn't a shop; it can't be renamed, merged or closed.", lang) }
    static func reservedShopName(_ lang: String) -> String { L("「钱庄」留给钱庄了，换个名字。", "\"Bank\" belongs to the Bank; pick another name.", lang) }
    static func duplicateShop(_ name: String, _ lang: String) -> String { L("街上已经有「\(name)」了。", "\"\(name)\" is already on the street.", lang) }
    static func duplicateClosedShop(_ name: String, _ lang: String) -> String {
        L("已经有一家「\(name)」了（关着），再开它就行。", "There's already a \"\(name)\" (closed); reopen it instead.", lang)
    }
    static func mergeSameShop(_ lang: String) -> String { L("不能并进它自己。", "It can't merge into itself.", lang) }
    static func mergeIntoClosed(_ name: String, _ lang: String) -> String { L("「\(name)」关着，不能并进去。", "\"\(name)\" is closed; can't merge into it.", lang) }
    static func shopAlreadyClosed(_ name: String, _ lang: String) -> String { L("「\(name)」已经关了。", "\"\(name)\" is already closed.", lang) }
    static func shopNotClosed(_ name: String, _ lang: String) -> String { L("「\(name)」开着，不用再开。", "\"\(name)\" is open already.", lang) }
    static func shopChanged(_ lang: String) -> String { L("这家店在预览之后变了 · 没有自动重试", "the shop changed after the preview · no retry", lang) }
    static func noGoals(_ lang: String) -> String { L("金库里还没有目标。", "There are no vault goals yet.", lang) }
    static func whichGoal(_ lang: String) -> String { L("金库里有好几个目标，要说是哪一个。", "There are several goals; say which one.", lang) }
    static func withdrawTooMuch(_ money: String, _ lang: String) -> String { L("这个目标里只有 \(money)，取不了这么多。", "Only \(money) is saved in that goal.", lang) }
    static func deadlinePast(_ lang: String) -> String { L("截止日不能早于今天。", "The deadline can't be in the past.", lang) }
    static func goalCurrencyFixed(_ lang: String) -> String { L("目标的币种定了就不能改。", "A goal's currency can't change.", lang) }
    static func goalChanged(_ lang: String) -> String { L("这个目标在预览之后变了 · 没有自动重试", "the goal changed after the preview · no retry", lang) }
    static func priceOnlyOnAdd(_ lang: String) -> String { L("价钱只在新登记一件时填。", "price is only for registering a new item.", lang) }
    static func alreadyArchived(_ name: String, _ lang: String) -> String { L("「\(name)」已经收起来了。", "\"\(name)\" is already put away.", lang) }
    static func notArchived(_ name: String, _ lang: String) -> String { L("「\(name)」本来就在保修柜里。", "\"\(name)\" is already in Warranties.", lang) }
    static func expiredCantPutBack(_ day: String, _ lang: String) -> String {
        L("保到 \(day)，已经过了，放不回去。", "It ran out on \(day); it can't go back.", lang)
    }

    // MARK: - 还我欠的（N5，稿图 95；英文 i18n-en-5.js）

    /// 去处条标题：「欠条 · 我欠小王 £300」/ "IOU · I owe Wang £300"。
    static func oweStripTitle(_ who: String, _ left: String, _ lang: String) -> String {
        L("欠条 · 我欠\(who) \(left)", "IOU · I owe \(who) \(left)", lang)
    }

    /// 去处条小字：「填好了 £100 · 点这儿回到那张弹层」/ "£100 filled in · tap to go back to the sheet"。
    static func oweStripSub(_ amount: String, _ lang: String) -> String {
        L("填好了 \(amount) · 点这儿回到那张弹层", "\(amount) filled in · tap to go back to the sheet", lang)
    }

    /// 一次还清时去处条的小字（按「还了」之前）：「填好了 £24 · 按「还了」才记」/ "£24 filled in · logged only when you tap Repaid"
    /// （稿图 0a10f38d 的 95 第二条去处条，英文 i18n-en-7.js；RULINGS F3-13：一次还清也要按了才记）。还一部分照旧用上面那句。
    static func oweStripSubFull(_ amount: String, _ lang: String) -> String {
        L("填好了 \(amount) · 按「还了」才记", "\(amount) filled in · logged only when you tap Repaid", lang)
    }

    /// 回执卡标题：还了一部分「还了 小王 £100〔我欠〕还剩 £200」/ "Paid Wang £100 [I OWE] £200 left"；还清「还了 小李 £24 · 结清」/ "Paid Li £24 · settled"。
    static func repaidStub(who: String, paid: String, left: String?, _ lang: String) -> (title: String, tag: KeeperStubTitleTag?) {
        let head = L("还了 \(who) \(paid)", "Paid \(who) \(paid)", lang)
        guard let left else { return (L("\(head) · 结清", "\(head) · settled", lang), nil) }
        let tag = KeeperStubTitleTag(dir: .iOwe, before: head, after: L("还剩 \(left)", "\(left) left", lang))
        return (tag.plain(lang), tag)
    }

    /// 回执卡小字：「20:06 · 在欠条的弹层上按的「还了」· 不算花掉」/ "20:06 · on the IOU sheet · not spending"；
    /// 一次还清 AA 那一份（别人付的）：「20:07 · Nando's 那次 AA · 当天已经算过花掉」/ "20:07 · the Nando's split · already counted that day"
    /// （RULINGS F7-30：不带「那顿」「吃饭」，`merchant` = 那顿 AA 的商户；英文照稿图 0a10f38d 的 95、i18n-en-7.js）。AA 那一份还一部分照第一种写。
    static func repaidSub(time: String, splitSettled: Bool, merchant: String, place: String, verb: String, _ lang: String) -> String {
        if splitSettled {
            return dots([time, L("\(merchant) 那次 AA", "the \(merchant) split", lang),
                         L("当天已经算过花掉", "already counted that day", lang)])
        }
        return dots([time, pressedOn(place, tap: verb, lang), L("不算花掉", "not spending", lang)])
    }
}

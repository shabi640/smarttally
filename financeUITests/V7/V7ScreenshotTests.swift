//
//  V7ScreenshotTests.swift
//  financeUITests · v7 Q 实拍夹具的 XCUITest 版（备用路：主路是 scripts/v7/shots/shoot-all.sh → shot.sh）
//
//  什么时候用它：要先点几下才到的交互态（以后在 `extraSteps` 里按 id 加）、或者 simctl 那条路拍不了的时候。
//  启动参数和 scripts/v7/shot.sh 逐字相同：-v7Fixture mockup -v7Screen <id> -v7Lang <zh|en> -v7Theme <dark|light>
//  -v7Now 2026-11-24T09:41:00；系统外观跟着切（shot.sh 用 `simctl ui appearance`，这里用 XCUIDevice.appearance）。
//  每张存成 XCTAttachment「<id>-<lang>-<theme>」（keepAlways）；给了 V7_SHOT_DIR 就同时写一份 PNG 到那个目录。
//
//  ⛔ 默认跳过：finance scheme 的测试动作里有 financeUITests（skipped = NO），全量门会跑到这里；
//     70 屏 × 4 组合（一张十几秒）不能混进门里，所以没给 V7_SHOT_IDS 就 XCTSkip。
//  跑法（xcodebuild 把 TEST_RUNNER_ 前缀的环境变量去掉前缀后交给测试进程；test.sh 带锁排队）：
//    TEST_RUNNER_V7_SHOT_IDS="01-street 10-ledger" TEST_RUNNER_V7_SHOT_DIR=/tmp/v7-q/xcui \
//      bash scripts/v7/test.sh financeUITests/V7ScreenshotTests/testShots
//    V7_SHOT_IDS=all          = 下面 `allIDs`（抄自 design/v7-street/mockups/screens.html 的 S.push，去掉 -ia 宽板与 App 不做的屏；稿图加屏要同步）
//    V7_SHOT_LANGS="zh"       只拍中文（默认 "zh en"）；V7_SHOT_THEMES="dark"（默认 "dark light"）
//    V7_SHOT_WAIT=4           launch() 返回后再等几秒（默认 4：launch() 自己等到 App 起来，shot.sh 的 9 秒里含冷启动）
//  ⚠️ 只走 test.sh（它带 -parallel-testing-enabled NO）。自己直接 xcodebuild test / test-without-building 不带这个参数时，
//     scheme 里 financeUITests 是 parallelizable，xcodebuild 会克隆一台「Clone 1 of …」模拟器来跑（11-09 Q 撞到过一次）。
//  导出截图：xcrun xcresulttool export attachments --path <test.sh 打印的 xcresult> --output-path <dir>
//  命名和 shoot-all.sh 一样，导出的 PNG 改回 <id>-<lang>-<theme>.png 放进一个目录就能直接喂 compare.py。
//

import XCTest

final class V7ScreenshotTests: XCTestCase {

    /// screens.html 里要实拍的手机屏的 id（2026-11-12 按稿图 383eaeea 重抄：146 个 S.push 去掉 2 块 -ia 宽板、
    /// 再去掉 scripts/v7/shots/not-built.tsv 里 App 不做的 4 屏 = 140）。⚠️ 这张表是手抄的，稿图加屏要同步；最终门的全量实拍不看它
    ///（shoot-all.sh 直接读 screens.html），它只管 `V7_SHOT_IDS=all`。
    static let allIDs: [String] = [
        "01-street", "02-plan", "03-night", "04-close", "05-first", "06-shop-in", "07-shop-ai", "08-receipt",
        "09-board", "10-ledger", "11-month", "12-shop-eat", "13-shop-budget", "14-entry", "16-settings",
        "16b-settings-more", "18-aa", "19-aa-receipt", "20-bank", "22-items", "24-newshop", "25-yen", "26-route",
        "27-bills", "28-bill", "29-shops", "30-merge", "31-search", "32-rename", "33-pick", "34-close-shop",
        "35-day", "36-reorder", "37-iou", "38-del-bill", "39-note", "40-time", "41-limit", "42-income", "43-vault",
        "44-save", "45-income-add", "46-goal", "47-del-entry", "48-claim-paid", "49-due", "50-due-sheet", "51-trend",
        "52-log", "53-ob-start", "54-ob-say", "55-ob-close", "56-ob-power", "57-rules", "58-pick-entry",
        "59-rule-edit", "60-amount", "61-power", "62-period", "63-ledger-period", "64-tags", "65-taxbox",
        "66-tax-export", "67-warranty", "68-warranty-item", "69-widgets", "70-widgets-2", "71-lockscreen",
        "72-about", "73-chat-draft", "74-chat-paid", "75-chat-confirm", "76-chat-states", "77-chat-bulk",
        "78-chat-aa", "79-chat-answer", "80-chat-open", "81-chat-statement", "82-chat-trend", "83-chat-day",
        "84-chat-bank", "85-chat-ask", "86-chat-help", "87-chat-handoff", "88-chat-wait", "89-help", "15-ask",
        "90-chat-empty", "91-chat-undo", "92-chat-setting", "93-chat-owe-draft", "94-chat-owe", "95-chat-repay",
        "96-iou-owe", "97-aa-other", "98-chat-undone", "99-paywall", "101-pay-done", "102-pay-fail", "103-sub-trial",
        "104-sub-active", "106-sub-cancelled", "107-sub-billing", "108-trial-remind", "109-trial-notify",
        "110-lapsed", "111-paywall-back", "112-chat-sub", "113-aa-other-receipt", "114-chat-owe-share",
        "115-aa-share-only", "116-who-paid", "117-aa-split", "118-aa-split-diff", "119-entry-aa-other",
        "120-entry-who-paid", "121-entry-aa-split", "123-promo-done", "125-sub-promo", "126-aa-split-self",
        "127-aa-split-self-bad", "128-entry-aa-split-self", "129-lapsed-billing", "130-lapsed-refund",
        "131-sub-retry", "132-sub-expired", "133-sub-refunded", "134-sub-none", "135-pay-done-back",
        "136-chat-undone-more", "137-chat-cloud-limits", "138-entry-aa-part", "139-entry-aa-paid",
        "140-entry-split-blocked", "141-entry-who-blocked", "142-aa-other-who", "143-aa-other-split",
        "144-settings-sub-states", "145-settings-online-states", "146-paywall-from-keeper",
    ]

    /// 和 shot.sh 钉的同一刻。
    static let pinnedNow = "2026-11-24T09:41:00"

    override func setUpWithError() throws {
        continueAfterFailure = true   // 一张没拍成接着拍下一张
    }

    @MainActor
    func testShots() throws {
        let env = ProcessInfo.processInfo.environment
        guard let rawIDs = env["V7_SHOT_IDS"], !rawIDs.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw XCTSkip("没给 V7_SHOT_IDS（跑法见文件头）：实拍夹具默认不进测试门")
        }
        let ids = rawIDs.trimmingCharacters(in: .whitespaces) == "all" ? Self.allIDs : Self.words(rawIDs)
        let langs = Self.words(env["V7_SHOT_LANGS"] ?? "zh en").filter { ["zh", "en"].contains($0) }
        let themes = Self.words(env["V7_SHOT_THEMES"] ?? "dark light").filter { ["dark", "light"].contains($0) }
        let wait = TimeInterval(env["V7_SHOT_WAIT"] ?? "") ?? 4
        let outDir = env["V7_SHOT_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let outDir {
            try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        }

        var failed: [String] = []
        for id in ids {
            for lang in langs {
                for theme in themes {
                    let name = "\(id)-\(lang)-\(theme)"
                    let ok = XCTContext.runActivity(named: name) { _ in
                        shoot(id: id, lang: lang, theme: theme, name: name, wait: wait, outDir: outDir)
                    }
                    if !ok { failed.append(name) }
                }
            }
        }
        if !failed.isEmpty {
            XCTFail("没拍成 \(failed.count) 张：\(failed.joined(separator: " "))")
        }
    }

    /// 拍一张：启动 → 等 → 截全屏 → 附件（+ 写盘）→ 结束 App。返回是否拍成。
    @MainActor
    private func shoot(id: String, lang: String, theme: String, name: String, wait: TimeInterval, outDir: URL?) -> Bool {
        XCUIDevice.shared.appearance = theme == "dark" ? .dark : .light
        let app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", id, "-v7Lang", lang, "-v7Theme", theme,
                               "-v7Now", Self.pinnedNow]
        app.launch()
        defer { app.terminate() }
        guard app.wait(for: .runningForeground, timeout: 30) else {
            XCTFail("\(name)：App 30 秒没到前台")
            return false
        }
        extraSteps(id: id, app: app)
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(name) 画完")], timeout: wait)
        guard app.state == .runningForeground else {
            XCTFail("\(name)：截图前 App 已不在前台（闪退？）")
            return false
        }
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
        if let outDir {
            do {
                try shot.pngRepresentation.write(to: outDir.appendingPathComponent("\(name).png"))
            } catch {
                // 写盘只是顺手：模拟器里的测试进程不一定写得到宿主目录，附件才是正本
                print("V7ScreenshotTests：\(name) 写不进 \(outDir.path)：\(error)")
            }
        }
        return true
    }

    /// 要先点几下才到的交互态，按 id 在这里补（现在没有：注册表的 prepare 都能直接开到那一屏）。
    @MainActor
    private func extraSteps(id: String, app: XCUIApplication) {
        switch id {
        default:
            break
        }
    }

    private static func words(_ s: String) -> [String] {
        s.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\n" }).map(String.init)
    }
}

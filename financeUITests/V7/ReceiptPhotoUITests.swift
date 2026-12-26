//
//  ReceiptPhotoUITests.swift
//  financeUITests · 1.1「小票也能拍照片」：A6 小票页 PHOTO 一行，走〔选〕那条路真点一遍
//
//  单测钉的是引擎（`ReceiptWriter.editPhoto`、撤销、清理）；这里在模拟器里真走一遍用户能走的路：
//    14 一张小票（PHOTO 是「还没有 · 拍一张或选一张」+〔选〕；模拟器没有相机，所以没有〔拍〕）
//    → 点〔选〕→ 系统选照片（`PhotosPicker`，进程外的系统界面）→ 点第一张
//    → 回到 A6：PHOTO 变成「小票照片 · 1 张」+〔看〕
//    → 点〔看〕→ C10 全屏看（「换一张」「不要了」「好」）→「不要了」
//    → 回到 A6：PHOTO 又是「还没有」+〔选〕
//    →「撤销」→ 照片回来：「小票照片 · 1 张」+〔看〕。
//  夹具库（`-v7Fixture mockup -v7Screen 14-entry`，内存库、不联网、不碰模型）；照片文件是真写进 App 容器 `Documents/Photos` 的（`PhotoStore.save`），
//  所以每跑一趟会在模拟器里留下一张（夹具模式下维护的 `photoSweep` 不跑）；模拟器是共享的测试机，要清就把 App 容器的 `Documents/Photos` 放回跑之前的样子。
//  选图界面是系统的：模拟器相册里得有图（新建的模拟器自带苹果的 6 张风景样图，这条测试只点第一张、不往相册里加任何东西）；
//  选图界面里一张图都没有 → XCTSkip（别假红也别假绿）。
//  选图界面的格子在 App 的无障碍树里是 `Image`、identifier `PXGGridLayout-Info`（见 `firstPickerImage`）；这是系统界面，以后 iOS 升级改了名，这条会在「找图」那一步 skip。
//  跑法：bash scripts/v7/test.sh financeUITests/ReceiptPhotoUITests
//

import XCTest

final class ReceiptPhotoUITests: XCTestCase {

    static let pinnedNow = "2026-11-24T09:41:00"
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testPickViewRemoveUndo() throws {
        launch(screen: "14-entry")

        // 1. 没照片：灰字 + 〔选〕（没有〔拍〕：模拟器没相机）。
        XCTAssertTrue(waitText("还没有 · 拍一张或选一张", 10), "14：PHOTO 应是「还没有 · 拍一张或选一张」")
        XCTAssertFalse(app.buttons["拍"].exists, "模拟器没有相机，不该摆〔拍〕")
        let pick = app.buttons["选"]
        XCTAssertTrue(pick.waitForExistence(timeout: 5), "PHOTO 一行应有〔选〕")
        shot("01-没照片")

        // 2. 点〔选〕→ 系统选照片 → 点第一张。
        pick.tap()
        let image = firstPickerImage()
        if image == nil { dumpTree("选图界面树（没找到图）") }
        try XCTSkipIf(image == nil, "系统选照片里一张图都没有（模拟器相册是空的）：点不了。要跑这条测试，先往模拟器相册里放一张自己画的图")
        shot("02-选图界面")
        image!.tap()

        // 3. 回到 A6：「小票照片 · 1 张」+〔看〕。
        XCTAssertTrue(waitText("小票照片 · 1 张", 15), "选好之后 PHOTO 应变成「小票照片 · 1 张」")
        XCTAssertFalse(waitText("还没有 · 拍一张或选一张", 1), "灰字应已经不在")
        let view = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "小票照片")).firstMatch
        XCTAssertTrue(view.waitForExistence(timeout: 5), "有照片时 PHOTO 一行应是个能点的钮（点它 = 看）")
        shot("03-有照片")

        // 4. 点〔看〕→ C10 全屏看。
        view.tap()
        XCTAssertTrue(app.buttons["不要了"].waitForExistence(timeout: 10), "C10 应有「不要了」")
        XCTAssertTrue(app.buttons["换一张"].exists, "C10 应有「换一张」")
        XCTAssertTrue(app.buttons["好"].exists, "C10 应有「好」")
        shot("04-全屏看")

        // 5. 「不要了」→ 回到 A6：没照片。
        app.buttons["不要了"].tap()
        XCTAssertTrue(waitText("还没有 · 拍一张或选一张", 10), "「不要了」之后 PHOTO 应回到「还没有」")
        XCTAssertFalse(waitText("小票照片 · 1 张", 1), "「小票照片 · 1 张」应已经不在")
        shot("05-不要了之后")

        // 6. 「撤销」→ 照片回来。
        let undo = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "撤销")).firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "A6 底下应有「撤销」")
        undo.tap()
        XCTAssertTrue(waitText("小票照片 · 1 张", 10), "撤销「去掉照片」之后照片应回来")
        shot("06-撤销之后")
    }

    // MARK: - 选图界面

    /// 系统选照片里的第一张图。选图界面是进程外的系统界面（`PHPicker`，另一个进程），但它的无障碍元素会出现在 App 的树里：
    /// 格子是 `Image`，identifier = `PXGGridLayout-Info`、label 像「Photo, 30 March 2018, 20:14」（2026-12-06 iOS 27.2 模拟器实拍树）。
    /// ⚠️ 不能图省事去取 `app.images.firstMatch`：App 自己页面里的图、选图界面的背景图和顶上的「Private Access to Photos」小图标也是 `Image`，
    /// 第一次这么写点到了别处，选图界面一直没关。刚点开时选图界面先显示「Loading…」，所以等最多 20 秒；一张都没有 → nil。
    @MainActor
    private func firstPickerImage() -> XCUIElement? {
        let cells = app.images.matching(NSPredicate(format: "identifier == %@", "PXGGridLayout-Info"))
        let first = cells.firstMatch
        guard first.waitForExistence(timeout: 20) else { return nil }
        let deadline = Date().addingTimeInterval(10)
        while !first.isHittable, Date() < deadline { pause(0.5) }   // 刚出来时格子还在动画里，等它能点
        return first
    }

    // MARK: - 小件

    @MainActor
    private func launch(screen: String) {
        XCUIDevice.shared.appearance = .dark
        app = XCUIApplication()
        app.launchArguments = ["-v7Fixture", "mockup", "-v7Screen", screen, "-v7Lang", "zh", "-v7Theme", "dark",
                               "-v7Now", Self.pinnedNow]
        app.launch()
        app.waitForWindowToFillScreen()   // 等系统启动放大动画落完再往下走（UITestSettle.swift）
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "App 30 秒没到前台")
        pause(3)
    }

    @MainActor
    private func waitText(_ text: String, _ timeout: TimeInterval) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            .waitForExistence(timeout: timeout)
    }

    @MainActor
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 排错用：把当时的无障碍树存成文字附件。
    @MainActor
    private func dumpTree(_ name: String) {
        pause(2)
        let attachment = XCTAttachment(string: app.debugDescription)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func pause(_ seconds: TimeInterval) {
        _ = XCTWaiter.wait(for: [XCTestExpectation(description: "等 \(seconds) 秒")], timeout: seconds)
    }
}

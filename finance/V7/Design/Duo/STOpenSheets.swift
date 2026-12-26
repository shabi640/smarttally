//
//  STOpenSheets.swift —— iPhone Duo 适配 · 「页面自带的弹层宿主开着几个」的登记处（契约 §4「页面自己带的弹层宿主」第二条）
//
//  谁放进环境：D4 的壳（`DuoShell`），只在 Duo 族下放；手机族走老壳 `StreetShell`，没人放 ⇒ 环境里读到 nil。
//  谁来报：`STSheetHost`（`Components/STBottomSheet.swift`），在 `stPane.kind != .phone` 且环境里有登记处时，
//          开 / 关（含宿主带着开着的弹层被从树上拿掉）各报一声；只报「这个宿主开了没有」，不传面板、不传任何内容。
//  壳拿它干什么：内屏竖着（stacked）时，App 格上的页面一有宿主开着，壳就让 App 格临时撑满整块屏、掌柜格先不见（稿图 184、契约 §4 stacked 一行）；
//          关掉回到上下两格。横着 / 外屏（dual / strip）用不着它：宿主就在 App 格 + 条的框里。
//  手机上：环境里没有登记处 ⇒ `STSheetHost` 什么都不做（不写状态、不报）。
//
//  主线上的现状：从折叠屏支线 `1.1-wip/duo`（`5612c654`）逐字照搬，只多这一段说明。上面写的「谁放、谁来报」两头
//  （`DuoShell`、`STSheetHost` 的 Duo 钩子）主线上都还没有，只有登记处本身（和 `\.stOpenSheets`，默认 nil）；
//  没人放、没人报 ⇒ 手机上不起作用，由 `D3bSheetTests` 测它自己。
//

import SwiftUI

/// 开着的页面宿主。每个宿主一个 id（`STSheetHost` 自己 `@State` 里的 UUID）。
@Observable @MainActor
final class STOpenSheets {
    private(set) var open: Set<UUID> = []

    /// 开着几个。
    var count: Int { open.count }
    /// 有没有开着的。
    var anyOpen: Bool { !open.isEmpty }

    /// 一个宿主报开 / 关；和现在一样就不动（不白白触发重画）。
    func set(_ id: UUID, open isOpen: Bool) {
        if isOpen {
            if !open.contains(id) { open.insert(id) }
        } else {
            if open.contains(id) { open.remove(id) }
        }
    }
}

struct STOpenSheetsKey: EnvironmentKey {
    static let defaultValue: STOpenSheets? = nil
}

extension EnvironmentValues {
    /// 页面宿主开着几个的登记处。只有 Duo 的壳放；没人放 = nil（手机）。
    var stOpenSheets: STOpenSheets? {
        get { self[STOpenSheetsKey.self] }
        set { self[STOpenSheetsKey.self] = newValue }
    }
}

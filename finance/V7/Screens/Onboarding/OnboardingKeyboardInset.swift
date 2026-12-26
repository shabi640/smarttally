//
//  OnboardingKeyboardInset.swift
//  finance · v7 屏幕组 U11 —— 键盘盖住屏幕底多高（54 的引导气泡靠它在键盘起来时收起，见 `CoachOverlay`）
//
//  原来在 U2 `ReceiptControls.swift`（U2 / U9 / U10 / U11 的弹层借它给面板垫高）。D2 起弹层让键盘收进设计层的
//  `STSheetHost`（`STKeyboard` 同一个算法），各组的垫高成了无操作，K2 清掉了调用点；只剩引导气泡在用，所以搬到这里。
//  算法：屏高 − 键盘顶边（`keyboardWillChangeFrame` 的 end frame；`WillHide` 归零）。
//

import SwiftUI
import UIKit

@Observable @MainActor
final class KeyboardInset {
    var height: CGFloat = 0
    @ObservationIgnored nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                                         queue: .main) { [weak self] note in
            let frame = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            // 通知的 object 是键盘所在的那块屏（iOS 16 起）；拿不到就当键盘贴着屏幕底（maxY = 屏高）。
            let screenHeight = (note.object as? UIScreen)?.bounds.height ?? frame.maxY
            let h = max(0, screenHeight - frame.minY)
            MainActor.assumeIsolated { self?.height = h }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil,
                                         queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.height = 0 }
        })
    }

    deinit {
        for t in tokens { NotificationCenter.default.removeObserver(t) }
    }
}

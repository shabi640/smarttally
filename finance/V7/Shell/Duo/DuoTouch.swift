//
//  DuoTouch.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 D4 · 「按下」探测，契约 §3.1 `lastTouched` 的来源之一）
//
//  两格时「最后碰的是哪一格」只给 §3.3 的「两格 → 一格」用：壳给每一格（App 格、掌柜格、弹层）挂一个「按下」探测，
//  手指一落下就报一声（`router.noteTouched(pane)`；一格时路由自己什么都不做）。
//  探测本身不吃任何东西：一个 `UIGestureRecognizer` 子类，`touchesBegan` 里先调回调、再把 `state` 设成 `.failed`（永远不识别 ⇒ 不拖住、不抢别的手势），
//  `cancelsTouchesInView` / `delaysTouchesBegan` / `delaysTouchesEnded` 都关，delegate 的 `shouldRecognizeSimultaneouslyWith` 回 true。
//  包成 `UIGestureRecognizerRepresentable`（iOS 18 起，用 SDK 里 `View.gesture(_ representable:)` 那个重载挂），挂法写成具名 `ViewModifier`（`DuoTouchDown`）。
//

import SwiftUI
import UIKit

/// 手指落下就调回调、然后立刻失败的手势识别器。
final class DuoTouchRecognizer: UIGestureRecognizer {
    var onTouchDown: (@MainActor () -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchDown?()
        state = .failed
    }
}

/// 让这个手势和别的手势同时参与（探测永远失败，其实不会拖住谁；多声明一层保险）。
final class DuoTouchDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

struct DuoTouchDownGesture: UIGestureRecognizerRepresentable {
    let onTouch: @MainActor () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> DuoTouchDelegate {
        DuoTouchDelegate()
    }

    func makeUIGestureRecognizer(context: Context) -> DuoTouchRecognizer {
        let recognizer = DuoTouchRecognizer(target: nil, action: nil)
        recognizer.onTouchDown = onTouch
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: DuoTouchRecognizer, context: Context) {
        recognizer.onTouchDown = onTouch           // 每次重画换成最新的闭包（它读的路由是同一个，但别留旧的）
    }

    func handleUIGestureRecognizerAction(_ recognizer: DuoTouchRecognizer, context: Context) {}   // 永远不会识别，用不到
}

/// 一格的「按下」探测：手指落在这一格里 ⇒ `onTouch(pane)`。
struct DuoTouchDown: ViewModifier {
    let pane: STPaneRole
    let onTouch: @MainActor (STPaneRole) -> Void

    func body(content: Content) -> some View {
        content.gesture(DuoTouchDownGesture(onTouch: { onTouch(pane) }))
    }
}

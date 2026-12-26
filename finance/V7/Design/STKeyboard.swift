//
//  STKeyboard.swift
//  v7 设计层 · 系统键盘有多高（弹层让键盘用）
//
//  契约 §2.2：稿里的 kb 不做，用系统键盘。弹层（`STSheetHost` + `STBottomSheet`）是自绘的、整层贴屏幕底（面板底边距 34
//  是给 home 条留的，kit.css `.sheet { padding: 10px 16px 34px }`），SwiftUI 不会替它让键盘；而且宿主常常套在
//  `.ignoresSafeArea()` 里（钱庄、鞋盒、保修柜的本页弹层）、频道根页又整页忽略键盘，靠安全区让不可靠 ⇒ 这里直接听 UIKit 的
//  键盘通知，记下「键盘盖住屏幕底多高」（屏高 − 键盘顶边；同 U2 原来的 `KeyboardInset` 的算法 —— 现在搬到 U11 `OnboardingKeyboardInset.swift` —— U2 39 实拍验过）。
//  宿主都贴着屏幕底（整层忽略底部安全区），所以盖住屏幕底多高 = 盖住弹层多高；`STSheetHost` 把它交给面板（`\.stKeyboardOverlap`）。
//  全 App 一份（键盘只有一个）；第一次读 `shared` 时开始听。只编进主 App（小组件不用）。
//  Duo（契约 §4「键盘」）：宿主不一定贴着屏幕底（竖着撑开之前宿主只在上格），所以另记键盘顶边 `top`（那块屏的坐标里的 y），
//  `STSheetHost` 在 Duo 族下用「宿主自己的底边 − 键盘顶边」算；`height` 的意思与时机一字不变，手机只读 `height`。
//

import SwiftUI
import UIKit

@Observable @MainActor
final class STKeyboard {
    static let shared = STKeyboard()

    /// 键盘盖住屏幕底多高（pt）；0 = 没有键盘（含接了实体键盘、键盘在屏幕外）。
    private(set) var height: CGFloat = 0
    /// 键盘顶边在那块屏的坐标里的 y（`keyboardFrameEnd.minY`）；没有键盘（含接了实体键盘、键盘高 0、收起）= nil。
    /// 只有 Duo 读（`STSheetHost` 按宿主自己的底边算，契约 §4「键盘」）；手机只读 `height`。
    private(set) var top: CGFloat? = nil
    /// 键盘「起完了」（`keyboardDidShow`，升起的动画走完）几次。要在键盘起来之后滚动的页面盯它：键盘还在往上升的那段动画里
    /// 发的滚动请求会被吞掉（UX1 掌柜会话流实测：同一拍、下一拍发的 `scrollTo` 偏移量都纹丝不动，晚 0.5 秒发的才滚得动）。
    private(set) var didShowCount = 0

    @ObservationIgnored nonisolated(unsafe) private var tokens: [NSObjectProtocol] = []

    private init() {
        let center = NotificationCenter.default
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil,
                                         queue: .main) { [weak self] note in
            let end = (note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue ?? .zero
            let duration = Self.duration(note)
            // 通知的 object 是键盘所在的那块屏（iOS 16 起）；拿不到就当键盘贴着屏幕底（maxY = 屏高）。
            let screenHeight = (note.object as? UIScreen)?.bounds.height ?? end.maxY
            let height = max(0, screenHeight - end.minY)
            MainActor.assumeIsolated { self?.set(height, top: height > 0 ? end.minY : nil, duration: duration, why: "change \(end)") }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil,
                                         queue: .main) { [weak self] note in
            let duration = Self.duration(note)
            MainActor.assumeIsolated { self?.set(0, top: nil, duration: duration, why: "hide") }
        })
        tokens.append(center.addObserver(forName: UIResponder.keyboardDidShowNotification, object: nil,
                                         queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didShowCount &+= 1 }
        })
    }

    nonisolated private static func duration(_ note: Notification) -> Double {
        (note.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? NSNumber)?.doubleValue ?? 0.25
    }

    /// 跟着键盘自己的动画时长走（通知里给的；收起时也一样），面板和键盘一起动。
    /// 高和顶边在同一个 `withAnimation` 里一起设；两样都没变就直接返回（原来 `guard value != height` 的意思）。
    private func set(_ value: CGFloat, top newTop: CGFloat?, duration: Double, why: String) {
        #if DEBUG
        Self.debugLog("\(why) → height \(value) top \(newTop.map { "\($0)" } ?? "nil")（was \(height)）")
        #endif
        guard value != height || newTop != top else { return }
        withAnimation(.easeOut(duration: max(0.01, duration))) { height = value; top = newTop }
    }

    #if DEBUG
    /// 实拍用（只在 DEBUG）：启动参数 `-v7FakeKeyboard <pt>` = 假装键盘起来了这么高（从屏幕底量）。
    /// 实拍脚本点不到输入框、弹不出真键盘；用它看「键盘起来时弹层摆在哪」。宿主会在那一截画一块灰色示意。
    static let fakeHeight: CGFloat? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-v7FakeKeyboard"), i + 1 < a.count,
              let v = Double(a[i + 1]), v > 0 else { return nil }
        return CGFloat(v)
    }()

    /// 调试（只在 DEBUG）：启动参数 `-v7KeyboardLog <文件>` 把每次键盘通知记一行（模拟器里写宿主机的路径）。
    private static let logPath: String? = {
        let a = ProcessInfo.processInfo.arguments
        guard let i = a.firstIndex(of: "-v7KeyboardLog"), i + 1 < a.count else { return nil }
        return a[i + 1]
    }()

    static func debugLog(_ line: String) {
        guard let logPath else { return }
        let text = "\(Date().timeIntervalSince1970) \(line)\n"
        if let h = FileHandle(forWritingAtPath: logPath) {
            h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close()
        } else {
            FileManager.default.createFile(atPath: logPath, contents: Data(text.utf8))
        }
    }
    #endif
}

/// 弹层被键盘盖住的高度（`STSheetHost` 设给里面的面板；0 = 没有键盘）。`STBottomSheet` 读它把底边距撑到键盘顶。
struct STKeyboardOverlapKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var stKeyboardOverlap: CGFloat {
        get { self[STKeyboardOverlapKey.self] }
        set { self[STKeyboardOverlapKey.self] = newValue }
    }
}

// duo-hub.swift —— 在后台按 Device Hub 窗口里设备下面那一排钮（合上 / 半开 / 打开 / 向右转），不抢前台、不动鼠标。
// D0（docs/v7/duo/UNITS.md）。走的是 Apple 公开文档说的那条路：设备外壳下面的姿态钮（Xcode 文档「Interacting with your app in Device Hub」）；
// 按法是 macOS 无障碍接口的 AXPress（和 VoiceOver 按钮一样），不往模拟器里注入任何东西。
//
// 编译：duo-pose.sh 第一次用时 `swiftc -O` 编到 ~/Library/Caches/v7-duo/duo-hub（源文件比它新就重编）。
// 用法：duo-hub check                 能不能摸到 Device Hub 里那台 Duo 的窗口
//       duo-hub list                  印出窗口标题和设备下面那一排钮（AXDescription），亮着的那颗后面标 [on]
//       duo-hub pose                  印出现在亮着的姿态钮：Closed / Partially Open / Open（读回用）
//       duo-hub press "<钮名>"        按一颗（钮名就是 list 印出来的：Closed / Partially Open / Open / Rotate Right / Home …）
// 「亮着」怎么认（2026-11-13 实测）：三颗姿态钮的 AXAttributedDescription 里 AXForegroundColor 不同 —— 当前姿态那颗是强调蓝
//   (0, 0.478, 1, 1)，另外两颗是 (0, 0, 0, 0.847)。这是 Device Hub 画钮的颜色，不是文档承诺的接口，换版本可能变：读不出就印 unknown、exit 5。
// 窗口怎么认：标题里有 DUO_HUB_TITLE（默认 "iPhone Duo"）的 AXStandardWindow。
// exit：0 成；2 参数；3 Device Hub 没开；4 摸不到窗口（屏幕锁着 / 窗口在台前调度的侧栏里 / 被关了）；5 找不到这颗钮；6 按了报错；
//       7 本进程没有辅助功能权限。
// ⚠️ 实测（2026-11-13）：屏幕锁着、或 Device Hub 的窗口不在台前调度当前那一组里，AX 拿不到它的窗口（AXWindows 里只有 App 自己），这时只能退出 4，
//    别去把 Device Hub 叫到前台（用户在用这台 Mac）。

import AppKit
import ApplicationServices

let args = Array(CommandLine.arguments.dropFirst())
let titleNeedle = ProcessInfo.processInfo.environment["DUO_HUB_TITLE"] ?? "iPhone Duo"

func fail(_ code: Int32, _ msg: String) -> Never {
    FileHandle.standardError.write(("duo-hub: " + msg + "\n").data(using: .utf8)!)
    exit(code)
}

guard let cmd = args.first, ["check", "list", "pose", "press"].contains(cmd) else { fail(2, "用法：duo-hub check | list | pose | press \"<钮名>\"") }
if cmd == "press" && args.count < 2 { fail(2, "press 要给钮名") }
guard AXIsProcessTrusted() else { fail(7, "没有辅助功能权限（系统设置 › 隐私与安全性 › 辅助功能）") }
guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Devices").first else { fail(3, "Device Hub 没开") }

let axApp = AXUIElementCreateApplication(app.processIdentifier)
AXUIElementSetMessagingTimeout(axApp, 5)

func attr(_ e: AXUIElement, _ n: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func str(_ e: AXUIElement, _ n: String) -> String { (attr(e, n) as? String) ?? "" }
func kids(_ e: AXUIElement) -> [AXUIElement] { (attr(e, "AXChildren") as? [AXUIElement]) ?? [] }

// 1) 窗口
let windows = ((attr(axApp, "AXWindows") as? [AXUIElement]) ?? []).filter { str($0, "AXRole") == "AXWindow" }
guard let window = windows.first(where: { str($0, "AXTitle").contains(titleNeedle) }) else {
    let titles = windows.map { str($0, "AXTitle") }
    fail(4, "摸不到标题含「\(titleNeedle)」的窗口（AX 看到的窗口：\(titles)）。屏幕锁着、窗口在台前调度侧栏里、或窗口被关了都会这样")
}

// 2) 设备下面那一排钮：广度优先找 AXButton，不进 iOS 屏幕内容（subrole iOSContentGroup，里面是模拟器屏上的整棵树）、不进侧栏列表（AXScrollArea）
var buttons: [(desc: String, el: AXUIElement)] = []
var queue: [(AXUIElement, Int)] = [(window, 0)]
while queue.isEmpty == false {
    let (e, depth) = queue.removeFirst()
    for k in kids(e) {
        let role = str(k, "AXRole"), sub = str(k, "AXSubrole")
        if role == "AXButton" {
            let d = str(k, "AXDescription")
            if d.isEmpty == false { buttons.append((d, k)) }
            continue
        }
        if sub == "iOSContentGroup" || role == "AXScrollArea" || role == "AXToolbar" || role == "AXMenuBar" { continue }
        if depth < 8 && (role == "AXGroup" || role == "AXSplitGroup") { queue.append((k, depth + 1)) }
    }
}

/// 钮上的字是不是强调色（蓝分量高、不透明、红绿低）：Device Hub 用它标当前姿态。
func isHighlighted(_ e: AXUIElement) -> Bool {
    guard let s = attr(e, "AXAttributedDescription") as? NSAttributedString, s.length > 0 else { return false }
    guard let raw = s.attribute(NSAttributedString.Key("AXForegroundColor"), at: 0, effectiveRange: nil) else { return false }
    guard CFGetTypeID(raw as CFTypeRef) == CGColor.typeID else { return false }
    let c = (raw as! CGColor).components ?? []
    guard c.count >= 4 else { return false }
    return c[2] > 0.8 && c[0] < 0.3 && c[3] > 0.95
}
let poseNames = ["Closed", "Partially Open", "Open"]

switch cmd {
case "check":
    print("ok window=\"\(str(window, "AXTitle"))\" buttons=\(buttons.count)")
case "list":
    print("window: \(str(window, "AXTitle"))")
    for b in buttons { print("  button: \(b.desc)\(isHighlighted(b.el) ? " [on]" : "")") }
case "pose":
    let on = buttons.filter { poseNames.contains($0.desc) && isHighlighted($0.el) }.map(\.desc)
    guard on.count == 1 else { print("unknown"); fail(5, "读不出当前姿态（亮着的姿态钮：\(on)）") }
    print(on[0])
default:
    let want = args[1]
    guard let b = buttons.first(where: { $0.desc == want }) else {
        fail(5, "找不到「\(want)」；有的是：\(buttons.map(\.desc))")
    }
    let r = AXUIElementPerformAction(b.el, "AXPress" as CFString)
    guard r == .success else { fail(6, "AXPress「\(want)」失败：AXError \(r.rawValue)") }
    print("pressed \(want)")
}
exit(0)

//
//  STPostureGate.swift
//  finance · V7 / Shell / Duo（iPhone Duo 适配 第 ③ 轮 · 探针的闸，契约 docs/v7/duo/CONTRACT.md §13.13）
//
//  只回答一件事：**这个场景要不要装姿态探针**（`STPostureProbeWindow` 的那个看不见的窗口和里面的 `STPostureProbe`）。
//  族（手机 / Duo）和样子仍然只由探针读数定（契约 §2.2、§2.3）：闸说「装」之后由读数定，闸说「不装」= 这台一直是手机。
//  第 ⑤ 轮起读数里多了一样尺寸类别：regular 且场景短边 ≥ 640 也算 Duo，并在折痕来之前先猜上下两格（`STPostureRules.wideRegular`、契约 §15.1）；闸本身没变。
//
//  读什么：**场景级**的两样特征，`UIWindowScene.traitCollection` 上的 `verticalBarEdge`（27.1 起）和 `horizontalSizeClass`。
//    · 不读屏幕的：`scene.screen.traitCollection` 上 Duo 外屏的 `verticalBarEdge` 是 unspecified（实测），只有场景 / 窗口那一层才给 trailing；
//    · 不在 `App.init` 里读：那时没有场景、`UIScreen.main` 的尺寸类别还是 unspecified。
//  什么时候读：`STPostureProbeWindow.attach(to:)` 里、装之前那一刻（场景连上时和变成前台时各会走一次，装上之前每次都读）。
//
//  判据（`shouldInstall`）：`barEdge != .unspecified || horizontalSizeClass != .compact` 就装；**只有明确读到「compact 且没有竖条」才不装**。
//  尺寸类别还是 unspecified 也算装（宁可装：装了而读数里竖条、折痕、铰链、「regular 且短边 ≥ 640」一样都没有，族仍是手机 = 今天的行为；
//  第 ⑤ 轮的短边闸就是为这一条加的：iPad 兼容窗口、Mac 这类没量过的宿主就算报 regular，短边不够也照旧是手机）。
//
//  实测（2026-12-10，Xcode 27.2 模拟器，每台各 1 趟装完启动的 + 5 趟冷启动，24 趟读数一致；在场景连上那一刻和装探针那一刻读）：
//    普通 iPhone（17 Pro 402 × 874、16 393 × 852、SE 375 × 667）：`horizontalSizeClass = compact`、`verticalBarEdge = unspecified`；
//    iPhone Duo 合着（外屏 466 × 678）：`compact`、`verticalBarEdge = trailing`。
//  没量到（要所有者在场、能按 Device Hub 才摆得出姿态）：打开的大屏横 / 竖、半开、分屏的冷启动。依据只有调查报告读头文件和窗口级旧实测的推断：
//    大屏横 / 竖 `horizontalSizeClass = regular`；分屏 `compact` + 竖条在 leading / trailing；头文件写明没有竖条的硬件 `verticalBarEdge` 恒为 unspecified。
//  这几格在契约 §13.11 「没验」里，第 ④ 轮要量。
//
//  27.1 之前：`attach` 第一句就退出（探针是 27.1 的接口），这里不会被走到；`reading(of:)` 在 27.1 以前读不到竖条，按 unspecified 给（⇒ 不装，和今天 27.0 上一样）。
//

import SwiftUI
import UIKit

/// 场景级 `verticalBarEdge` 的镜像（`UIVerticalBarEdge` 是 27.1 的类型，这里不沾可用性标注，测试好喂）。
enum STSceneBarEdge: Equatable {
    case unspecified
    case leading
    case trailing
    /// 系统以后加的边：不是 unspecified ⇒ 当作有竖条。
    case other
}

/// 闸读的两样。
struct STPostureGateReading: Equatable {
    var barEdge: STSceneBarEdge
    var horizontalSizeClass: UIUserInterfaceSizeClass

    /// 实测的普通 iPhone：compact、没有竖条。
    static let phone = STPostureGateReading(barEdge: .unspecified, horizontalSizeClass: .compact)
}

enum STPostureGate {

    /// 要不要装探针。纯函数。
    /// `(unspecified, compact)` 不装；有竖条（leading / trailing / 以后的边）、或尺寸类别不是 compact（regular、还没定）都装。
    static func shouldInstall(barEdge: STSceneBarEdge, horizontalSizeClass: UIUserInterfaceSizeClass) -> Bool {
        barEdge != .unspecified || horizontalSizeClass != .compact
    }

    static func shouldInstall(_ reading: STPostureGateReading) -> Bool {
        shouldInstall(barEdge: reading.barEdge, horizontalSizeClass: reading.horizontalSizeClass)
    }

    /// 读这个场景此刻的两样（场景的特征集合，不是屏幕的、也不是哪个窗口的）。
    @MainActor
    static func reading(of scene: UIWindowScene) -> STPostureGateReading {
        let traits = scene.traitCollection
        return STPostureGateReading(barEdge: barEdge(of: traits), horizontalSizeClass: traits.horizontalSizeClass)
    }

    private static func barEdge(of traits: UITraitCollection) -> STSceneBarEdge {
        guard #available(iOS 27.1, *) else { return .unspecified }
        switch traits.verticalBarEdge {
        case .unspecified: return .unspecified
        case .leading: return .leading
        case .trailing: return .trailing
        @unknown default: return .other
        }
    }
}

//
//  AIReadiness.swift
//  finance
//
//  「这台设备到底能不能用极速记账」——**提前**问一次的地方。
//
//  为什么要有这个文件：`SystemLanguageModel.default.availability` 在整个仓库里
//  原本只有一处被读（`TransactionAIAnalyzer.checkModelAvailability`），而且是在
//  OCR 跑完之后才跑。于是设备不支持 Apple Intelligence 的人会把快捷指令那套
//  「搭指令 → 分享 → 拷 iCloud 链接 → 粘回来 → 加进控制中心」全部走完，
//  站在收银台前按下控件，才在快捷指令的红色横幅里读到一句「当前设备不支持」。
//  这个 enum 让教程页 / 快捷指令设置页能在**用户动手之前**问同一个问题。
//
//  ⚠️ **判定逻辑零新增。** 四个 case 与 `checkModelAvailability` 的四个分支
//     一一对应，这里只做「读一次 availability，翻译成 UI 用得上的四态」。
//     真正的拦截仍然在 `checkModelAvailability`（那才是执行路径上的守门人）——
//     本文件是**提前告知**，不是权限门，两边永远不许给出不同的答案。
//

import Foundation
import FoundationModels

/// 端侧模型的四种就绪状态。与 `TransactionAIAnalyzer.checkModelAvailability`
/// 抛出的四种 `LedgerIntentError` 一一对应。
enum AIReadiness: Equatable {
    /// 模型可用，极速记账整条链路能跑。
    case ready

    /// 设备支持，但 Apple 智能没开（或开了、语言不对）。
    ///
    /// ⚠️ **`UnavailableReason` 只有三个 case，没有 `regionNotSupported`。**
    /// （iOS 26.5 与 27.0 SDK 的 `FoundationModels.swiftinterface` 均为这三支：
    ///  `deviceNotEligible` / `appleIntelligenceNotEnabled` / `modelNotReady`。）
    /// 地区或语言不受支持**表现成** `appleIntelligenceNotEnabled` —— 系统不会
    /// 单独告诉你是哪一种。所以这一态的文案必须同时引导两件事：
    ///   ① 去「设置 → Apple 智能与 Siri」把它**打开**；
    ///   ② 如果发现它已经是开着的，把 **Siri 的语言**改成受支持的语言。
    /// Apple 智能的门控看的是 **Siri 语言**，不是系统语言 —— 只说「去打开」
    /// 会让语言不对的人反复去打一个本来就开着的开关，然后认定这 App 坏了。
    case notEnabled

    /// 硬件就不支持（Apple 智能要 iPhone 15 Pro 及以上）。
    /// 这条路对他**永久**关闭 —— 别再请他去付那 2 分钟的快捷指令配置。
    case deviceUnsupported

    /// 开了，模型还在下载 / 准备。什么设置都不用改，等就行。
    case modelDownloading

    /// 读一次系统状态。
    ///
    /// 在 SwiftUI 的 body 里读是**有意的**：`SystemLanguageModel` 是
    /// `@Observable` 的，body 里读到 `availability` 就建立了依赖 ——
    /// 模型下载完成时那张体检卡会自己从「正在下载」翻成「可以用」，
    /// 不需要任何轮询或通知。
    static var current: AIReadiness {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .ready
        case .unavailable(let reason):
            // ⚠️ 分成内外两层 switch 不是啰嗦：`Availability` 是 @frozen 而
            // `UnavailableReason` **不是**，把它摊平写成 `case .unavailable(.xxx)`
            // 三条并列，编译器会要求处理未知值、留下一条 warning。
            switch reason {
            case .deviceNotEligible:            return .deviceUnsupported
            case .appleIntelligenceNotEnabled:  return .notEnabled
            case .modelNotReady:                return .modelDownloading
            // 苹果以后新增的原因：按「设备本身没问题、去设置里看看」处理。
            // 这是四态里最不容易把人引到死路上的一个 —— 绝不能猜成
            // deviceUnsupported，那等于凭一个没见过的枚举值劝人放弃整个功能。
            @unknown default:                   return .notEnabled
            }
        }
    }

    /// ⭐ **第二个读点：`contentTagging` 实例**（2026-08-17 轮 R-C，kickoff 订正⑮）。
    ///
    /// ⚠️ 上面那条「两边永远不许给出不同的答案」的碑说的是 **`.default` 这一个实例的
    /// 两个读者**（本文件 vs `checkModelAvailability`）。`SystemLanguageModel(useCase:
    /// .contentTagging)` 是**另一个实例**，它的 availability 与 `.default` 可能独立 ——
    /// 所以这里**必须**单独查一次，⛔ 不许拿 `current` 的答案代替它。
    /// 本机 2026-08-17 实测两者同为 `.available`，但那是**观测值不是契约**：
    /// `scripts/ailab` 的环境戳把两个实例分开记，就是给它们哪天分家用的。
    ///
    /// 消费方是 `AssistantRouter`（域内信号的第二个来源）。⚠️ 它不可用时路由**不塌**：
    /// 域外闸门还有代码词表与金额句式两条，只是召回降一档。所以这一态**不该**让
    /// 「记账助手」整页降级 —— 页面的门控看的仍然是 `current`。
    static var contentTagging: AIReadiness {
        switch SystemLanguageModel(useCase: .contentTagging).availability {
        case .available:
            return .ready
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:            return .deviceUnsupported
            case .appleIntelligenceNotEnabled:  return .notEnabled
            case .modelNotReady:                return .modelDownloading
            @unknown default:                   return .notEnabled
            }
        }
    }

    /// 极速记账这条链路现在能不能跑。
    var isReady: Bool { self == .ready }

    /// 这台设备**永远**跑不了 —— 用来决定要不要把「先花 2 分钟设置」整块藏掉。
    /// 与 `!isReady` 的区别：没开 / 正在下载都是能救的，只有这一态是死路。
    var isPermanentlyUnavailable: Bool { self == .deviceUnsupported }
}

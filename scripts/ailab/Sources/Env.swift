//
//  Env.swift — 环境戳
//
//  golden 文件头部那几行 `#` 注释就出自这里。它回答的是「这份 golden 是在什么机器、
//  什么 OS、什么模型状态下录的」——⚠️ 换一台 Mac / 升一次系统，结果本来就可能不同，
//  没有环境戳的 golden 是一份**看不出为什么红**的 golden。
//
//  ⚠️⚠️ `SystemLanguageModel.availability` 会谎报（PROJECT.md §0 坑：真机上 `.available`
//  但 respond() 直接抛 modelcatalog 无资源）。所以这里除了打印两个实例的 availability，
//  还**真的调一次 respond()**，把结果一起记进环境戳 —— 唯一算数的判据是那一次真调用。
//
//  订正⑮：`contentTagging` 是**另一个 SystemLanguageModel 实例**，可用性可能与
//  `.default` 独立。这里两个都查、都记，谁将来分家一眼看得出来。
//

import Foundation
import FoundationModels

// Build metadata is supplied only after the simulator wrapper verifies its build record.
struct LabHostMetadata: Codable {
    let sdkVersion: String
    let swiftVersion: String
    let architecture: String
}

struct LabEnvironment {
    var osProduct = "?"
    var osBuild = "?"
    var macSDK = "?"
    var swiftVersion = "?"
    var defaultAvailability = "?"
    var contentTaggingAvailability = "?"
    var smokeRespond = "?"
    var hostArch = "?"

    /// golden 头部的 `#` 注释块（diff 时被忽略，只作证据）。
    var stampLines: [String] {
#if os(macOS)
        let platform = [
            "# macOS            : \(osProduct) (\(osBuild)), \(hostArch)",
            "# macOS SDK        : \(macSDK)",
        ]
#else
        let platform = [
            "# iOS simulator    : \(osProduct) (\(osBuild)), \(hostArch)",
            "# iOS simulator SDK: \(macSDK)",
        ]
#endif
        return platform + [
            "# swift            : \(swiftVersion)",
            "# model .default   : \(defaultAvailability)",
            "# model .tagging   : \(contentTaggingAvailability)",
            "# respond() smoke  : \(smokeRespond)",
            // ⭐ 参数取的是**生产常量**（`AssistantModelOptions`，由 run.sh 源级编译进来）——
            //    评测台自己再写一份就是「一个判据两个副本」。
            "# options          : temperature=\(Int(AssistantModelOptions.temperature)), maximumResponseTokens=\(AssistantModelOptions.maxResponseTokens)",
        ]
    }

    static func capture(metadata: LabHostMetadata? = nil) async -> LabEnvironment {
        var env = LabEnvironment()
#if os(macOS)
        env.osProduct = shell("/usr/bin/sw_vers", ["-productVersion"])
        env.osBuild = shell("/usr/bin/sw_vers", ["-buildVersion"])
        env.macSDK = shell("/usr/bin/xcrun", ["--sdk", "macosx", "--show-sdk-version"])
        env.swiftVersion = shell("/usr/bin/xcrun", ["swiftc", "--version"])
            .split(separator: "\n").first.map(String.init) ?? "?"
        env.hostArch = shell("/usr/bin/uname", ["-m"])
#else
        // Actual runtime observation; do not call the Mac host's sw_vers from iOS.
        env.osProduct = ProcessInfo.processInfo.operatingSystemVersionString
        env.osBuild = "runtime observation above"
        env.macSDK = metadata?.sdkVersion ?? "unknown (missing verified build metadata)"
        env.swiftVersion = metadata?.swiftVersion ?? "unknown (missing verified build metadata)"
        env.hostArch = metadata?.architecture ?? "unknown"
#endif

        env.defaultAvailability = describe(SystemLanguageModel.default.availability)
        env.contentTaggingAvailability =
            describe(SystemLanguageModel(useCase: .contentTagging).availability)

        // ⚠️ 唯一算数的判据：真的问一句。
        do {
            let session = LanguageModelSession()
            let reply = try await session.respond(
                to: "Reply with exactly: ok",
                options: GenerationOptions(temperature: 0, maximumResponseTokens: 8))
            env.smokeRespond = "OK (\(Lab.sanitize(reply.content)))"
        } catch {
            env.smokeRespond = "FAILED (\(Lab.sanitize(String(describing: error))))"
        }
        return env
    }

    static func describe(_ a: SystemLanguageModel.Availability) -> String {
        switch a {
        case .available: return "available"
        case .unavailable(.deviceNotEligible): return "unavailable(deviceNotEligible)"
        case .unavailable(.appleIntelligenceNotEnabled): return "unavailable(appleIntelligenceNotEnabled)"
        case .unavailable(.modelNotReady): return "unavailable(modelNotReady)"
        case .unavailable(let other): return "unavailable(\(String(describing: other)))"
        }
    }

#if os(macOS)
    private static func shell(_ launchPath: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "?" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "?"
    }
#endif
}

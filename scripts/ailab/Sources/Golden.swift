//
//  Golden.swift — golden 文件的写入与比对
//
//  格式：`#` 开头的行是**环境戳与出处**，比对时整行忽略；其余行是 body，**逐字节比**。
//  为什么这么切：换 Mac / 升 OS 本来就可能换答案，把环境戳算进 diff 会让门天天红成噪音；
//  但环境戳又必须在文件里 —— 门红的时候第一个要回答的问题就是「上一次是在什么机器上录的」。
//  环境漂移不判红，只在报告里打一行 ENV-DRIFT 警告。
//

import Foundation

enum Golden {

    static func path(root: URL, probeId: String) -> URL {
        root.appendingPathComponent("golden/\(probeId).txt")
    }

    static func render(_ result: ProbeResult, env: LabEnvironment, recorded: String) -> String {
        var lines: [String] = []
        lines.append("# ailab golden · \(result.id) · \(result.title)")
        lines.append("# recorded         : \(recorded)")
        lines += env.stampLines
        lines.append("# ⚠️ `#` 行不进 diff（环境戳）；其余行逐字节比。重录：scripts/ailab/run.sh --update-golden")
        lines += result.body
        return lines.joined(separator: "\n") + "\n"
    }

    /// 取 body：丢掉 `#` 注释行；文件末尾那个换行产生的空串也丢掉
    /// （render 收尾补了 "\n"，不丢就会凭空多出一行 `<缺行>` 差异）。
    static func body(of text: String) -> [String] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        return lines.filter { !$0.hasPrefix("#") }
    }

    /// 读旧 golden 的环境戳（用于 ENV-DRIFT 警告）。
    static func storedStamp(of text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { $0.hasPrefix("# macOS") || $0.hasPrefix("# iOS simulator") || $0.hasPrefix("# model") || $0.hasPrefix("# swift") || $0.hasPrefix("# respond") }
    }

    struct Comparison {
        let matched: Bool
        let missingGolden: Bool
        /// 前若干条差异，形如 (行号, golden, 实测)
        let diffs: [(Int, String, String)]
    }

    static func compare(result: ProbeResult, root: URL) -> Comparison {
        let url = path(root: root, probeId: result.id)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return Comparison(matched: false, missingGolden: true, diffs: [])
        }
        let old = body(of: text)
        let new = result.body
        var diffs: [(Int, String, String)] = []
        let n = max(old.count, new.count)
        for i in 0..<n {
            let a = i < old.count ? old[i] : "<缺行>"
            let b = i < new.count ? new[i] : "<缺行>"
            if a != b { diffs.append((i + 1, a, b)) }
        }
        return Comparison(matched: diffs.isEmpty, missingGolden: false, diffs: diffs)
    }

    static func write(result: ProbeResult, root: URL, env: LabEnvironment, recorded: String) throws {
        let url = path(root: root, probeId: result.id)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try render(result, env: env, recorded: recorded).write(to: url, atomically: true, encoding: .utf8)
    }

    static func envDrift(result: ProbeResult, root: URL, env: LabEnvironment) -> [String] {
        let url = path(root: root, probeId: result.id)
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let old = Set(storedStamp(of: text))
        let now = Set(env.stampLines.filter {
            $0.hasPrefix("# macOS") || $0.hasPrefix("# iOS simulator") || $0.hasPrefix("# model") || $0.hasPrefix("# swift") || $0.hasPrefix("# respond")
        })
        return now.subtracting(old).sorted()
    }
}

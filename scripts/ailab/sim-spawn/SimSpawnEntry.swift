// Spawn entry for the iOS 27 simulator (`xcrun simctl spawn <udid> <bin> --root <copy of scripts/ailab> …`).
// Same runner, arguments, probes and golden comparison as the macOS CLI; only the entry differs.
// Compile recipe and why this route exists: README.md next to this file.
// ⚠️ Needs `AILabRunner` / `LabHostMetadata` (scripts/ailab/Sources since f62bf951). Older benches such as
//    dda841ee (the D-31 control) have neither — they were built with their own `@main`, not with this file.
import Foundation

#if !os(macOS)
@main
struct AILabSimSpawn {
    static func main() async {
        let meta = LabHostMetadata(sdkVersion: "iphonesimulator 27.2 (simctl spawn)",
                                   swiftVersion: "Xcode 27.2 default toolchain",
                                   architecture: "arm64")
        let outcome = await AILabRunner.run(
            arguments: Array(CommandLine.arguments.dropFirst()),
            defaultRoot: URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
            metadata: meta)
        exit(outcome.status)
    }
}
#endif

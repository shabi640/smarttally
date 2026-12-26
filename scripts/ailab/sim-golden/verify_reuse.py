#!/usr/bin/env python3
"""Mechanical, reversible entry/platform adaptation; no probe or judging copy."""
import argparse
import difflib
import hashlib
import json
from pathlib import Path
import subprocess

BASE = '7ab8681752abec63ea95d2d24c68494be92b61a5'
PRODUCTION = ['finance/Services/' + n + '.swift' for n in (
    'AssistantLexiconL10n', 'AssistantRouter', 'AssistantDeltaSchema',
    'LedgerQuerySchema', 'LedgerEditSchema', 'LedgerSentenceSchema',
    'AssistantThread', 'AmountFieldText', 'MoneyRounding')]
CORPUS = ['scripts/ailab/corpus/' + n + '.json' for n in (
    'delta-config', 'out-of-scope', 'intent-route', 'capability-route',
    'ledger-query', 'ledger-edit', 'ledger-sentence', 'thread-multiturn')]
GOLDEN = ['scripts/ailab/golden/P%d.txt' % i for i in range(1, 11)]
CANONICAL = ['scripts/ailab/Sources/' + n + '.swift' for n in (
    'Main', 'Env', 'Golden', 'Lab', 'Corpus', 'Probes')]


def replace_once(text, old, new):
    if text.count(old) != 1:
        raise ValueError('mechanical anchor is not unique: ' + repr(old[:100]))
    return text.replace(old, new, 1)


def main_adapter(old):
    text = replace_once(old, '@main\nstruct AILab {', '''struct AILabOutcome {
    let status: Int32
    let results: [ProbeResult]
    let comparisons: [String: Golden.Comparison]
    let environment: LabEnvironment?

    static func stopped(_ status: Int32, environment: LabEnvironment? = nil) -> AILabOutcome {
        AILabOutcome(status: status, results: [], comparisons: [:], environment: environment)
    }
}

struct AILabRunner {
    // The anchor comes from this canonical source, never the external test entry.
    static let canonicalSourceFile = #filePath''')
    text = replace_once(text, '    static func main() async {\n        var root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)', '''    static func run(arguments: [String], defaultRoot: URL,
                    metadata: LabHostMetadata? = nil) async -> AILabOutcome {
        var root = defaultRoot''')
    text = replace_once(text, 'CommandLine.arguments.dropFirst().makeIterator()', 'arguments.makeIterator()')
    for status in (0, 2, 3):
        text = text.replace('exit(%d)' % status, 'return .stopped(%d)' % status)
    text = replace_once(text, 'return .stopped(3)', 'return .stopped(3, environment: env)')
    text = replace_once(text, 'await LabEnvironment.capture()', 'await LabEnvironment.capture(metadata: metadata)')
    text = replace_once(text, '        var failed = 0\n', '        var failed = 0\n        var comparisons: [String: Golden.Comparison] = [:]\n')
    text = replace_once(text, '                let cmp = Golden.compare(result: r, root: root)\n', '                let cmp = Golden.compare(result: r, root: root)\n                comparisons[r.id] = cmp\n')
    text = replace_once(text, '        exit(failed == 0 ? 0 : 1)', '''        return AILabOutcome(status: failed == 0 ? 0 : 1, results: results,
                            comparisons: comparisons, environment: env)''')
    text += '''
#if os(macOS)
@main
struct AILab {
    static func main() async {
        let outcome = await AILabRunner.run(
            arguments: Array(CommandLine.arguments.dropFirst()),
            defaultRoot: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
        exit(outcome.status)
    }
}
#endif
'''
    return text


def env_adapter(old):
    text = replace_once(old, 'struct LabEnvironment {', '''// Build metadata is supplied only after the simulator wrapper verifies its build record.
struct LabHostMetadata: Codable {
    let sdkVersion: String
    let swiftVersion: String
    let architecture: String
}

struct LabEnvironment {''')
    text = replace_once(text, '''    var stampLines: [String] {
        [
            "# macOS            : \\(osProduct) (\\(osBuild)), \\(hostArch)",
            "# macOS SDK        : \\(macSDK)",''', '''    var stampLines: [String] {
#if os(macOS)
        let platform = [
            "# macOS            : \\(osProduct) (\\(osBuild)), \\(hostArch)",
            "# macOS SDK        : \\(macSDK)",
        ]
#else
        let platform = [
            "# iOS simulator    : \\(osProduct) (\\(osBuild)), \\(hostArch)",
            "# iOS simulator SDK: \\(macSDK)",
        ]
#endif
        return platform + [''')
    text = replace_once(text, 'static func capture() async -> LabEnvironment', 'static func capture(metadata: LabHostMetadata? = nil) async -> LabEnvironment')
    start = '        env.osProduct = shell('
    a = text.index(start)
    b = text.index('\n\n        env.defaultAvailability', a)
    original_metadata = text[a:b]
    text = text[:a] + '#if os(macOS)\n' + original_metadata + '''
#else
        // Actual runtime observation; do not call the Mac host's sw_vers from iOS.
        env.osProduct = ProcessInfo.processInfo.operatingSystemVersionString
        env.osBuild = "runtime observation above"
        env.macSDK = metadata?.sdkVersion ?? "unknown (missing verified build metadata)"
        env.swiftVersion = metadata?.swiftVersion ?? "unknown (missing verified build metadata)"
        env.hostArch = metadata?.architecture ?? "unknown"
#endif''' + text[b:]
    text = replace_once(text, '    private static func shell(', '#if os(macOS)\n    private static func shell(')
    text = text.rstrip()[:-1] + '#endif\n}\n'
    return text


def golden_adapter(old):
    old_filter = '$0.hasPrefix("# macOS") || $0.hasPrefix("# model") || $0.hasPrefix("# swift") || $0.hasPrefix("# respond")'
    if old.count(old_filter) != 2:
        raise ValueError('Golden environment-only anchors changed')
    return old.replace(old_filter, '$0.hasPrefix("# macOS") || $0.hasPrefix("# iOS simulator") || $0.hasPrefix("# model") || $0.hasPrefix("# swift") || $0.hasPrefix("# respond")')



BACKEND_DISPATCH = '# Explicit backend dispatch; no automatic Mac-to-simulator fallback.\nAILAB_BACKEND=macos\nAILAB_FORWARDED=()\nwhile [[ $# -gt 0 ]]; do\n  case "$1" in\n    --backend)\n      if [[ $# -lt 2 ]]; then echo "缺 --backend 值" >&2; exit 2; fi\n      AILAB_BACKEND="$2"; shift 2 ;;\n    *) AILAB_FORWARDED+=("$1"); shift ;;\n  esac\ndone\nset -- ${AILAB_FORWARDED[@]+"${AILAB_FORWARDED[@]}"}\ncase "$AILAB_BACKEND" in\n  macos) ;;\n  ios-simulator)\n    exec "${AILAB_PYTHON:-python3}" "$ROOT/sim-golden/backend.py" run -- "$@" ;;\n  *) echo "未知 ailab backend: $AILAB_BACKEND" >&2; exit 2 ;;\nesac\n\n'


def run_adapter(old):
    return replace_once(old, 'BUILD="$ROOT/.build"', BACKEND_DISPATCH + 'BUILD="$ROOT/.build"')

def old_bytes(root, relative):
    return subprocess.check_output(['git', '--no-replace-objects', 'show', BASE + ':' + relative], cwd=root)


def check(root, generate=False, git_root=None):
    transforms = {'Main': main_adapter, 'Env': env_adapter, 'Golden': golden_adapter}
    record = {'base': BASE, 'kind': 'mechanical source reuse, not compilation/model acceptance', 'files': {}}
    paths = CANONICAL + PRODUCTION + CORPUS + GOLDEN + ['scripts/ailab/run.sh']
    for relative in paths:
        original = old_bytes(git_root or root, relative)
        stem = Path(relative).stem
        fn = run_adapter if relative == 'scripts/ailab/run.sh' else (transforms.get(stem) if relative in CANONICAL else None)
        expected = fn(original.decode()).encode() if fn else original
        path = root / relative
        if generate and fn:
            path.write_bytes(expected)
        actual = path.read_bytes()
        if actual != expected:
            raise ValueError('source reuse mismatch: ' + relative)
        # Reverse only the fixed transform's edits, never a diff derived from the actual candidate.
        before_lines, expected_lines = original.splitlines(keepends=True), expected.splitlines(keepends=True)
        edits = [op for op in difflib.SequenceMatcher(None, before_lines, expected_lines, autojunk=False).get_opcodes() if op[0] != 'equal'] if original != expected else []
        reconstructed_lines = actual.splitlines(keepends=True)
        for _, i1, i2, j1, j2 in reversed(edits):
            if reconstructed_lines[j1:j2] != expected_lines[j1:j2]:
                raise ValueError('inverse edit anchor mismatch: ' + relative)
            reconstructed_lines[j1:j2] = before_lines[i1:i2]
        reconstructed = b''.join(reconstructed_lines)
        if reconstructed != original:
            raise ValueError('inverse reconstruction mismatch: ' + relative)
        record['files'][relative] = {
            'inverse_reconstructed_sha256': hashlib.sha256(reconstructed).hexdigest(),
            'fixed_edit_count': len(edits),
            'original_sha256': hashlib.sha256(original).hexdigest(),
            'actual_sha256': hashlib.sha256(actual).hexdigest(),
            'bytes': len(actual), 'adaptation': stem if fn else 'byte-identical'}
    return record


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[3])
    p.add_argument('--generate', action='store_true', help='one-time entry/platform extraction, never probes/data')
    p.add_argument('--output', type=Path)
    args = p.parse_args()
    result = check(args.root.resolve(), args.generate)
    data = json.dumps(result, ensure_ascii=False, indent=2) + '\n'
    if args.output:
        args.output.write_text(data)
    else:
        print(data)

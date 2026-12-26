#!/usr/bin/env python3
"""Reject direct Foundation String/NSString regex range/replacing calls."""
from pathlib import Path
import argparse
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent / 'regex-audit'))
from swift_calls import regex_calls


def self_test():
    cases = [
        ('s.range(of: p, options: .regularExpression)', 1),
        ('s.range(\n of: p,\n options: [.caseInsensitive,\n .regularExpression])', 1),
        ('s.replacingOccurrences(\n of: p, with: "x)",\n options: .regularExpression)', 1),
        ('(s as NSString).range(of: p, options: .regularExpression)', 1),
        ('let opts = [.regularExpression, .caseInsensitive]\ns.range(of: p, options: opts)', 1),
        ('let opts: String.CompareOptions = [\n .regularExpression,\n .caseInsensitive]\ns.range(\n of: p, options: opts)', 1),
        ('let opts: String.CompareOptions = [.regularExpression]\nlet other = opts\ns.range(of: p, options: other)', 1),
        ('s.range(of: #"options: .regularExpression"#)', 0),
        ('s.range(of: ##"a) .regularExpression"##, options: .caseInsensitive)', 0),
        ('// s.range(of: p, options: .regularExpression)\ns.range(of: p)', 0),
        ('/* nested /* .regularExpression */ s.range(of: p) */', 0),
        ('s.icuRange(of: p, options: .regularExpression)', 0),
        ('s.icuReplacingOccurrences(of: p, with: "", options: .regularExpression)', 0),
        ('s.range(of: f(x: [1, 2]), options: [.regularExpression])', 1),
        ('let x = """\ns.range(of: p, options: .regularExpression)\n"""', 0),
        ('let x = "\\(s.range(of: p, options: .regularExpression))"', 1),
        ('let x = #"\\#(s.range(of: p, options: .regularExpression))"#', 1),
        ('s.range(of: "\\(f(\"literal\"))", options: .regularExpression)', 1),
    ]
    for i, (source, expected) in enumerate(cases, 1):
        actual = len(regex_calls(source))
        if actual != expected:
            raise AssertionError(f'self-test {i}: expected {expected}, got {actual}: {source!r}')
    print(f'self-test: {len(cases)} cases PASS')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, default=Path(__file__).resolve().parents[1])
    args = parser.parse_args()
    self_test()
    failures = []
    sources = {}
    if not (args.root / 'finance').is_dir():
        print('missing App source root: finance/')
        return 1
    for directory in ('finance', 'PayLogWidget', 'PayLogNotificationContent'):
        for path in sorted((args.root / directory).rglob('*.swift')):
            sources[str(path.relative_to(args.root))] = path.read_text()
    # A minimal worktree may omit the two extension roots. Read only sparse
    # tracked blobs from Git; a missing non-sparse source is still a hard error.
    tracked = subprocess.run(['git', '-C', str(args.root), 'ls-files', '-t', '--',
                              'finance', 'PayLogWidget', 'PayLogNotificationContent'],
                             capture_output=True, text=True)
    if tracked.returncode == 0:
        for entry in tracked.stdout.splitlines():
            marker, path = entry.split(' ', 1)
            if not path.endswith('.swift') or path in sources:
                continue
            if marker != 'S':
                failures.append(f'{path}: missing tracked source')
                continue
            blob = subprocess.run(['git', '-C', str(args.root), 'show', ':' + path],
                                  capture_output=True, text=True)
            if blob.returncode:
                failures.append(f'{path}: cannot read sparse tracked source')
            else:
                sources[path] = blob.stdout
    if not sources:
        print('no production Swift sources found')
        return 1
    for path, source in sorted(sources.items()):
        for call in regex_calls(source):
            line = source.count('\n', 0, call.start) + 1
            failures.append(f'{path}:{line}: direct regex {call.name}')
    for failure in failures:
        print(failure)
    print(f'production sources: {len(sources)}; violations: {len(failures)}')
    return 1 if failures else 0


if __name__ == '__main__':
    raise SystemExit(main())

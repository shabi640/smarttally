"""静态接线核对和变异自检；不编译、不运行 Swift。"""
from pathlib import Path
import re


def check(view, digest, bench):
    problems = []
    monthly = digest[digest.index('static func make('):digest.index('static func makeYear(')]
    if not re.search(r'wantsMerchants\s*:\s*false', monthly):
        problems.append('monthly digest no longer explicitly disables merchant ranking')
    if not re.search(r'var merchants\s*:\s*\[MerchantBucket\]\s*=\s*\[\]', digest):
        problems.append('merchant accumulator no longer starts empty')
    if not re.search(r'if wantsMerchants\s*\{\s*merchants\s*=\s*topMerchants', digest):
        problems.append('merchant ranking is not guarded by wantsMerchants')
    if view.count('ReviewRemark.generate(') != 1:
        problems.append('expected exactly one production generation call')
    generation = view[view.index('// AI 短评（R-AD）'):view.index('/// 期次 → 引擎入口')]
    if 'if case .month = route.kind' not in generation or '!isMonthInProgress' not in generation:
        problems.append('generation no longer guarded to a completed month')
    if 'let merchant = final.topMerchants.first?.merchant' not in generation or 'topMerchant: merchant' not in generation:
        problems.append('generation no longer obtains merchant from the monthly digest')
    if bench.count('.init(id: "no-category", category: nil)') != 6:
        problems.append('expected nil-category sample in every language')
    if 'topMerchant: nil, lang: lang' not in bench or '"topMerchant": NSNull()' not in bench:
        problems.append('bench no longer records the production nil merchant input')
    return problems


def main():
    root = Path(__file__).resolve().parents[4]
    view = (root / 'finance/ReviewView.swift').read_text()
    digest = (root / 'finance/Services/ReviewDigest.swift').read_text()
    bench = (Path(__file__).resolve().parent / 'Bench.swift').read_text()
    problems = check(view, digest, bench)
    assert check(view, digest.replace('wantsMerchants: false', 'wantsMerchants: true'), bench)
    assert check(view.replace('if case .month = route.kind', 'if case .year = route.kind'), digest, bench)
    assert check(view, digest, bench.replace('.init(id: "no-category", category: nil)', '.init(id: "not-nil", category: "Bills")', 1))
    print('mutation self-checks: 3 rejected')
    for problem in problems:
        print(problem)
    print('static monthly nil wiring:', 'FAIL' if problems else 'PASS; Swift runtime not run')
    return 1 if problems else 0


if __name__ == '__main__':
    raise SystemExit(main())

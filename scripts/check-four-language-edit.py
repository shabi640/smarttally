#!/usr/bin/env python3
"""四语改账闭集登记与消费者接线机检；只读源码，不运行 Swift。"""
import json
from pathlib import Path
import re
import sys
import argparse

sys.path.insert(0, str(Path(__file__).resolve().parent / 'regex-audit'))
from swift_calls import code_mask

NEW_BLOCKS = ('eTrailingScopeMarkers', 'eDeicticPhrases', 'eMerchantStopwords',
              'eReceiptDeicticWords', 'eLeadingPredicateMarkers', 'eLeadingSubjectPronouns',
              'eReceiptMerchantPatterns', 'eReceiptMerchantGeneric')
STAGED_INCOME_BLOCKS = ('sRefusalIncome', 'sIncomeAmountFollowsPatterns')


def balanced(source, start, opening, closing):
    mask = code_mask(source)
    start = mask.index(opening, start)
    depth = 1
    end = start + 1
    while depth:
        if mask[end] == opening:
            depth += 1
        elif mask[end] == closing:
            depth -= 1
        end += 1
    return start + 1, end - 1


def block(source, name):
    mask = code_mask(source)
    found = re.search(r'\bstatic let ' + re.escape(name) + r'\s*=\s*LexiconBlock\s*\(', mask)
    if not found:
        return None
    start, end = balanced(source, found.start(), '(', ')')
    raw = source[start:end]
    masked = code_mask(raw)
    result = {}
    for lang in ('fr', 'de', 'es', 'pt'):
        field = re.search(r'\b' + lang + r'\s*:\s*\[', masked)
        if field is None:
            result[lang] = []
            continue
        begin, finish = balanced(raw, field.start(), '[', ']')
        literals = []
        code_mask(raw[begin:finish], literals)
        result[lang] = [literal[2:-2] if literal.startswith('#"') else json.loads(literal) for literal in literals]
    return result


def check(root):
    source = (root / 'finance/Services/AssistantLexiconL10n.swift').read_text()
    router = (root / 'finance/Services/AssistantRouter.swift').read_text()
    edit = code_mask((root / 'finance/Services/LedgerEditSchema.swift').read_text())
    entry = code_mask((root / 'finance/Services/EntryEditSchema.swift').read_text())
    begin = source.index('static let allBlocks:')
    a, b = balanced(source, begin, '[', ']')  # 类型签名第一层 [] 之后才是数组值
    a, b = balanced(source, source.index('=', b), '[', ']')
    registry = re.findall(r'\("(\w+)",\s*(\w+)\)', source[a:b])
    count = int(re.search(r'static let blockCount\s*=\s*(\d+)', source).group(1))
    failures = []
    if len(registry) != count or len({name for name, _ in registry}) != count:
        failures.append(f'registry/count mismatch: {len(registry)} / {count}')
    for name in NEW_BLOCKS + STAGED_INCOME_BLOCKS:
        values = block(source, name)
        if values is None:
            failures.append(f'missing block: {name}')
            continue
        if (name, name) not in registry:
            failures.append(f'unregistered block: {name}')
        consumer = entry if name.startswith('eReceiptMerchant') else edit
        if name in NEW_BLOCKS and 'AssistantLexiconL10n.' + name not in consumer:
            failures.append(f'unwired block: {name}')
        for lang, words in values.items():
            keys = [re.sub(r'\s+', '', word).lower().replace('’', "'") for word in words]
            if not words or len(set(keys)) != len(keys) or any(not word or word != word.strip() for word in words):
                failures.append(f'empty/duplicate/whitespace block: {name}.{lang}')
    # AA 新词块必须由保留原话边界的入口消费，不能退回 normalize 子串。
    aa_begin = router.find('if parts.count == 2, parts.contains')
    aa_end = router.find('let needle = AssistantRouterRules.normalize(marker)', aa_begin)
    aa_branch = router[aa_begin:aa_end] if aa_begin >= 0 and aa_end > aa_begin else ''
    for witness in ('(?<![\\p{L}\\p{N}])', '(?![\\p{L}\\p{N}])', 'NSRegularExpression.escapedPattern', 'utterance.icuRange', 'numbers: .icuDecimal'):
        if witness not in aa_branch:
            failures.append('missing AA boundary/ICU witness: ' + witness)
    return failures


def main():
    parser = argparse.ArgumentParser(description="Check four-language edit reader wiring; does not execute Swift.")
    parser.add_argument("root", nargs="?", type=Path, default=Path(__file__).resolve().parents[1])
    root = parser.parse_args().root.resolve()
    failures = check(root)
    for failure in failures:
        print(failure)
    print(f'four-language edit wiring: {len(failures)} failures; Swift behavior unrun')
    return 1 if failures else 0


if __name__ == '__main__':
    raise SystemExit(main())

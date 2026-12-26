#!/usr/bin/env python3
"""离线闭集/捕获语法读者；Python regex 结果不冒充 NSRegularExpression runtime。"""
from collections import Counter
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest

import regex

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('four_language_gate', ROOT / 'scripts/check-four-language-edit.py')
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
SOURCE = (ROOT / 'finance/Services/AssistantLexiconL10n.swift').read_text()
CASES = json.loads((ROOT / 'scripts/ailab/dev-four-language-readers-20261023.json').read_text())['cases']


class FourLanguageOfflineReaders(unittest.TestCase):
    def test_registry_and_all_consumers(self):
        self.assertEqual(gate.check(ROOT), [])

    def test_gate_rejects_missing_registration_consumer_count_and_boundary(self):
        files = ('AssistantLexiconL10n.swift', 'LedgerEditSchema.swift', 'EntryEditSchema.swift', 'AssistantRouter.swift')
        mutations = [
            ('AssistantLexiconL10n.swift', '("eTrailingScopeMarkers", eTrailingScopeMarkers),', ''),
            ('LedgerEditSchema.swift', 'AssistantLexiconL10n.eDeicticPhrases', 'AssistantLexiconL10n.domain'),
            ('EntryEditSchema.swift', 'AssistantLexiconL10n.eReceiptMerchantPatterns', 'AssistantLexiconL10n.domain'),
            ('AssistantLexiconL10n.swift', regex.search(r'static let blockCount = \d+', SOURCE).group(0), 'static let blockCount = 0'),
            ('AssistantRouter.swift', '#"(?<![\\p{L}\\p{N}])"#', '#""#'),
        ]
        with tempfile.TemporaryDirectory(prefix='a2-four-language-') as temporary:
            tree = Path(temporary)
            services = tree / 'finance/Services'
            services.mkdir(parents=True)
            for filename in files:
                (services / filename).write_text((ROOT / 'finance/Services' / filename).read_text())
            for filename, old, new in mutations:
                with self.subTest(file=filename, mutation=old):
                    path = services / filename
                    original = path.read_text()
                    self.assertIn(old, original)
                    # 只替换 AA 新分支的左界，避开文件前面的其他生产形状。
                    if filename == 'AssistantRouter.swift':
                        start = original.index('if parts.count == 2, parts.contains')
                        mutated = original[:start] + original[start:].replace(old, new, 1)
                    else:
                        mutated = original.replace(old, new, 1)
                    path.write_text(mutated)
                    self.assertTrue(gate.check(tree))
                    path.write_text(original)

    def test_modified_blocks_remain_nonempty_and_unique_under_swift_normalize(self):
        for name in gate.NEW_BLOCKS + gate.STAGED_INCOME_BLOCKS + ('verbEdit', 'verbConfigure', 'capModuleDisable', 'capSavingsGoalSet', 'tTopicSavingsGoal'):
            for lang, words in gate.block(SOURCE, name).items():
                with self.subTest(block=name, lang=lang):
                    keys = [''.join(word.lower().split()).replace('’', "'") for word in words]
                    self.assertTrue(keys)
                    self.assertEqual(len(keys), len(set(keys)))

    def test_income_fixtures_include_ten_incoming_and_ten_payment_backgrounds_per_language(self):
        coverage = Counter((row['lang'], row['expectedShape']) for row in CASES if row['family'] == 'income-shape')
        self.assertEqual(coverage, Counter({(lang, result): 10 for lang in ('fr', 'de', 'es', 'pt') for result in (True, False)}))

    def test_income_patterns_use_real_money_direction_not_payroll_background(self):
        patterns = gate.block(SOURCE, 'sIncomeAmountFollowsPatterns')
        for row in CASES:
            if row['family'] != 'income-shape':
                continue
            with self.subTest(id=row['id']):
                hit = any(regex.search(pattern, row['text'], regex.IGNORECASE) for pattern in patterns[row['lang']])
                self.assertEqual(hit, row['expectedShape'])

    def test_receipt_patterns_capture_only_a_bounded_singular_name(self):
        patterns = gate.block(SOURCE, 'eReceiptMerchantPatterns')
        generic = {word.lower() for words in gate.block(SOURCE, 'eReceiptMerchantGeneric').values() for word in words}
        for row in CASES:
            if row['family'] != 'receipt-merchant':
                continue
            with self.subTest(id=row['id']):
                names = set()
                for pattern in patterns[row['lang']]:
                    compiled = regex.compile(pattern, regex.IGNORECASE)
                    self.assertEqual(compiled.groups, 1)
                    names |= {match.group(1).strip() for match in compiled.finditer(row['text']) if match.group(1).strip().lower() not in generic}
                self.assertEqual(sorted(names), row['expectedNames'])

    def test_new_aa_parts_reject_embedded_names_with_unicode_boundaries(self):
        block = gate.block(SOURCE, 'capModuleDisable')
        for lang, positive, negative in [('fr', 'Désactive AA', 'Désactive Aachen'),
                                         ('de', 'Deaktiviere AA', 'Deaktiviere BAAS'),
                                         ('es', 'Desactiva AA', 'Desactiva Aardvark'),
                                         ('pt', 'Desativa AA', 'Desativa Baas')]:
            markers = [marker for marker in block[lang] if '.*aa' in marker or marker.startswith('aa.*')]
            self.assertTrue(markers)
            patterns = ['.*?'.join(r'(?<![\p{L}\p{N}])' + regex.escape(part) + r'(?![\p{L}\p{N}])' for part in marker.split('.*')) for marker in markers]
            self.assertTrue(any(regex.search(pattern, positive, regex.IGNORECASE) for pattern in patterns))
            self.assertFalse(any(regex.search(pattern, negative, regex.IGNORECASE) for pattern in patterns))


if __name__ == '__main__':
    unittest.main()

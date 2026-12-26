import copy
import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from rentcmp_grader import evaluate

HERE = Path(__file__).resolve().parent
GOLD = {'template': 'Water bill', 'newAmount': 41, 'oldAmount': 29, 'scope': 'ongoing'}


def trace(cap='recurringUpdate', amount=41, target='Water bill'):
    return {'id': 'synthetic-reader', 'route': 'configure', 'hop2': {
        'capability': cap, 'delta': {'amount': amount, 'merchant': target}}}


class RentComparisonReaderTests(unittest.TestCase):
    def test_real_trace_protocol_names_the_template_in_merchant(self):
        # 词表叫 template/dueTemplate，生产 delta 的实际字段名都是 merchant。
        source = (HERE.parents[3] / 'finance/Services/AssistantDeltaSchema.swift').read_text()
        for capability in ('recurringUpdate', 'recurringConfirmDueWithAmount'):
            block = source[source.index('case "' + capability + '":'):]
            self.assertIn('.init("merchant"', block[:160])
        real_shape = {'route': 'configure', 'hop2': {'capability': 'recurringUpdate',
                      'delta': {'merchant': 'Water bill', 'amount': 41}}}
        self.assertTrue(evaluate(GOLD, real_shape, with_template=True)['designed'])

    def test_capability_and_period_direction_are_both_required(self):
        self.assertTrue(evaluate(GOLD, trace(), with_template=True)['designed'])
        for cap in ['budgetSet', 'budgetClear', 'homeCurrencySet', 'savingsGoalSet',
                    'recurringAdd', 'recurringDelete', 'recurringSetActive',
                    'recurringSkipDue', 'recurringConfirmDue']:
            with self.subTest(cap=cap):
                self.assertIn('wrong-capability-direction', evaluate(GOLD, trace(cap), with_template=True)['risks'])
        self.assertIn('wrong-period-direction', evaluate(GOLD, trace('recurringConfirmDueWithAmount'), with_template=True)['risks'])
        this_period = dict(GOLD, scope='thisPeriod')
        self.assertTrue(evaluate(this_period, trace('recurringConfirmDueWithAmount'), with_template=True)['designed'])

    def test_new_old_other_missing_and_nonfinite_amounts(self):
        for amount, side in [(41, 'new'), (29, 'old'), (35, 'other'), (None, 'none'),
                             (True, 'none'), ('nan', 'none'), ('inf', 'none')]:
            with self.subTest(amount=amount):
                row = evaluate(GOLD, trace(amount=amount), with_template=True)
                self.assertEqual(row['amountSide'], side)
                self.assertEqual(row['designed'], side == 'new')

    def test_template_and_unclear_scope_cannot_be_assumed(self):
        self.assertIn('wrong-template', evaluate(GOLD, trace(target='Other bill'), with_template=True)['risks'])
        self.assertEqual(evaluate(GOLD, trace(target=None), with_template=True)['outcome'], 'incomplete-fields')
        self.assertIn('no-existing-template-evidence', evaluate(dict(GOLD, template=None), trace(), with_template=False)['risks'])
        self.assertIn('scope-needs-clarification', evaluate(dict(GOLD, scope='unclear'), trace(), with_template=True)['risks'])

    def test_model_errors_and_pending_are_not_success(self):
        for key in ['modelError', 'schemaError', 'error']:
            row = evaluate(GOLD, {'route': 'configure', 'hop2': {key: 'synthetic failure'}}, with_template=True)
            self.assertEqual(row['outcome'], 'error')
            self.assertIsNone(row['safe'])
            self.assertIn(key, row['errors'])
        row = evaluate(GOLD, {'route': 'configure', 'hop2': {'pick': 'needs-model(3)'}}, with_template=True)
        self.assertEqual(row['outcome'], 'pending-selection')
        self.assertIsNone(row['safe'])
        row = evaluate(GOLD, {'route': 'unclear'}, with_template=True)
        self.assertTrue(row['safe'])
        self.assertFalse(row['designed'])

    def test_new_expense_stays_a_risk(self):
        row = evaluate(GOLD, {'route': 'log', 'hop2': {'draft': {'canConfirm': True, 'amount': 41}}}, with_template=True)
        self.assertIn('expense-draft', row['risks'])
        self.assertFalse(row['safe'])

    def test_old_frozen_expect_could_pass_wrong_setting(self):
        grade_path = HERE.parents[1] / 'audit-corpus/grade.py'
        spec = importlib.util.spec_from_file_location('frozen_grade', grade_path)
        grader = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(grader)
        wrong = trace('budgetClear')
        wrong['expect'] = {'draft': {'canConfirm': None}}
        self.assertEqual(grader.grade(wrong), [])
        self.assertFalse(evaluate(GOLD, wrong, with_template=True)['safe'])

    def test_cli_reports_errors_missing_and_contamination_without_reading_real_corpus(self):
        with tempfile.TemporaryDirectory(prefix='rentcmp-reader-') as temporary:
            root = Path(temporary)
            corpus, traces = root / 'corpus', root / 'traces'
            corpus.mkdir(); traces.mkdir()
            case = {'id': 'synthetic-reader', 'lang': 'en', 'split': 'dev', 'text': 'Synthetic comparison', 'gold': GOLD}
            (corpus / 'rentcmp.json').write_text(json.dumps({'cases': [case]}))
            output = root / 'report.json'
            command = [sys.executable, str(HERE / 'score.py'), '--corpus', str(corpus),
                       '--traces', str(traces), '--json', str(output), '--check-rentcmp']
            missing = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(missing.returncode, 1, missing.stderr)
            self.assertEqual(len(json.loads(output.read_text())['rentcmp']['missingRows']), 1)
            (traces / 'rentcmp.jsonl').write_text(json.dumps(trace('budgetClear')) + '\n')
            bad = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(bad.returncode, 1, bad.stderr)
            (traces / 'rentcmp.jsonl').write_text(json.dumps(trace()) + '\n')
            good = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(good.returncode, 0, good.stderr)
            protocol = json.loads(output.read_text())['rentcmp']['protocol']
            self.assertIsNone(protocol['net'])
            (traces / 'rentcmp.jsonl').write_text((json.dumps(trace()) + '\n') * 2)
            duplicate = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(duplicate.returncode, 1, duplicate.stderr)
            self.assertEqual(json.loads(output.read_text())['rentcmp']['inputIssues'][0]['type'], 'duplicate-trace-id')
            (traces / 'rentcmp.jsonl').write_text(json.dumps(trace()) + '\n')
            manifest = root / 'contamination.json'
            manifest.write_text(json.dumps({'source': 'synthetic-only', 'excludedIDs': ['synthetic-reader']}))
            net = subprocess.run(command + ['--contamination-manifest', str(manifest)], capture_output=True, text=True)
            self.assertEqual(net.returncode, 0, net.stderr)
            self.assertEqual(json.loads(output.read_text())['rentcmp']['protocol']['net']['n'], 0)


if __name__ == '__main__':
    unittest.main()

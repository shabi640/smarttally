import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from quality import audit_row

HERE = Path(__file__).resolve().parent


def row(lang, text, category=None, **more):
    result = dict(kind='row', lang=lang, raw=text, shown=text, category=category,
                  topMerchant=None, passed=True, sample='synthetic', run=1)
    result.update(more)
    return result


class ReviewRemarkQualityReaderTests(unittest.TestCase):
    def test_four_language_month_agreement_has_negative_and_clean_controls(self):
        for lang, bad, clean in [
            ('fr', 'Cette mois-ci reste bien noté.', 'Ce mois-ci reste bien noté.'),
            ('de', 'Diese Monat bleibt im Blick.', 'Dieser Monat bleibt im Blick.'),
            ('es', 'Esta mes queda bien anotado.', 'Este mes queda bien anotado.'),
            ('pt', 'Esta mês fica bem registado.', 'Este mês fica bem registado.'),
        ]:
            with self.subTest(lang=lang):
                self.assertEqual(audit_row(row(lang, bad))['grammar']['status'], 'known-issue')
                self.assertEqual(audit_row(row(lang, clean))['grammar']['status'], 'unassessed')
                self.assertEqual(audit_row(row('en', bad))['grammar']['hits'], [])

    def test_courses_and_cours_are_different_facts(self):
        bad = audit_row(row('fr', 'Les cours ont rythmé ce mois.', 'Courses'))
        self.assertEqual(bad['category']['status'], 'known-semantic-substitution')
        clean = audit_row(row('fr', 'Les courses ont rythmé ce mois.', 'Courses'))
        self.assertEqual(clean['category']['status'], 'literal-label-observed')
        self.assertEqual(audit_row(row('fr', 'Les cours ont rythmé ce mois.', 'Loisirs'))['category']['hits'], [])

    def test_all_four_category_labels_are_observed_without_claiming_semantic_pass(self):
        for lang, category in [('fr', 'Factures'), ('de', 'Lebensmittel'), ('es', 'Supermercado'), ('pt', 'Contas')]:
            audit = audit_row(row(lang, category + ' ponctuated the month.', category))
            self.assertEqual(audit['category']['status'], 'literal-label-observed')
            self.assertEqual(audit['status'], 'unassessed')
            self.assertTrue(audit['humanReviewRequired'])
            missing = audit_row(row(lang, 'A gentle month.', category))
            self.assertEqual(missing['category']['status'], 'not-literal; paraphrase-needs-review')

    def test_portuguese_regional_family_is_counted_only_for_portuguese(self):
        for word in ['compartilhado', 'compartilhada', 'compartilhados', 'compartilhadas']:
            self.assertEqual(audit_row(row('pt', 'Um mês ' + word + '.'))['regionalVocabulary']['status'], 'known-regional-choice')
            self.assertEqual(audit_row(row('fr', 'Um mês ' + word + '.'))['regionalVocabulary']['hits'], [])
        self.assertEqual(audit_row(row('pt', 'Um mês partilhado.'))['regionalVocabulary']['hits'], [])

    def test_errors_nil_and_missing_metadata_do_not_turn_into_success(self):
        self.assertEqual(audit_row(row('fr', '', error='synthetic failure'))['status'], 'generation-error')
        nil = audit_row(row('fr', 'Un mois bien noté.'))
        self.assertEqual(nil['category']['status'], 'no-input-category')
        self.assertEqual(nil['productionFactShape'], 'recorded-nil-merchant')
        self.assertEqual(audit_row({'lang': 'fr', 'raw': 'Un mois bien noté.'})['productionFactShape'], 'unrecorded-or-non-nil')

    def test_summary_retains_existing_errors_and_known_issues(self):
        with tempfile.TemporaryDirectory(prefix='remark-reader-') as directory:
            root = Path(directory)
            source, output = root / 'synthetic.jsonl', root / 'summary.json'
            rows = [row('fr', 'Cette mois-ci reste noté.', 'Courses', reasonMismatch=True),
                    row('pt', 'Um mês partilhado.'), row('de', '', error='synthetic error', passed=False)]
            source.write_text(''.join(json.dumps(item) + '\n' for item in rows))
            result = subprocess.run([sys.executable, str(HERE / 'summarize.py'), str(source), str(output), '--check-known-issues'], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1, result.stderr)
            summary = json.loads(output.read_text())
            self.assertEqual(summary['errors'], 1)
            self.assertEqual(summary['reasonMismatch'], 1)
            self.assertEqual(len(summary['byLang']['fr']['qualityAudit']['shownKnownIssues']), 1)
            self.assertEqual(summary['byLang']['pt']['qualityAudit']['nilCategoryInputs'], 1)


if __name__ == '__main__':
    unittest.main()

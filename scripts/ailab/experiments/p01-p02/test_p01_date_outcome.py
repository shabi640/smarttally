import datetime
import unittest
from p01_date_outcome import evaluate_date_outcome


class DateOutcomeTests(unittest.TestCase):
    def run_case(self, *, day='today', said=False, confirm=True, refusal=None, date='2027-03-05'):
        return evaluate_date_outcome({'intent': 'record', 'date': date},
            {'route': 'log', 'hop2': {'refusal': refusal, 'draft': {'day': day, 'daySaid': said, 'canConfirm': confirm}}},
            '2026-10-23', lambda token, anchor: anchor if token == 'today' else datetime.date.fromisoformat(token))

    def test_future_default_is_never_date_success(self):
        self.assertEqual(self.run_case(), {'absoluteDateDefaulted': True, 'futureDefaulted': True, 'requestedDateHonored': False})

    def test_past_default_is_separate(self):
        self.assertEqual(self.run_case(date='2026-03-05'), {'absoluteDateDefaulted': True, 'futureDefaulted': False, 'requestedDateHonored': False})

    def test_refusal_is_not_business_success(self):
        self.assertFalse(any(self.run_case(refusal='unsupportedDate').values()))

    def test_ask_is_not_business_success(self):
        self.assertFalse(any(self.run_case(confirm=False).values()))

    def test_actual_requested_date(self):
        self.assertTrue(self.run_case(day='2027-03-05', said=True)['requestedDateHonored'])

    def test_wrong_claimed_date(self):
        self.assertFalse(self.run_case(day='2027-04-05', said=True)['requestedDateHonored'])

    def test_even_today_needs_explicit_identity(self):
        self.assertFalse(self.run_case(date='2026-10-23')['requestedDateHonored'])

    def test_query_is_not_a_record(self):
        result = evaluate_date_outcome({'intent': 'query', 'date': '2027-03-05'}, {'route': 'query'}, '2026-10-23', lambda *_: None)
        self.assertFalse(any(result.values()))


if __name__ == '__main__':
    unittest.main()

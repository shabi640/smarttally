"""有限规则的输出诊断；无命中是未评，不能当成语法或语义通过。"""
import re
import unicodedata

GRAMMAR_RULES = {
    'fr': [('fr-month-gender', r'\bcette\s+mois(?:-ci)?\b')],
    'de': [('de-month-agreement', r'\bdiese\s+monat\b')],
    'es': [('es-month-gender', r'\besta\s+mes\b')],
    'pt': [('pt-month-gender', r'\besta\s+mês\b')],
}


def normalized(text):
    return unicodedata.normalize('NFC', text).casefold()


def audit_row(row):
    lang = row.get('lang')
    text = row.get('shown') if isinstance(row.get('shown'), str) else row.get('raw')
    result = {'grammar': {'status': 'unassessed', 'hits': []},
              'category': {'status': 'unassessed', 'input': row.get('category'), 'hits': []},
              'regionalVocabulary': {'status': 'unassessed', 'hits': []},
              'productionFactShape': 'recorded-nil-merchant' if 'topMerchant' in row and row['topMerchant'] is None else 'unrecorded-or-non-nil',
              'humanReviewRequired': True}
    if row.get('error'):
        result['status'] = 'generation-error'
        return result
    if not isinstance(text, str) or not text.strip():
        result['status'] = 'no-output'
        return result
    text = normalized(text)
    hits = [name for name, pattern in GRAMMAR_RULES.get(lang, []) if re.search(pattern, text)]
    result['grammar'] = {'status': 'known-issue' if hits else 'unassessed', 'hits': hits}
    category = row.get('category')
    if category is None:
        result['category']['status'] = 'no-input-category'
    elif isinstance(category, str) and category:
        literal = normalized(category)
        if lang == 'fr' and literal == 'courses' and re.search(r'\bcours\b', text):
            result['category'].update(status='known-semantic-substitution', hits=['fr-courses-became-cours'])
        elif re.search(r'(?<!\w)' + re.escape(literal) + r'(?!\w)', text):
            # 这里只证明原分类名出现过；没有证明词义、上下文语法或整体忠实。
            result['category']['status'] = 'literal-label-observed'
        else:
            result['category']['status'] = 'not-literal; paraphrase-needs-review'
    if lang == 'pt' and re.search(r'\bcompartilhad[oa]s?\b', text):
        result['regionalVocabulary'].update(status='known-regional-choice', hits=['pt-compartilhado-family'])
    result['status'] = 'known-issue' if hits or result['category']['hits'] or result['regionalVocabulary']['hits'] else 'unassessed'
    return result

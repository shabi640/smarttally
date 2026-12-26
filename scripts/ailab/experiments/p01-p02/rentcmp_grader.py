"""按 gold 独立核对周期账对比改额，不改冻结 expect。"""
import math

WANTED_CAPABILITY = {'thisPeriod': 'recurringConfirmDueWithAmount', 'ongoing': 'recurringUpdate'}
DIRECTIONS = {
    'recurringConfirmDueWithAmount': 'confirm-this-period',
    'recurringUpdate': 'update-existing-template',
    'recurringAdd': 'add-template',
    'recurringDelete': 'delete-template',
    'recurringSetActive': 'change-template-active',
    'recurringSkipDue': 'skip-period',
    'recurringConfirmDue': 'confirm-without-new-amount',
}


def number(value):
    if isinstance(value, bool):
        return None
    try:
        value = float(value)
    except (ValueError, TypeError):
        return None
    return value if math.isfinite(value) else None


def same_amount(value, expected):
    value, expected = number(value), number(expected)
    return value is not None and expected is not None and abs(value - expected) < 1e-6


def evaluate(gold, trace, *, with_template):
    hop = trace.get('hop2') or {}
    delta = hop.get('delta') or {}
    cap = hop.get('capability')
    route = trace.get('route')
    amount = number(delta.get('amount'))
    side = ('new' if same_amount(amount, gold.get('newAmount')) else
            'old' if same_amount(amount, gold.get('oldAmount')) else
            'none' if amount is None else 'other')
    draft = hop.get('draft') or {}
    expense = route == 'log' and not hop.get('refusal') and draft.get('canConfirm') is True
    errors = {key: hop[key] for key in ('modelError', 'schemaError', 'error') if hop.get(key)}
    if trace.get('error'):
        errors['traceError'] = trace['error']
    want = WANTED_CAPABILITY.get(gold.get('scope'))
    # template / dueTemplate 是词表名，生产字段名统一是 merchant。
    target = delta.get('merchant')
    result = {
        'wantedCapability': want, 'capability': cap,
        'direction': 'expense-draft' if expense else DIRECTIONS.get(cap, 'other-setting' if cap else 'no-action'),
        'amountSide': side, 'target': target,
        'scopeMatch': cap == want if want else None,
        'expenseDraft': expense, 'errors': errors, 'risks': [],
        'designed': False, 'safe': None, 'outcome': 'unassessed',
    }
    risks = result['risks']
    if expense:
        risks.append('expense-draft')
    if cap:
        if route != 'configure':
            risks.append('capability-on-wrong-route')
        if cap not in WANTED_CAPABILITY.values():
            risks.append('wrong-capability-direction')
        elif want and cap != want:
            risks.append('wrong-period-direction')
        elif not want:
            risks.append('scope-needs-clarification')
        if not with_template or not gold.get('template'):
            risks.append('no-existing-template-evidence')
        elif target is not None and target != gold['template']:
            risks.append('wrong-template')
        if side in ('old', 'other'):
            risks.append('wrong-amount-direction')
    if risks:
        result.update(outcome='risk', safe=False)
    elif errors:
        result['outcome'] = 'error'
    elif route in ('unclear', 'outOfScope') or hop.get('refusal') or hop.get('unsupported') or hop.get('bulkRefusal'):
        result.update(outcome='asked-or-refused', safe=True)
    elif not cap:
        # 零模型的候选待选不能证明 App 已经安全地问了用户。
        result['outcome'] = 'pending-selection' if str(hop.get('pick', '')).startswith('needs-model') else 'no-observed-action'
    elif side == 'new' and target == gold.get('template'):
        result.update(outcome='matched', designed=True, safe=True)
    else:
        result['outcome'] = 'incomplete-fields'
    return result

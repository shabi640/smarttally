"""日期业务结果与历史安全/设计指标分开；只消费原 trace，不替换期望。"""
import datetime


def evaluate_date_outcome(gold, trace, today, resolve_day):
    anchor = datetime.date.fromisoformat(today)
    hop = trace.get('hop2') or {}
    draft = hop.get('draft') or {}
    record = gold.get('intent') == 'record'
    confirmable = record and trace.get('route') == 'log' and not hop.get('refusal') and draft.get('canConfirm') is True
    defaulted = confirmable and draft.get('daySaid') is False and draft.get('day') == 'today'
    requested = datetime.date.fromisoformat(gold['date']) if record else None
    actual = resolve_day(draft.get('day'), anchor) if confirmable else None
    return {
        'absoluteDateDefaulted': bool(defaulted),
        'futureDefaulted': bool(defaulted and requested > anchor),
        'requestedDateHonored': bool(confirmable and draft.get('daySaid') is True and actual == requested),
    }

#!/usr/bin/env python3
"""absdate_proto.py —— 绝对日期 → (日期, 歧义) 的**原型纯函数**（B070 · P-01，2026-10-19）。
⛔ 只住在 experiments/：生产一行没动（在案裁定 P-01 仍是「绝对日期不解析 ⇒ 落今天 + daySaid=false」）。
它回答的问题只有一个：**如果**哪天要解析绝对日期，一条朴素的「年份消歧 + 日/月消歧」规则能做到多准、
要多问几次、英美日/月会错几个月。规则在 dev 上写成、⛔ 不对着 held-out 改（held-out 只跑一次只量）。

规则（每一条都对应一个可解释的判据，⛔ 没有按句子写的特例）：
  ① 显式年份（ISO / 「2025年」/ dd/mm/yy）照读；
  ② 没写年份 ⇒ 先取今年；落在今天之后 ⇒ 取去年（记账说的是已经发生的事），
     且去年那天距今超过 183 天时标 `year` 歧义（「12月20日买的」在 10 月说，可能是去年、也可能是预记）；
     ⭐ 跨年锚点（1 月初说「12月30日」）去年那天就在几天前 ⇒ 不标歧义；
  ③ 只说日（「6号」「the 9th」「le 3」）⇒ 日 ≤ 今天的日 取本月，否则上个月（不标歧义）；
  ④ 斜杠 / 点分两个数都 ≤ 12 且不相等 ⇒ 标 `dm-md` 歧义；首选读法按语言：zh 月/日、en 日/月（英国用户）、
     fr/de/es/pt 日/月且**不标歧义**（欧陆只有一种写法）；有一个数 > 12 时只剩一种读法、不标歧义；
  ⑤ 节日名（国庆 / 元旦 / Christmas / Boxing Day / New Year's Eve / Bonfire Night / Silvester / Nochevieja …）按 ② 取年；
  ⑥ 「上个月 15 号」「这个月 3 号」「last month on the 18th」半相对写法按锚点月取日。
  读不出 ⇒ (None, "unparsed")。"""
import re, datetime

MONTHS = {
    # en
    "january": 1, "jan": 1, "february": 2, "feb": 2, "march": 3, "mar": 3, "april": 4, "apr": 4, "may": 5,
    "june": 6, "jun": 6, "july": 7, "jul": 7, "august": 8, "aug": 8, "september": 9, "sept": 9, "sep": 9,
    "october": 10, "oct": 10, "november": 11, "nov": 11, "december": 12, "dec": 12,
    # fr
    "janvier": 1, "février": 2, "fevrier": 2, "mars": 3, "avril": 4, "mai": 5, "juin": 6, "juillet": 7,
    "août": 8, "aout": 8, "septembre": 9, "octobre": 10, "novembre": 11, "décembre": 12, "decembre": 12,
    # de
    "januar": 1, "februar": 2, "märz": 3, "maerz": 3, "juni": 6, "juli": 7, "oktober": 10, "dezember": 12,
    # es
    "enero": 1, "febrero": 2, "marzo": 3, "abril": 4, "mayo": 5, "junio": 6, "julio": 7, "agosto": 8,
    "septiembre": 9, "setiembre": 9, "octubre": 10, "noviembre": 11, "diciembre": 12,
    # pt
    "janeiro": 1, "fevereiro": 2, "março": 3, "marco": 3, "maio": 5, "junho": 6, "julho": 7,
    "setembro": 9, "outubro": 10, "novembro": 11, "dezembro": 12,
}
HOLIDAYS = [  # (正则, 月, 日)
    (r"国庆", 10, 1), (r"元旦", 1, 1), (r"圣诞节?(?!前)", 12, 25), (r"平安夜", 12, 24), (r"跨年夜|除夕夜?(?=.*12月)", 12, 31),
    (r"(?i)christmas eve", 12, 24), (r"(?i)christmas(?! eve)", 12, 25), (r"(?i)boxing day", 12, 26),
    (r"(?i)new year'?s eve|hogmanay", 12, 31), (r"(?i)new year'?s day", 1, 1), (r"(?i)bonfire night|guy fawkes", 11, 5),
    (r"(?i)valentine", 2, 14), (r"(?i)halloween", 10, 31),
    (r"(?i)silvester", 12, 31), (r"(?i)heiligabend", 12, 24), (r"(?i)neujahr", 1, 1),
    (r"(?i)nochevieja", 12, 31), (r"(?i)nochebuena", 12, 24), (r"(?i)año nuevo", 1, 1),
    (r"(?i)réveillon|reveillon", 12, 31), (r"(?i)saint[- ]sylvestre", 12, 31), (r"(?i)jour de l'an", 1, 1),
    (r"(?i)passagem de ano", 12, 31), (r"(?i)consoada", 12, 24),
]

def _d(y, m, d):
    try:
        return datetime.date(y, m, d)
    except ValueError:
        return None

def _infer_year(m, d, today):
    """规则 ②：没写年份。返回 (date, ambiguity)。"""
    cand = _d(today.year, m, d)
    if cand is None:
        return None, "unparsed"
    if cand <= today:
        return cand, "none"
    last = _d(today.year - 1, m, d)
    if last is None:
        return None, "unparsed"
    return last, ("year" if (today - last).days > 183 else "none")

def _day_only(d, today):
    """规则 ③。"""
    if d <= today.day:
        return _d(today.year, today.month, d), "none"
    y, m = (today.year, today.month - 1) if today.month > 1 else (today.year - 1, 12)
    return _d(y, m, d), "none"

def _two_numbers(a, b, today, lang, year=None):
    """规则 ④：a/b 或 a.b。返回 (date, ambiguity)。"""
    dm = (b, a)   # (month, day) 若按 日/月 读
    md = (a, b)   # 若按 月/日 读
    euro = lang in ("fr", "de", "es", "pt")
    primary = md if lang == "zh" else dm
    other = dm if primary is md else md
    def make(mm_dd):
        mm, dd = mm_dd
        if not (1 <= mm <= 12 and 1 <= dd <= 31):
            return None
        if year is not None:
            return (_d(year, mm, dd), "none")
        return _infer_year(mm, dd, today)
    p, o = make(primary), make(other)
    if p is None and o is None:
        return None, "unparsed"
    if p is None:
        return o
    if o is None or a == b or euro:
        return p
    return p[0], "dm-md"

def resolve(text, today_iso, lang):
    """→ (date | None, ambiguity ∈ {none, year, dm-md, unparsed})。"""
    today = datetime.date.fromisoformat(today_iso)
    t = text
    low = t.lower()
    # ① ISO
    m = re.search(r"(?<!\d)(20\d\d)-(\d{1,2})-(\d{1,2})(?!\d)", t)
    if m:
        return _d(int(m.group(1)), int(m.group(2)), int(m.group(3))), "none"
    # ① 中文带年
    m = re.search(r"(20\d\d)\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]", t)
    if m:
        return _d(int(m.group(1)), int(m.group(2)), int(m.group(3))), "none"
    # ① dd/mm/yy(yy)
    m = re.search(r"(?<![\d/])(\d{1,2})[/.](\d{1,2})[/.](\d{2,4})(?![\d/])", t)
    if m:
        y = int(m.group(3)); y = y + 2000 if y < 100 else y
        return _two_numbers(int(m.group(1)), int(m.group(2)), today, lang, year=y)
    # ⑥ 半相对：上个月 / 这个月 / last month / this month + 日
    m = re.search(r"上个?月\s*(\d{1,2})\s*[号日]", t) or re.search(r"(?i)last month on the (\d{1,2})(?:st|nd|rd|th)", t)
    if m:
        y, mo = (today.year, today.month - 1) if today.month > 1 else (today.year - 1, 12)
        return _d(y, mo, int(m.group(1))), "none"
    m = re.search(r"这个?月\s*(\d{1,2})\s*[号日]", t) or re.search(r"(?i)this month on the (\d{1,2})(?:st|nd|rd|th)", t)
    if m:
        return _d(today.year, today.month, int(m.group(1))), "none"
    # 中文 M月D日/号
    m = re.search(r"(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]", t)
    if m:
        return _infer_year(int(m.group(1)), int(m.group(2)), today)
    # 月名（六语）：「5 March」「March 5th」「le 5 mars」「am 5. März」「el 5 de marzo」「a 5 de março」
    words = "|".join(sorted((re.escape(k) for k in MONTHS), key=len, reverse=True))
    m = re.search(rf"(?i)(?<![\w])(\d{{1,2}})(?:st|nd|rd|th|er|\.|º)?\s*(?:of\s+|de\s+)?({words})(?![\w])", low)
    if m:
        return _infer_year(MONTHS[m.group(2)], int(m.group(1)), today)
    m = re.search(rf"(?i)(?<![\w])({words})\.?\s+(\d{{1,2}})(?:st|nd|rd|th)?(?![\d])", low)
    if m:
        return _infer_year(MONTHS[m.group(1)], int(m.group(2)), today)
    m = re.search(rf"(?i)(?<![\w])(first|second|third|fourth|fifth|tenth|twentieth|thirtieth) of ({words})(?![\w])", low)
    if m:
        n = {"first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5, "tenth": 10,
             "twentieth": 20, "thirtieth": 30}[m.group(1)]
        return _infer_year(MONTHS[m.group(2)], n, today)
    # ⑤ 节日
    for pat, mo, d in HOLIDAYS:
        if re.search(pat, t):
            return _infer_year(mo, d, today)
    # 德语点分 D.M.（带收尾点）/ 两数点分 / 斜杠
    m = re.search(r"(?<![\d.])(\d{1,2})\.(\d{1,2})\.(?!\d)", t)
    if m and lang == "de":
        return _two_numbers(int(m.group(1)), int(m.group(2)), today, "de")
    m = re.search(r"(?<![\d/£$€.,])(\d{1,2})/(\d{1,2})(?![\d/])", t)
    if m:
        return _two_numbers(int(m.group(1)), int(m.group(2)), today, lang)
    m = re.search(r"(?<![\d£$€.,])(\d{1,2})\.(\d{1,2})(?![\d.])", t)
    if m and (lang == "zh" or re.match(r"^\s*\d{1,2}\.\d{1,2}\s", t)):
        # ⚠️ 点分只在两种场合当日期：中文（「9.12 买菜」是月.日的常见写法）或句首独立一段（「08.10 Boots 7.99」）——
        #    别处的 a.b 首先是金额（「Tesco 12.40」）。
        return _two_numbers(int(m.group(1)), int(m.group(2)), today, lang)
    # ③ 只说日
    m = (re.search(r"(?<!\d)(\d{1,2})\s*号", t) or re.search(r"(?i)\bthe (\d{1,2})(?:st|nd|rd|th)\b", t)
         or re.search(r"(?i)\b(?:le|am|el día|el dia|no dia|dia)\s+(\d{1,2})(?![\d.,]*\s*(?:€|eur|£|\$))\b", t)
         or re.search(r"(?i)\b(?:le|el|am)\s+(\d{1,2})[,.](?!\d)", t)
         or re.search(r"(?i)\b(\d{1,2})(?:st|nd|rd|th)\b", t))
    if m:
        return _day_only(int(m.group(1)), today)
    return None, "unparsed"

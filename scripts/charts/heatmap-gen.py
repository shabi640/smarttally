#!/usr/bin/env python3
# 热力日历设计图生成器（只出设计稿，⛔ 不碰 App 代码）。改完跑一遍，再把 project/ 发布到同一张画布。
import datetime as dt, json, os
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, 'project')
TODAY = dt.date(2026, 9, 18)          # 稿面上的「今天」（周五）——留出参差的右缘
WD = '日一二三四五六'                   # 周日起头，与现有日历页同

# ---------- 确定性的样例数据 ----------
class LCG:
    def __init__(s, seed): s.x = seed
    def r(s):
        s.x = (s.x * 1103515245 + 12345) % (1 << 31); return s.x / (1 << 31)
rng = LCG(20260920)
START = dt.date(2025, 10, 1)
days = {}
d = START
while d <= TODAY:
    wd = (d.weekday() + 1) % 7            # 0=日
    p_zero = 0.16 if wd in (5, 6, 0) else 0.30
    u = rng.r(); v = rng.r(); w = rng.r()
    if u < p_zero: amt, n = 0.0, 0
    else:
        base = {0: 46, 1: 24, 2: 22, 3: 27, 4: 30, 5: 52, 6: 78}[wd]
        amt = round(base * (0.35 + 1.9 * v * v) + (120 * w if w > 0.93 else 0), 2)
        n = 1 + int(v * 3.2) + (1 if w > 0.93 else 0)
    days[d] = (amt, n)
    d += dt.timedelta(days=1)
days[dt.date(2026, 3, 14)] = (412.30, 5)   # 全年最高的一天（年视图里被选中）
for m in range(12):                        # 每月 1 号一笔订阅/账单
    y, mo = (2025, 10 + m) if m < 3 else (2026, m - 2)
    a, n = days[dt.date(y, mo, 1)]; days[dt.date(y, mo, 1)] = (round(a + 89.0, 2), n + 1)

import math
# 分档（v2）：与日历页月视图同一个 t = min(1, 当日净额 ÷ 当月 p90)；小格把 t 线性量化成 4 档。⛔ 不用名次分位。
def _p90(vals):
    v = sorted(vals); return v[min(len(v) - 1, int(0.9 * len(v)))] if v else 0
P90 = {}
for (yy, mm) in {(dd.year, dd.month) for dd in days}:
    P90[(yy, mm)] = _p90([a for dd, (a, _) in days.items() if (dd.year, dd.month) == (yy, mm) and a > 0])
def level(a, dd):
    if a <= 0: return 0
    p = P90.get((dd.year, dd.month), 0); t = min(1.0, a / p) if p > 0 else 1.0
    return max(1, math.ceil(t * 4 - 1e-9))
NONUM = {dd for dd in days if (dd.toordinal() * 7 + 3) % 31 == 0 and days[dd][0] > 0}   # 样例：「有账，但没有单一可染的数」的日子
REFUND_DAY = dt.date(2026, 7, 9)                                                         # 样例：净退款日
def money(a): return '£{:,.2f}'.format(a)
def month_total(y, m): return sum(a for dd, (a, _) in days.items() if dd.year == y and dd.month == m)
def month_count(y, m): return sum(n for dd, (_, n) in days.items() if dd.year == y and dd.month == m)
MONTHS = [(2025, 10), (2025, 11), (2025, 12)] + [(2026, m) for m in range(1, 10)]
SEP_TOTAL, SEP_COUNT = month_total(2026, 9), month_count(2026, 9)
AUG_TOTAL = month_total(2026, 8)
ACTIVE = sum(1 for a, _ in days.values() if a > 0)
AVG = sum(a for a, _ in days.values()) / len(days)

# ---------- 配色（与 DesignSystem.swift 同值；热力 4 档 = 现役 DS.Chart.ramp 的色值，零新 hex；ramp 只压卡不压纸） ----------
LIGHT = dict(page='#F5F4F1', card='#FFFFFF', ink='#1C1B18', ink2='#6E6B63', ink3='#8A867D', accent='#0E6244', accentInk='#005639',
             stroke='#E8E8E8', tile='#E6EEEA', seg='#EBEAE6', segOn='#FFFFFF', oldbar='#7C776C', refund='#00707F',
             glass='rgba(255,255,255,0.78)', glassLine='rgba(0,0,0,0.06)', tabOn='rgba(0,0,0,0.06)',
             heat=[None, '#6C9883', '#437D63', '#0E6244', '#063F2A'], dot='#CFCCC5', nonum='#F1EFEA', future='#DDDAD3')
DARK = dict(page='#171614', card='#211F1C', ink='#F2F0EB', ink2='#A8A49B', ink3='#8B877E', accent='#64B893', accentInk='#64B893',
            stroke='#34312D', tile='#263530', seg='#2A2825', segOn='#3A3733', oldbar='#948F85', refund='#4FC8DC',
            glass='rgba(52,49,45,0.82)', glassLine='rgba(255,255,255,0.08)', tabOn='rgba(255,255,255,0.10)',
            heat=[None, '#407A60', '#529879', '#64B893', '#9FD2B9'], dot='#45423D', nonum='#2A2825', future='#34312D')

FONT = "-apple-system, 'SF Pro Text', 'SF Pro Display', 'PingFang SC', 'Helvetica Neue', system-ui, sans-serif"

def css(T):
    return f"""
body {{ margin: 0; background: {T['page']}; color: {T['ink']}; font-family: {FONT}; -webkit-font-smoothing: antialiased; }}
a {{ color: {T['accentInk']}; text-decoration: none; }} a:hover {{ color: {T['accent']}; }}
button {{ font: inherit; color: inherit; border: 0; padding: 0; margin: 0; background: none; }}
.phone {{ position: relative; width: 402px; height: 874px; overflow: hidden; background: {T['page']}; color: {T['ink']}; }}
.nav {{ position: absolute; left: 16px; right: 16px; top: 62px; height: 44px; display: flex; align-items: center; justify-content: space-between; }}
.nav-month {{ display: flex; align-items: center; gap: 6px; padding-left: 16px; font-size: 20px; font-weight: 600; }}
.glass {{ width: 44px; height: 44px; border-radius: 22px; background: {T['glass']}; border: 0.5px solid {T['glassLine']}; box-shadow: 0 2px 10px rgba(0,0,0,0.08); display: flex; align-items: center; justify-content: center; color: {T['ink']}; }}
.content {{ position: absolute; left: 0; right: 0; top: 122px; bottom: 0; display: flex; flex-direction: column; }}
.content > * {{ flex-shrink: 0; }}
.paper {{ padding: 0 32px; }}
.cardwrap {{ padding: 0 16px; }}
.eyebrow {{ display: flex; align-items: baseline; justify-content: space-between; font-size: 13px; line-height: 18px; color: {T['ink2']}; }}
.eyebrow a {{ font-weight: 600; display: inline-flex; align-items: center; gap: 3px; }}
.hero {{ font-size: 34px; line-height: 41px; font-weight: 700; font-variant-numeric: tabular-nums; letter-spacing: -0.3px; }}
.meta {{ font-size: 13px; line-height: 18px; color: {T['ink2']}; font-variant-numeric: tabular-nums; }}
.card {{ background: {T['card']}; border-radius: 16px; border: 0.5px solid {T['stroke']}; box-shadow: 0 2px 8px rgba(0,0,0,0.04); display: flex; flex-direction: column; overflow: hidden; }}
.row {{ display: flex; align-items: center; gap: 12px; min-height: 44px; padding: 12px 16px; }}
.row + .row {{ border-top: 0.5px solid {T['stroke']}; }}
.tile {{ width: 36px; height: 36px; border-radius: 10px; background: {T['tile']}; display: flex; align-items: center; justify-content: center; color: {T['ink2']}; flex: none; }}
.grow {{ flex: 1 1 auto; min-width: 0; }}
.t17 {{ font-size: 17px; line-height: 22px; }}
.sub {{ font-size: 13px; line-height: 18px; color: {T['ink2']}; }}
.amt {{ font-size: 20px; line-height: 25px; font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; }}
.amt15 {{ font-size: 15px; line-height: 20px; font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; }}
.seg {{ display: flex; height: 32px; padding: 2px; border-radius: 16px; background: {T['seg']}; }}
.seg > div {{ flex: 1; display: flex; align-items: center; justify-content: center; font-size: 13px; font-weight: 500; border-radius: 14px; }}
.seg > .on {{ background: {T['segOn']}; font-weight: 600; box-shadow: 0 1px 3px rgba(0,0,0,0.10); }}
.tabbar {{ position: absolute; left: 50%; bottom: 22px; transform: translateX(-50%); height: 62px; padding: 5px; border-radius: 31px; background: {T['glass']}; border: 0.5px solid {T['glassLine']}; box-shadow: 0 6px 20px rgba(0,0,0,0.12); display: flex; gap: 2px; }}
.tab {{ width: 86px; height: 52px; border-radius: 26px; display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 3px; font-size: 10px; font-weight: 500; color: {T['ink']}; }}
.tab.on {{ background: {T['tabOn']}; color: {T['accent']}; }}
.stat-l {{ font-size: 13px; line-height: 18px; color: {T['ink2']}; }}
.stat-v {{ font-size: 20px; line-height: 25px; font-weight: 600; font-variant-numeric: tabular-nums; }}
.callout {{ position: absolute; height: 28px; padding: 0 10px; border-radius: 14px; background: {T['ink']}; color: {T['page']}; font-size: 12px; font-weight: 600; font-variant-numeric: tabular-nums; display: flex; align-items: center; white-space: nowrap; box-shadow: 0 4px 12px rgba(0,0,0,0.18); }}
"""

CHEV_D = '<svg width="12" height="12" viewBox="0 0 12 12" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 4.5 6 8l3.5-3.5"></path></svg>'
CHEV_R = '<svg width="7" height="11" viewBox="0 0 8 14" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M1.5 1.5 6.5 7l-5 5.5"></path></svg>'
CHEV_L = '<svg width="10" height="16" viewBox="0 0 8 14" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6.5 1.5 1.5 7l5 5.5"></path></svg>'
ICON_CAL = '<svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"><rect x="3" y="4" width="14" height="13" rx="2.5"></rect><path d="M3 8.5h14M7 2.5v3M13 2.5v3"></path></svg>'
ICON_SPARK = '<svg width="20" height="20" viewBox="0 0 20 20" fill="currentColor"><path d="M10 2.5l1.6 4.4 4.4 1.6-4.4 1.6L10 14.5l-1.6-4.4L4 8.5l4.4-1.6z"></path><path d="M15.5 12.5l.7 1.8 1.8.7-1.8.7-.7 1.8-.7-1.8-1.8-.7 1.8-.7z"></path></svg>'
ICON_PLUS = '<svg width="18" height="18" viewBox="0 0 18 18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M9 3v12M3 9h12"></path></svg>'
ICON_SEARCH = '<svg width="19" height="19" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="8.5" cy="8.5" r="5.5"></circle><path d="M13 13l4.5 4.5"></path></svg>'
ICON_BAG = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8h12l-1.2 8.2a1.5 1.5 0 0 1-1.5 1.3H6.7a1.5 1.5 0 0 1-1.5-1.3z"></path><path d="M7.5 8V6.5a2.5 2.5 0 0 1 5 0V8"></path></svg>'
ICON_LOOP = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 9a5.5 5.5 0 0 1 9.6-3.2M15.5 11a5.5 5.5 0 0 1-9.6 3.2"></path><path d="M14.5 2.8v3.2h-3.2M5.5 17.2V14h3.2"></path></svg>'
ICON_FORK = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2.5v5a2 2 0 0 0 4 0v-5M8 9.5v8M14 2.5c-1.5 1.5-2 3.5-2 6h2zM14 8.5v9"></path></svg>'
ICON_REVIEW = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><circle cx="8.5" cy="8.5" r="5.5"></circle><path d="M13 13l4.5 4.5M6.5 8.5h4"></path></svg>'

def tabbar(on):
    tabs = [('账单', '<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="3" width="14" height="16" rx="2.5"></rect><path d="M8 8h6M8 11.5h6M8 15h4"></path></svg>'),
            ('分析', '<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M11 3a8 8 0 1 0 8 8h-8z"></path><path d="M13 2.5a7 7 0 0 1 6.5 6.5H13z"></path></svg>'),
            ('设置', '<svg width="22" height="22" viewBox="0 0 22 22" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="3"></circle><path d="M11 2.5v2.5M11 17v2.5M2.5 11H5M17 11h2.5M5 5l1.8 1.8M15.2 15.2 17 17M5 17l1.8-1.8M15.2 6.8 17 5"></path></svg>')]
    return '<div class="tabbar">' + ''.join(f'<div class="tab{" on" if t == on else ""}">{svg}<span>{t}</span></div>' for t, svg in tabs) + '</div>'

def page(title, T, w, h, body):
    return f"""<!doctype html>
<html lang="zh-Hans">
<head>
<meta charset="utf-8">
<title>{title}</title>
<script src="./support.js"></script>
</head>
<body>
<x-dc>
<helmet>
<style>{css(T)}</style>
</helmet>
{body}
</x-dc>
<script type="text/x-dc" data-dc-script data-props='{{"$preview":{{"width":{w},"height":{h}}}}}'>
class Component extends DCLogic {{
renderVals() {{ return {{}}; }}
}}
</script>
</body>
</html>
"""

# ---------- 图形 ----------
def cell_svg(T, x, y, c, dd, ring=False):
    """一格的四种形：有数=ramp 实心格；无账=一枚小点（⛔ 不叫「没花」）；有账无数=inset 底+墨点；净退款=湖青格。"""
    a, _ = days.get(dd, (0, 0)); cx, cy = x + c / 2, y + c / 2
    if dd == REFUND_DAY: o = f'<rect x="{x:.1f}" y="{y:.1f}" width="{c}" height="{c}" rx="3" fill="{T["refund"]}"></rect>'
    elif dd in NONUM: o = f'<rect x="{x:.1f}" y="{y:.1f}" width="{c}" height="{c}" rx="3" fill="{T["nonum"]}"></rect><circle cx="{cx:.1f}" cy="{cy:.1f}" r="1.6" fill="{T["ink2"]}"></circle>'
    elif a > 0: o = f'<rect x="{x:.1f}" y="{y:.1f}" width="{c}" height="{c}" rx="3" fill="{T["heat"][level(a, dd)]}"></rect>'
    else: o = f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="1.3" fill="{T["dot"]}"></circle>'
    if ring: o += f'<rect x="{x - 1.7:.1f}" y="{y - 1.7:.1f}" width="{c + 3.4:.1f}" height="{c + 3.4:.1f}" rx="4.6" fill="none" stroke="{T["ink"]}" stroke-width="1.4"></rect>'
    return o

def heat_weeks(T, weeks, width):
    """GitHub 式：一列一周、周日在上；右缘停在今天（未来不画）。"""
    pitch = width / weeks; cell = round(pitch - 2.4, 2); top = 18
    last_sun = TODAY - dt.timedelta(days=(TODAY.weekday() + 1) % 7)
    first = last_sun - dt.timedelta(weeks=weeks - 1)
    out = [f'<svg width="{width}" height="{top + 7 * pitch:.1f}" viewBox="0 0 {width} {top + 7 * pitch:.1f}" font-family="{FONT}" role="img" aria-label="近 {weeks} 周每日支出热力图">']
    seen = None
    for c in range(weeks):
        for r in range(7):
            dd = first + dt.timedelta(days=c * 7 + r)
            if dd > TODAY: continue
            x, y = c * pitch, top + r * pitch
            if dd.day <= 7 and r == 0 and dd.month != seen:
                seen = dd.month; cur = (dd.month == TODAY.month)
                if x < width - 20: out.append(f'<text x="{x:.1f}" y="11" font-size="11" font-weight="{600 if cur else 400}" fill="{T["ink"] if cur else T["ink2"]}">{dd.month}月</text>')
            out.append(cell_svg(T, x, y, cell, dd, ring=(dd == TODAY)))
    out.append('</svg>')
    return ''.join(out)

def month_block(T, y, m, pitch, cell, label=True):
    """一个迷你月：7 列；未来日不画。返回 (svg 片段, 宽, 高)。"""
    first = dt.date(y, m, 1); lead = (first.weekday() + 1) % 7
    nd = ((first.replace(day=28) + dt.timedelta(days=4)).replace(day=1) - first).days
    top = 20 if label else 0; out = []
    if label:
        cur = (y, m) == (TODAY.year, TODAY.month)
        out.append(f'<text x="0" y="12" font-size="12" font-weight="{600 if cur else 500}" fill="{T["ink"] if cur else T["ink2"]}">{m}月</text>')
    for i in range(nd):
        dd = first + dt.timedelta(days=i); k = lead + i
        if dd > TODAY: continue
        out.append(cell_svg(T, (k % 7) * pitch, top + (k // 7) * pitch, cell, dd, ring=(dd == TODAY)))
    rows = (lead + nd + 6) // 7
    return ''.join(out), 7 * pitch - (pitch - cell), top + rows * pitch - (pitch - cell)

def bars(T, width=338, h=90):
    tot = [month_total(y, m) for y, m in MONTHS]; mx = max(tot); pitch = width / 12; bw = 20
    out = [f'<svg width="{width}" height="{h + 24}" viewBox="0 0 {width} {h + 24}" font-family="{FONT}" role="img" aria-label="近 12 个月支出柱图">']
    out.append(f'<line x1="0" y1="{h + .5}" x2="{width}" y2="{h + .5}" stroke="{T["stroke"]}" stroke-width="1"></line>')
    for i, t in enumerate(tot):
        bh = max(2, 72 * t / mx); x = i * pitch + (pitch - bw) / 2; cur = i == 11; ry = min(10, bh)
        out.append(f'<path d="M{x:.1f} {h}v-{bh - ry:.1f}a10 {ry:.1f} 0 0 1 20 0v{bh - ry:.1f}z" fill="{T["accent"] if cur else T["oldbar"]}"></path>')
        if cur:
            out.append(f'<text x="{width}" y="{h - bh - 6:.1f}" text-anchor="end" font-size="11" font-weight="600" fill="{T["ink"]}">{money(t)}</text>')
    for i in (0, 3, 6, 9, 11):
        y_, m_ = MONTHS[i]; cur = i == 11
        out.append(f'<text x="{i * pitch + pitch / 2:.1f}" y="{h + 17}" text-anchor="middle" font-size="11" font-weight="{600 if cur else 400}" fill="{T["ink"] if cur else T["ink2"]}">{m_}月</text>')
    out.append('</svg>')
    return ''.join(out)

def share_card(T):
    ramp = ['#063F2A', '#0A5037', '#0E6244', '#437D63', '#6C9883'] if T is LIGHT else ['#407A60', '#529879', '#64B893', '#82C5A6', '#9FD2B9']
    cats = [('日用', 30, ICON_BAG), ('订阅', 22, ICON_LOOP), ('交通', 20, ICON_BAG), ('餐饮', 15, ICON_FORK), ('购物', 13, ICON_BAG)]
    seg = ''.join(f'<div style="width: {p}%; background: {ramp[i]};"></div>' for i, (_, p, _) in enumerate(cats))
    rows = ''.join(f'<div class="row"><div class="tile">{ic}</div><div class="grow t17">{n}</div><div class="meta">{p}%</div><div class="amt15" style="width: 86px;">{money(SEP_TOTAL * p / 100)}</div></div>' for n, p, ic in cats[:2])
    return f'<div class="card"><div style="padding: 16px 16px 4px 16px;"><div style="display: flex; gap: 2px; height: 12px; border-radius: 6px; overflow: hidden;">{seg}</div></div>{rows}</div>'

# ---------- 热力页（v2）的板在文件末尾，依赖方案包里的部件 ----------
# =====================================================================
# 方案包（第二页）：现状折算档 / 第 1 步解闸 / 第 2 步节奏线 A·B / 第 4 步回顾页
# =====================================================================
FX = [1.34, 1.29, 1.41, 1.22, 1.30, 1.37, 1.26, 1.33, 1.28, 1.39, 1.24, 1.31]   # 样例：折算后 ÷ 纯 GBP
CONV = [month_total(y, m) * FX[i] for i, (y, m) in enumerate(MONTHS)]
CONV_SEP, CONV_AUG = CONV[11], CONV[10]
ICON_BUS = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M5 16V7a3 3 0 0 1 3-3h4a3 3 0 0 1 3 3v9M5 11h10"></path></svg>'
ICON_SHOP = '<svg width="18" height="18" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 8h11v7.5a1.5 1.5 0 0 1-1.5 1.5H6a1.5 1.5 0 0 1-1.5-1.5zM8 8V6.5a2 2 0 0 1 4 0"></path></svg>'
CATS = [('日用', 34, ICON_BAG, True), ('订阅', 25, ICON_LOOP, True), ('交通', 17, ICON_BUS, False), ('餐饮', 13, ICON_FORK, False), ('购物', 11, ICON_SHOP, False)]
MERCH = [('Tesco', 0.255, True), ('Greggs', 0.142, True), ('Argos', 0.118, False), ('Lidl', 0.061, False)]
def ramp(T): return ['#063F2A', '#0A5037', '#0E6244', '#437D63', '#6C9883'] if T is LIGHT else ['#407A60', '#529879', '#64B893', '#82C5A6', '#9FD2B9']

def bars_generic(T, totals, approx, width=338, h=90):
    mx = max(totals); pitch = width / 12; bw = 20
    out = [f'<svg width="{width}" height="{h + 24}" viewBox="0 0 {width} {h + 24}" font-family="{FONT}" role="img" aria-label="近 12 个月支出柱图">',
           f'<line x1="0" y1="{h + .5}" x2="{width}" y2="{h + .5}" stroke="{T["stroke"]}" stroke-width="1"></line>']
    for i, t in enumerate(totals):
        bh = max(2, 72 * t / mx); x = i * pitch + (pitch - bw) / 2; cur = i == 11; ry = min(10, bh)
        out.append(f'<path d="M{x:.1f} {h}v-{bh - ry:.1f}a10 {ry:.1f} 0 0 1 20 0v{bh - ry:.1f}z" fill="{T["accent"] if cur else T["oldbar"]}"></path>')
        if cur: out.append(f'<text x="{width}" y="{h - bh - 6:.1f}" text-anchor="end" font-size="11" font-weight="600" fill="{T["ink"]}">{"≈ " if approx else ""}{money(t)}</text>')
    for i in (0, 3, 6, 9, 11):
        cur = i == 11
        out.append(f'<text x="{i * pitch + pitch / 2:.1f}" y="{h + 17}" text-anchor="middle" font-size="11" font-weight="{600 if cur else 400}" fill="{T["ink"] if cur else T["ink2"]}">{MONTHS[i][1]}月</text>')
    out.append('</svg>'); return ''.join(out)

def cum_series(y, m, upto=None, k=1.0):
    first = dt.date(y, m, 1); out = [0.0]; s_ = 0.0; dd = first
    while dd.month == m and (upto is None or dd <= upto):
        s_ += days.get(dd, (0, 0))[0] * k; out.append(s_); dd += dt.timedelta(days=1)
    return out

def pace_svg(T, w, h, big=False, k_cur=1.0, k_prev=1.0):
    """本期逐日累计线（accent）+ 上期累计线（暖灰）；横轴画满整期，未到的日子留空。"""
    cur = cum_series(2026, 9, TODAY, k_cur); prev = cum_series(2026, 8, None, k_prev); N = 31
    ymax = max(prev[-1], cur[-1]) * 1.04; top = 8 if big else 5; base = h - (16 if big else 1)
    X = lambda i: i / N * w; Y = lambda v: base - v / ymax * (base - top)
    path = lambda arr: 'M' + ' L'.join(f'{X(i):.1f} {Y(v):.1f}' for i, v in enumerate(arr))
    out = [f'<svg width="{w}" height="{h}" viewBox="0 0 {w} {h}" style="overflow: visible;" font-family="{FONT}" role="img" aria-label="本月逐日累计支出，对比上月">',
           f'<line x1="0" y1="{base + .5}" x2="{w}" y2="{base + .5}" stroke="{T["stroke"]}" stroke-width="1"></line>']
    for d_ in (7, 14, 21, 28):
        out.append(f'<line x1="{X(d_):.1f}" y1="{base - 3}" x2="{X(d_):.1f}" y2="{base + .5}" stroke="{T["future"]}" stroke-width="1"></line>')
    out.append(f'<path d="{path(prev)}" fill="none" stroke="{T["oldbar"]}" stroke-width="{1.5 if big else 1.25}" stroke-linejoin="round" stroke-linecap="round"></path>')
    out.append(f'<path d="{path(cur)}" fill="none" stroke="{T["accent"]}" stroke-width="{2.5 if big else 2}" stroke-linejoin="round" stroke-linecap="round"></path>')
    ex, ey = X(len(cur) - 1), Y(cur[-1])
    out.append(f'<circle cx="{ex:.1f}" cy="{ey:.1f}" r="{5.5 if big else 4.5}" fill="{T["page"]}"></circle><circle cx="{ex:.1f}" cy="{ey:.1f}" r="{3.5 if big else 3}" fill="{T["accent"]}"></circle>')
    if big:
        out.append(f'<text x="{w}" y="{Y(prev[-1]) - 6:.1f}" text-anchor="end" font-size="11" fill="{T["ink2"]}">8月</text>')
        out.append(f'<text x="{ex + 9:.1f}" y="{ey + 4:.1f}" font-size="11" font-weight="600" fill="{T["ink"]}">9月</text>')
        for d_, lab in ((1, '1日'), (15, '15日'), (30, '30日')):
            out.append(f'<text x="{X(d_):.1f}" y="{h - 1}" text-anchor="{"start" if d_ == 1 else "middle" if d_ == 15 else "end"}" font-size="11" fill="{T["ink2"]}">{lab}</text>')
    out.append('</svg>'); return ''.join(out)

def share_card_full(T, total, inrow, approx_rows=True):
    r = ramp(T)
    seg = ''.join(f'<div style="width: {p}%; background: {r[i]};"></div>' for i, (_, p, _, _) in enumerate(CATS))
    rows = []
    for i, (n, p, ic, ap) in enumerate(CATS):
        mid = f'<div style="width: 64px; height: 6px; display: flex;"><div style="width: {max(6, p / CATS[0][1] * 64):.0f}px; height: 6px; border-radius: 3px; background: {r[i]};"></div></div>' if inrow else ''
        amt = ('<span style="color: ' + T['ink2'] + '; font-weight: 500;">≈ </span>' if (ap and approx_rows) else '') + money(total * p / 100)
        rows.append(f'<div class="row"><div class="tile">{ic}</div><div class="grow t17">{n}</div>{mid}<div class="meta" style="width: 34px; text-align: right;">{p}%</div><div class="amt15" style="width: 96px;">{amt}</div></div>')
    return f'<div class="card"><div style="padding: 16px 16px 4px 16px;"><div style="display: flex; gap: 2px; height: 12px; border-radius: 6px; overflow: hidden;">{seg}</div></div>{"".join(rows)}</div>'

def merch_card(T, total, visible):
    rows = []
    for n, f_, ap in MERCH:
        amt = ('<span style="color: ' + T['ink2'] + '; font-weight: 500;">≈ </span>' if ap else '') + money(total * f_)
        wpct = f_ / MERCH[0][1] * 100
        if visible:
            rows.append(f'<div class="row" style="align-items: flex-start;"><div class="grow" style="display: flex; flex-direction: column; gap: 7px;"><div class="t17">{n}</div><div style="height: 6px; border-radius: 3px; width: {wpct * 0.78:.0f}%; background: {T["oldbar"]};"></div></div><div class="amt15" style="font-size: 17px;">{amt}</div></div>')
        else:
            rows.append(f'<div class="row" style="position: relative;"><div style="position: absolute; left: 16px; top: 4px; bottom: 4px; width: {wpct * 0.7:.0f}%; border-radius: 10px; background: {"#F1EFEA" if T is LIGHT else "#2A2825"};"></div><div class="grow t17" style="position: relative;">{n}</div><div class="amt15" style="position: relative; font-size: 17px;">{amt}</div></div>')
    return f'<div class="card">{"".join(rows)}</div>'

def nav_analysis(T):
    return f'<div class="nav"><button class="nav-month" aria-label="切换月份"><span>9月</span><span style="color: {T["ink2"]}; display: flex;">{CHEV_D}</span></button><button class="glass" aria-label="日历">{ICON_CAL}</button></div>'

def meta_conv(T):
    d_ = CONV_SEP - CONV_AUG
    return f'<div class="meta">{"↘" if d_ < 0 else "↗"} 比上月 {"−" if d_ < 0 else "+"}{money(abs(d_))} · 共 {SEP_COUNT} 笔 · ≈ 按9月18日汇率折算</div>'

SEG_CONV = '<div class="paper"><div class="seg"><div class="on">折算</div><div>GBP</div><div>EUR</div></div></div>'

def board_now(T):
    return f"""<div class="phone" style="width: 402px; height: 874px;">{nav_analysis(T)}
<div class="content">
<div class="paper" style="display: flex; flex-direction: column; gap: 4px;">
<div class="eyebrow"><span>本月合计</span><a href="#review">本月至今 {CHEV_R}</a></div>
<div class="hero"><span style="color: {T['ink2']}; font-weight: 600; font-size: 24px;">≈ </span>{money(CONV_SEP)}</div>
{meta_conv(T)}
</div>
<div style="height: 16px;"></div>{SEG_CONV}
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>支出占比 · 5 个分类</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{share_card_full(T, CONV_SEP, False)}</div>
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>消费最多</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{merch_card(T, CONV_SEP, False)}</div>
</div>{tabbar('分析')}</div>"""

def board_step1(T, pace=False):
    pace_block = f"""<div style="height: 28px;"></div>
<div class="paper" style="display: flex; flex-direction: column; gap: 10px;"><div class="eyebrow"><span>本月累计 · 对比 8月</span></div>{pace_svg(T, 338, 104, big=True, k_cur=FX[11], k_prev=FX[10])}</div>""" if pace else ''
    return f"""<div class="phone" style="width: 402px; height: 874px;">{nav_analysis(T)}
<div class="content">
<div class="paper" style="display: flex; flex-direction: column; gap: 8px;">
<div class="eyebrow"><span>近 12 个月</span><a href="#review">本月至今 {CHEV_R}</a></div>
{bars_generic(T, CONV, True)}
{meta_conv(T)}
</div>
<div style="height: 16px;"></div>{SEG_CONV}{pace_block}
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>支出占比 · 5 个分类</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{share_card_full(T, CONV_SEP, False)}</div>
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>消费最多</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{merch_card(T, CONV_SEP, False)}</div>
</div>{tabbar('分析')}</div>"""

def board_ledger(T, right):
    """机主日常的账单页 = 折算档：≈ 大数字 + 一整行长附注。right = 'pace' | 'cal' | None。"""
    d_ = CONV_SEP - CONV_AUG
    if right == 'pace': g = f'<div style="line-height: 0; padding: 0 0 6px 0;">{pace_svg(T, 112, 52, k_cur=FX[11], k_prev=FX[10])}</div>'
    elif right == 'cal':
        frag, w, h = month_block(T, 2026, 9, 12.5, 10.5, label=False)
        g = f'<a href="CalendarYear.dc.html" aria-label="本月每日支出，打开日历" style="display: block; line-height: 0; padding: 0 0 4px 0;"><svg width="{w + 4:.1f}" height="{h + 4:.1f}" viewBox="-2 -2 {w + 4:.1f} {h + 4:.1f}" role="img">{frag}</svg></a>'
    else: g = ''
    def txrow(icon, name, cat, amt): return f'<div class="row"><div class="tile">{icon}</div><div class="grow"><div class="t17">{name}</div><div class="sub">{cat}</div></div><div class="amt">{amt}</div></div>'
    a_today, _ = days[TODAY]; a_yest, _ = days[TODAY - dt.timedelta(days=1)]
    return f"""<div class="phone" style="width: 402px; height: 874px;">
<div class="nav"><button class="nav-month" aria-label="切换月份"><span>9月</span><span style="color: {T['ink2']}; display: flex;">{CHEV_D}</span></button>
<div style="display: flex; gap: 10px;"><button class="glass" aria-label="记账助手">{ICON_SPARK}</button><button class="glass" aria-label="记一笔">{ICON_PLUS}</button><button class="glass" aria-label="搜索">{ICON_SEARCH}</button></div></div>
<div class="content">
<div class="paper" style="display: flex; align-items: flex-end; justify-content: space-between; gap: 12px;">
<div style="display: flex; flex-direction: column; gap: 2px;"><div class="meta">已花 · {SEP_COUNT} 笔</div>
<div class="hero"><span style="color: {T['ink2']}; font-weight: 600; font-size: 24px;">≈ </span>{money(CONV_SEP)}</div></div>{g}</div>
<div style="height: 2px;"></div>
<div class="paper"><div class="meta">{'↘' if d_ < 0 else '↗'} 比8月 {'−' if d_ < 0 else '+'}{money(abs(d_))} · ≈ 按9月18日汇率折算</div></div>
<div style="height: 24px;"></div>
<div class="paper"><div class="eyebrow"><span>本月</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap"><div class="card"><div class="row"><div class="tile">{ICON_REVIEW}</div><div class="grow t17" style="font-weight: 500;">8月的回顾好了</div><span style="color: {T['ink3']}; display: flex;">{CHEV_R}</span></div></div></div>
<div style="height: 28px;"></div>
<div class="paper"><div class="eyebrow"><span>今天</span><span style="font-variant-numeric: tabular-nums;">{money(a_today)}</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap"><div class="card">{txrow(ICON_FORK, 'Pret A Manger', '餐饮', money(round(a_today * 0.28, 2)))}{txrow(ICON_BAG, 'Lidl', '日用', money(round(a_today * 0.72, 2)))}</div></div>
<div style="height: 28px;"></div>
<div class="paper"><div class="eyebrow"><span>昨天</span><span style="font-variant-numeric: tabular-nums;">≈ {money(a_yest + 27.03)}</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap"><div class="card">{txrow(ICON_LOOP, 'Spotify', '订阅', '£11.99')}{txrow(ICON_FORK, 'Carrefour', '日用', '<span style="color: ' + T['ink2'] + '; font-weight: 500;">≈ </span>£27.03')}{txrow(ICON_BAG, 'Tesco', '日用', money(max(0, round(a_yest - 11.99, 2))))}{txrow(ICON_BAG, 'Sainsburys', '日用', '£18.12')}</div></div>
</div>{tabbar('账单')}</div>"""

def board_review(T):
    first = dt.date(2026, 8, 1); vals = [days[first + dt.timedelta(days=i)][0] for i in range(31)]
    mx = max(vals); imax = vals.index(mx); w, h = 338, 72; pitch = w / 31; bw = 7
    rects = [f'<line x1="0" y1="{h + .5}" x2="{w}" y2="{h + .5}" stroke="{T["stroke"]}" stroke-width="1"></line>']
    for i, v in enumerate(vals):
        if v <= 0: continue
        bh = max(2, (h - 16) * v / mx); x = i * pitch + (pitch - bw) / 2
        rects.append(f'<rect x="{x:.1f}" y="{h - bh:.1f}" width="{bw}" height="{bh:.1f}" rx="1.5" fill="{T["accent"] if i == imax else T["oldbar"]}"></rect>')
    x = imax * pitch + pitch / 2
    rects.append(f'<text x="{0 if x < 60 else (w if x > w - 60 else x):.1f}" y="{h - (h - 16) - 5:.1f}" text-anchor="{"start" if x < 60 else ("end" if x > w - 60 else "middle")}" font-size="11" font-weight="600" fill="{T["ink"]}">8月{imax + 1}日 · {money(mx)}</text>')
    for d_, anchor in ((1, 'start'), (15, 'middle'), (31, 'end')):
        rects.append(f'<text x="{(d_ - 1) * pitch + (0 if d_ == 1 else pitch / 2 if d_ == 15 else pitch):.1f}" y="{h + 16}" text-anchor="{anchor}" font-size="11" fill="{T["ink2"]}">{d_}日</text>')
    chart = f'<svg width="{w}" height="{h + 20}" viewBox="0 0 {w} {h + 20}" style="overflow: visible;" font-family="{FONT}" role="img" aria-label="8月每日支出">{"".join(rects)}</svg>'
    r = ramp(T); top = [('日用', 34), ('订阅', 25), ('交通', 17)]
    toprows = ''.join(f'<div style="padding: 12px 16px; display: flex; flex-direction: column; gap: 8px;{" border-top: 0.5px solid " + T["stroke"] + ";" if i else ""}"><div style="display: flex; align-items: baseline; gap: 8px;"><span class="sub" style="width: 10px;">{i + 1}</span><span style="width: 8px; height: 8px; border-radius: 4px; background: {r[i * 2]}; align-self: center;"></span><span class="t17 grow" style="font-weight: 500;">{n}</span><span class="amt15" style="font-size: 17px;">{money(AUG_TOTAL * p / 100)}</span></div><div style="display: flex; align-items: center; gap: 10px;"><div class="grow" style="height: 6px; border-radius: 3px; background: {T["seg"]};"><div style="width: {p}%; height: 6px; border-radius: 3px; background: {T["accent"]};"></div></div><span class="sub" style="width: 30px; text-align: right;">{p}%</span></div></div>' for i, (n, p) in enumerate(top))
    ICON_X = '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M3 3l10 10M13 3L3 13"></path></svg>'
    ICON_SHARE = '<svg width="18" height="20" viewBox="0 0 18 20" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M9 12V2M5.5 5 9 1.5 12.5 5M4 9H3a1 1 0 0 0-1 1v8a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-8a1 1 0 0 0-1-1h-1"></path></svg>'
    return f"""<div style="width: 402px; height: 874px; background: {'#C9C8C5' if T is LIGHT else '#0B0A09'}; position: relative; overflow: hidden;">
<div class="phone" style="position: absolute; left: 0; top: 62px; width: 402px; height: 812px; border-radius: 38px 38px 0 0;">
<div style="position: absolute; right: 16px; top: 16px; display: flex; gap: 12px;"><button class="glass" aria-label="分享">{ICON_SHARE}</button><button class="glass" aria-label="关闭">{ICON_X}</button></div>
<div class="content" style="top: 78px;">
<div class="cardwrap"><div style="font-size: 34px; line-height: 41px; font-weight: 700;">8月</div><div class="meta">{month_count(2026, 8)} 笔 · 记了 {sum(1 for i in range(31) if vals[i] > 0)} 天</div></div>
<div style="height: 20px;"></div>
<div class="paper" style="display: flex; flex-direction: column; gap: 2px;"><div class="meta">总支出</div><div class="hero">{money(AUG_TOTAL)}</div></div>
<div style="height: 24px;"></div>
<div class="paper" style="display: flex; flex-direction: column; gap: 10px;"><div class="eyebrow"><span>每日</span></div>{chart}</div>
<div style="height: 28px;"></div>
<div class="paper"><div class="eyebrow"><span>花得最多</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap"><div class="card">{toprows}</div></div>
<div style="height: 28px;"></div>
<div class="paper"><div class="eyebrow"><span>最大一笔</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap"><div class="card"><div class="row"><div class="grow"><div class="t17" style="font-weight: 500;">IKEA</div><div class="sub">2026年8月{imax + 1}日</div></div><div class="amt">{money(mx * 0.62)}</div></div></div></div>
</div></div></div>"""


# =====================================================================
# 热力页（v2）：全页分析页（折算档，底部「每日」卡）/ 日历页年视图 / 账单页小月历（备选）/ 格子的形
# =====================================================================
def heat_card(T):
    return f'<a href="CalendarYear.dc.html" aria-label="每日支出，打开日历" class="card" style="padding: 16px 16px 14px 16px; line-height: 0; color: inherit;">{heat_weeks(T, 26, 338)}</a>'

def board_full(T, pace=False, H=1320):
    pace_block = f"""<div style="height: 28px;"></div>
<div class="paper" style="display: flex; flex-direction: column; gap: 10px;"><div class="eyebrow"><span>本月累计 · 对比 8月</span></div>{pace_svg(T, 338, 96, big=True, k_cur=FX[11], k_prev=FX[10])}</div>""" if pace else ''
    return f"""<div class="phone" style="width: 402px; height: {H}px;">{nav_analysis(T)}
<div class="content">
<div class="paper" style="display: flex; flex-direction: column; gap: 8px;">
<div class="eyebrow"><span>近 12 个月</span><a href="#review">本月至今 {CHEV_R}</a></div>
{bars_generic(T, CONV, True)}
{meta_conv(T)}
</div>
<div style="height: 16px;"></div>{SEG_CONV}{pace_block}
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>支出占比 · 5 个分类</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{share_card_full(T, CONV_SEP, False)}</div>
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>消费最多</span></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{merch_card(T, CONV_SEP, False)}</div>
<div style="height: 32px;"></div>
<div class="paper"><div class="eyebrow"><span>每日 · 近 26 周</span><a href="CalendarYear.dc.html">日历 {CHEV_R}</a></div></div><div style="height: 8px;"></div>
<div class="cardwrap">{heat_card(T)}</div>
</div></div>"""

def board_year(T):
    pitch, cell = 15.0, 12.5; bw = 7 * pitch - (pitch - cell); gapx = (338 - 3 * bw) / 2; bh = 20 + 6 * pitch; gapy = 14
    parts = []
    for i, (y, m) in enumerate(MONTHS):
        frag, _, _ = month_block(T, y, m, pitch, cell)
        parts.append(f'<g transform="translate({(i % 3) * (bw + gapx):.1f} {(i // 3) * (bh + gapy):.1f})">{frag}</g>')
    Hh = 4 * bh + 3 * gapy - 10
    return f"""<div class="phone" style="width: 402px; height: 874px;">
<div class="nav"><a class="glass" href="Main.dc.html" aria-label="返回">{CHEV_L}</a>
<div class="seg" style="width: 132px;"><div>月</div><div class="on">年</div></div>
<div style="width: 44px;"></div></div>
<div class="content" style="top: 130px;">
<div class="cardwrap"><div class="card" style="padding: 18px 16px 16px 16px; line-height: 0;">
<svg width="338" height="{Hh:.0f}" viewBox="0 0 338 {Hh:.0f}" style="overflow: visible;" font-family="{FONT}" role="img" aria-label="近 12 个月每日支出热力图">{''.join(parts)}</svg>
</div></div>
</div>{tabbar('分析')}</div>"""

def board_states():
    def sw(T, inner, label): return f'<div style="display: flex; flex-direction: column; align-items: center; gap: 8px; width: 62px;"><svg width="28" height="28" viewBox="0 0 28 28">{inner}</svg><div style="font-size: 12px; color: {T["ink2"]};">{label}</div></div>'
    def panel(T, name):
        lv = ''.join(sw(T, f'<rect x="0" y="0" width="28" height="28" rx="7" fill="{T["heat"][i]}"></rect>', str(i)) for i in range(1, 5))
        sp = (sw(T, f'<circle cx="14" cy="14" r="3" fill="{T["dot"]}"></circle>', '无账')
              + sw(T, f'<rect x="0" y="0" width="28" height="28" rx="7" fill="{T["nonum"]}"></rect><circle cx="14" cy="14" r="3.4" fill="{T["ink2"]}"></circle>', '有账无数')
              + sw(T, f'<rect x="0" y="0" width="28" height="28" rx="7" fill="{T["refund"]}"></rect>', '净退款')
              + sw(T, f'<rect x="3" y="3" width="22" height="22" rx="5.5" fill="{T["heat"][3]}"></rect><rect x="0.8" y="0.8" width="26.4" height="26.4" rx="7.4" fill="none" stroke="{T["ink"]}" stroke-width="1.6"></rect>', '今天'))
        return f"""<div style="flex: 1; box-sizing: border-box; padding: 24px; background: {T['page']}; color: {T['ink']}; display: flex; flex-direction: column; gap: 12px;">
<div style="font-size: 13px; color: {T['ink2']};">{name}</div>
<div class="card" style="padding: 20px; gap: 20px; background: {T['card']}; border-radius: 16px; border: 0.5px solid {T['stroke']}; display: flex; flex-direction: column;">
<div style="display: flex; flex-direction: column; gap: 10px;"><div style="font-size: 13px; font-weight: 600;">四档 · 少 → 多（跟当月比）</div><div style="display: flex;">{lv}</div></div>
<div style="display: flex; flex-direction: column; gap: 10px;"><div style="font-size: 13px; font-weight: 600;">另外四种格子</div><div style="display: flex;">{sp}</div></div>
</div></div>"""
    return f'<div style="width: 884px; height: 340px; display: flex; font-family: {FONT};">{panel(LIGHT, "浅色")}{panel(DARK, "暗色")}</div>'

os.makedirs(OUT, exist_ok=True)
boards = [
    ('Main.dc.html', 'A · 分析页整页（你日常的折算档）— 新增的只有最底下「每日」那张卡', LIGHT, board_full(LIGHT), 402, 1320, 'heat'),
    ('AnalysisDark.dc.html', 'A · 暗色', DARK, board_full(DARK), 402, 1320, 'heat'),
    ('CalendarYear.dc.html', 'C · 日历页加「年」— 点一个月进月视图', LIGHT, board_year(LIGHT), 402, 874, 'heat'),
    ('Ledger.dc.html', 'B · 备选：账单页大数字右侧放本月小月历', LIGHT, board_ledger(LIGHT, 'cal'), 402, 874, 'heat'),
    ('States.dc.html', '格子的形', LIGHT, board_states(), 884, 340, 'heat'),
    ('PlanNow.dc.html', '现在 · 分析页折算档（你每天看到的）', LIGHT, board_now(LIGHT), 402, 874, 'plan'),
    ('PlanStep1.dc.html', '① 已拍板 · 折算档也画 12 根柱（带 ≈）', LIGHT, board_step1(LIGHT), 402, 874, 'plan'),
    ('PlanStep2A.dc.html', '② 节奏线 · 放账单页大数字右侧（推荐）', LIGHT, board_ledger(LIGHT, 'pace'), 402, 874, 'plan'),
    ('PlanStep2B.dc.html', '② 节奏线 · 备选：放分析页', LIGHT, board_step1(LIGHT, pace=True), 402, 874, 'plan'),
    ('PlanReview.dc.html', '③ 月回顾 · 每日柱', LIGHT, board_review(LIGHT), 402, 874, 'plan'),
    ('PlanStep1Dark.dc.html', '① + ② 暗色', DARK, board_step1(DARK, pace=True), 402, 874, 'plan'),
]
idx = {"v": 3, "createdOnFiles": {"v": 1, "at": "2026-09-20T12:00:00Z"}, "title": "Smart Tally 热力日历设计",
       "launch": {"view": "canvas", "page": "heat"}, "pages": [{"id": "heat", "name": "热力日历"}, {"id": "plan", "name": "图表方案包"}],
       "boards": {}, "order": [], "notes": {}, "designSystems": []}
xs = {'heat': 0, 'plan': 0}
for name, title, T, body, w, h, pg in boards:
    open(os.path.join(OUT, name), 'w').write(page(title, T, w, h, body))
    if name == 'States.dc.html': idx['boards'][name] = {"x": 0, "y": 1320 + 120, "w": w, "h": h, "title": title, "page": pg}
    else:
        idx['boards'][name] = {"x": xs[pg], "y": 0, "w": w, "h": h, "title": title, "page": pg}; xs[pg] += w + 80
    idx['order'].append(name)
idx['notes']['t'] = {"x": 0, "y": -300, "text": "热力日历 · v2", "kind": "title1", "maxW": 1848, "page": "heat"}
idx['notes']['t2'] = {"x": 0, "y": -300, "text": "图表方案包 · 现在 → 每一步之后", "kind": "title1", "maxW": 2812, "page": "plan"}
json.dump(idx, open(os.path.join(OUT, 'canvas.json'), 'w'), ensure_ascii=False, indent=1)
print('9月', money(SEP_TOTAL), SEP_COUNT, '笔 | 折算', money(CONV_SEP), '| 有账无数样例', len(NONUM), '天')

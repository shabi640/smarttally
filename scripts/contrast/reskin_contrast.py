#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""A6 · 静墨 Ink & Sage 对比度全表实算 + refund 定稿候选。

跑法：python3 reskin_contrast.py            （全表）
      python3 reskin_contrast.py refund     （只跑退款那一节）
内核与校准见 contrast_core.py / calibrate.py（51/57 逐位对上仓库既有实测值）。
"""

import sys
from contrast_core import (contrast, over, lerp_hex, ds_ramp, oklch2hex, hex2oklch,
                           mix_perceptual, de_ok, de2000, luminance, hex2rgb)

# ============================== 底 ==============================

LIGHT_GROUNDS = [('page',    '#F5F4F1'),
                 ('page表单', '#FBFAF8'),
                 ('card',    '#FFFFFF'),
                 ('inset',   '#F1EFEA'),
                 ('chip',    '#F3F1EC')]

DARK_GROUNDS = [('page',  '#171614'),
                ('card',  '#211F1C'),
                ('inset', '#2C2A24')]

BODY, LARGE, GRAPHIC = 4.5, 3.0, 3.0


def row(fg, grounds, threshold, note=''):
    cells = []
    worst = 999.0
    for name, bg in grounds:
        c = contrast(fg, bg)
        worst = min(worst, c)
        flag = '' if c + 1e-9 >= threshold else ' ✗'
        cells.append(f'{name} {c:.2f}{flag}')
    ok = 'PASS' if worst + 1e-9 >= threshold else 'FAIL'
    print(f'  {fg}  [{ok} @{threshold}]  ' + ' | '.join(cells) + (f'   {note}' if note else ''))
    return worst


def head(t):
    print()
    print('=' * 86)
    print(t)
    print('=' * 86)


def sub(t):
    print()
    print('--- ' + t + ' ' + '-' * max(0, 80 - len(t)))


# ============================== §6 Token 定稿表 ==============================

def section_tokens():
    head('1 · §6 Token 定稿表逐对实算（浅档；正文 4.5 / ≥18pt 与图形 3.0）')

    sub('浅色 · 文字 token（门槛 4.5）')
    row('#1C1B18', LIGHT_GROUNDS, BODY, 'Ink.primary')
    row('#6E6B63', LIGHT_GROUNDS, BODY, 'Ink.secondary（定稿，取代设计稿 #8A867D）')
    row('#57544C', LIGHT_GROUNDS, BODY, '（设计稿高频值，未进定稿表——供参考）')
    row('#005639', LIGHT_GROUNDS, BODY, 'accentInk（绿字）')
    row('#0E6244', LIGHT_GROUNDS, BODY, 'accent（做文字时；新色够深，浅档不必再分两支）')

    sub('浅色 · ≥18pt / 装饰 token（门槛 3.0）')
    row('#8A867D', LIGHT_GROUNDS, LARGE, 'Ink.tertiary（五底全过 3.0，但无一处到 4.5 → 只许 ≥18pt 或装饰）')
    row('#A8A49B', LIGHT_GROUNDS, LARGE, '设计稿账单副行值 —— H2 判死，任何底都不过')
    row('#C9C6BE', LIGHT_GROUNDS, 1.0, '分隔线/描边（无门槛，只记数）')

    sub('浅色 · 实心底上的前景')
    for fill, label in [('#0E6244', 'accentFill=accent'), ('#005639', 'accentFill=accentInk 档')]:
        print(f'  白字 on {fill}({label}): {contrast("#FFFFFF", fill):.2f}  '
              f'[{"PASS" if contrast("#FFFFFF", fill) >= BODY else "FAIL"} @4.5]')
    print(f'  近黑 #141410 on #0E6244: {contrast("#141410", "#0E6244"):.2f}  '
          f'← ⛔ 浅档实心钮不许用近黑字')

    head('2 · §6 Token 定稿表逐对实算（深档）')

    sub('深色 · 文字 token（门槛 4.5）')
    row('#F2F0EB', DARK_GROUNDS, BODY, 'Ink.primary')
    row('#A8A49B', DARK_GROUNDS, BODY, 'Ink.secondary')
    row('#64B893', DARK_GROUNDS, BODY, 'accent / accentInk（深档同值）')

    sub('深色 · ≥18pt / 装饰（门槛 3.0）')
    row('#8B877E', DARK_GROUNDS, LARGE, 'Ink.tertiary')
    row('#8B877E', DARK_GROUNDS, BODY, '（同色按正文门槛复核）')
    row('#3A3833', DARK_GROUNDS, 1.0, '深档分隔线（无门槛）')

    sub('深色 · 实心底上的前景（H3）')
    print(f'  近黑 #141410 on #64B893: {contrast("#141410", "#64B893"):.2f}  [PASS @4.5]  ← H3 定稿')
    print(f'  白字   #FFFFFF on #64B893: {contrast("#FFFFFF", "#64B893"):.2f}  [FAIL @4.5] ← H3 判死的那个值')
    print(f'  白字   #FFFFFF on #0E6244（深档若沿用浅档实心底）: '
          f'{contrast("#FFFFFF", "#0E6244"):.2f} —— 可用，但深档实心钮该抬亮，见报告 §7')

    sub('卡恒比页亮（宪章⑦ 表面极性）')
    for a, b, lbl in [('#FFFFFF', '#F5F4F1', '浅 card vs page'),
                      ('#F1EFEA', '#F5F4F1', '浅 inset vs page'),
                      ('#211F1C', '#171614', '深 card vs page'),
                      ('#2C2A24', '#211F1C', '深 inset vs card')]:
        ya, yb = luminance(a), luminance(b)
        print(f'  {lbl}: {a} Y={ya:.4f} vs {b} Y={yb:.4f} → '
              f'{"卡更亮 ✓" if ya > yb else "⚠️ 反了"}  比值 {contrast(a, b):.3f}:1')


# ============================== 图表明度阶 ==============================

def _ramp_report(base, card, label, deepen, lighten, threshold=GRAPHIC):
    shades = ds_ramp(base, 5, deepen, lighten)
    print(f'  {label}  base {base}  deepen {deepen} / lighten {lighten}  底 {card}')
    worst = 999
    for i, s in enumerate(shades):
        c = contrast(s, card)
        worst = min(worst, c)
        adj = f'  相邻 {contrast(s, shades[i-1]):.2f}:1' if i else ''
        print(f'    档{i+1} {s}  压卡 {c:.2f}{"" if c >= threshold else " ✗"}{adj}')
    print(f'    → 最差档 {worst:.2f}:1  [{"PASS" if worst >= threshold else "FAIL"} @{threshold}]')
    return shades, worst


def section_ramp():
    head('3 · 图表明度阶（DS.Chart.ramp 结构：maxRampSteps=5，Oklab 混黑/混白，溢出另给）')

    sub('3.1 现状对照（蓝，deepen .22 / lighten .46）—— 现役 ramp 本身就不满足 3:1 图形门槛')
    _ramp_report('#0088FF', '#FFFFFF', '现役浅', 0.22, 0.46)
    _ramp_report('#0091FF', '#1C1C1E', '现役暗', 0.22, 0.46)

    sub('3.2 方案 N（Naive）：只换基色，常数不动')
    _ramp_report('#0E6244', '#FFFFFF', '松绿浅', 0.22, 0.46)
    _ramp_report('#64B893', '#211F1C', '松绿暗', 0.22, 0.46)

    sub('3.3 常数搜索：deepen/lighten 的可行域（浅深两档 5 档全部 ≥ 门槛，跨度最大）')
    print('  门槛 | deepen/lighten | 浅最差 | 深最差 | 浅两端跨度 | 深两端跨度')
    picks = {}
    for floor in (3.00, 3.10, 3.20, 3.30, 3.40, 3.50):
        best = None
        for dp in [round(x * 0.005, 3) for x in range(10, 81)]:
            for lt in [round(x * 0.005, 3) for x in range(10, 101)]:
                sl = ds_ramp('#0E6244', 5, dp, lt)
                sd = ds_ramp('#64B893', 5, dp, lt)
                wl = min(contrast(s, '#FFFFFF') for s in sl)
                wd = min(contrast(s, '#211F1C') for s in sd)
                if wl >= floor and wd >= floor:
                    span = min(contrast(sl[0], sl[-1]), contrast(sd[0], sd[-1]))
                    if best is None or span > best[0]:
                        best = (span, dp, lt, wl, wd,
                                contrast(sl[0], sl[-1]), contrast(sd[0], sd[-1]))
        if best:
            picks[floor] = best
            print(f'  {floor:.2f} | {best[1]:.3f}/{best[2]:.3f} | {best[3]:5.2f} | {best[4]:5.2f} '
                  f'| {best[5]:5.2f}:1 | {best[6]:5.2f}:1')
        else:
            print(f'  {floor:.2f} | —— 无解')
    print('  （对照：现役蓝浅档两端跨度 '
          f'{contrast(ds_ramp("#0088FF")[0], ds_ramp("#0088FF")[-1]):.2f}:1，'
          f'暗档 {contrast(ds_ramp("#0091FF")[0], ds_ramp("#0091FF")[-1]):.2f}:1 '
          '—— 但那一套本身有两档不过 3:1）')

    DP, LT = 0.26, 0.36
    sub(f'3.4 方案 A（推荐）：结构不动，两常数重定为 deepen {DP} / lighten {LT}')
    sl, _ = _ramp_report('#0E6244', '#FFFFFF', '松绿浅', DP, LT)
    sd, _ = _ramp_report('#64B893', '#211F1C', '松绿暗', DP, LT)
    print('  相邻档 ΔEok（>2 约合「一眼分得开」）：')
    print('    浅 ' + ' / '.join(f'{de_ok(sl[i], sl[i-1]):.1f}' for i in range(1, 5)))
    print('    暗 ' + ' / '.join(f'{de_ok(sd[i], sd[i-1]):.1f}' for i in range(1, 5)))
    print('  逐档也在页底复算（环图卡内 = card；但分析页部分图直接压 page）：')
    print('    浅压 page #F5F4F1：' + ' / '.join(f'{contrast(s, "#F5F4F1"):.2f}' for s in sl))
    print('    暗压 page #171614：' + ' / '.join(f'{contrast(s, "#171614"):.2f}' for s in sd))
    print('\n  逐档 hex（写进注释用）：')
    print('    浅 ' + ' → '.join(sl))
    print('    暗 ' + ' → '.join(sd))

    sub('3.5 溢出灰（第 6 档起的「其余」）')
    print('  审计 §6 提名浅档 #DAD7CF —— 复算：')
    for nm, bg in [('card', '#FFFFFF'), ('page', '#F5F4F1')]:
        print(f'    #DAD7CF 压 {nm} {bg}: {contrast("#DAD7CF", bg):.2f}  '
              f'[{"PASS" if contrast("#DAD7CF", bg) >= 3 else "FAIL"} @3.0]')
    print('  → 不过图形门槛。按同一条 3:1 底线另算一支暖中性灰：')
    for cand in ['#8C877C', '#847F74', '#7C776C', '#767268']:
        L, C, h = hex2oklch(cand)
        print(f'    {cand} oklch({L:.3f} {C:.3f} {h:.0f})  压白卡 {contrast(cand, "#FFFFFF"):.2f}  '
              f'压页 {contrast(cand, "#F5F4F1"):.2f}  '
              f'与浅档最浅档 {sl[-1]} 相邻 {contrast(cand, sl[-1]):.2f}  ΔEok {de_ok(cand, sl[-1]):.1f}')
    print()
    print('  深档溢出灰候选（压 #211F1C 要 ≥3:1，且与最亮档拉开）：')
    for cand in ['#8B877E', '#948F85', '#9C978C', '#A8A49B']:
        print(f'    {cand}  压卡 {contrast(cand, "#211F1C"):.2f}  '
              f'与暗档最亮档 {sd[-1]} 相邻 {contrast(cand, sd[-1]):.2f}  ΔEok {de_ok(cand, sd[-1]):.1f}')


# ============================== refund ==============================

CAND = {
    # 名字: (浅 hex, 暗 hex, 一句话)
    'R-A 翡翠': ('#0F7A50', '#4FD08A', '同族更亮更艳一档：色相仅 -8°，靠彩度+明度分'),
    'R-B 苔金': ('#6B6212', '#C8B84A', '拉到黄绿：色相 -60°，读作「回来的钱」偏暖'),
    'R-C 湖青': ('#00707F', '#4FC8DC', '拉到青：色相 +32°，与松绿在色轮两侧'),
    'R-D 现状': ('#147A3D', '#30D158', '现役 refund 原样保留（对照组）'),
    'R-E 竹青': ('#1C7A2E', '#57D46A', '拉到正绿：色相 -25°，彩度 ~1.6×'),
}

ACCENT_L, ACCENT_D = '#0E6244', '#64B893'


def refund_grounds_light(fg):
    """退款绿在浅档要压的全部底（含它自己的淡底与 widget 合成底）。"""
    g = [('page', '#F5F4F1'), ('card', '#FFFFFF'), ('inset', '#F1EFEA'),
         ('chip', '#F3F1EC'), ('自12%/卡', over(fg, 0.12, '#FFFFFF')),
         ('自10%/卡', over(fg, 0.10, '#FFFFFF')),
         ('自10%/页', over(fg, 0.10, '#F5F4F1'))]
    return g


def refund_grounds_dark(fg):
    return [('page', '#171614'), ('card', '#211F1C'), ('inset', '#2C2A24'),
            ('自12%/卡', over(fg, 0.12, '#211F1C')),
            ('自10%/卡', over(fg, 0.10, '#211F1C')),
            ('自10%/页', over(fg, 0.10, '#171614'))]


# widget 合成底（新 accent 压新 card），三个取样点：左上 22% / 图表区 13% / 右下 6%
def widget_grounds(accent, card):
    return [(f'w{int(a*100)}%', over(accent, a, card)) for a in (0.22, 0.13, 0.06)]


def section_refund():
    head('4 · H5 refund 定稿：候选逐底实算 + 与 accent 的色差')

    sub('4.0 现使用点清点（grep，2026-08-20 / HEAD ff8cb8d）')
    for line in USAGE:
        print('  ' + line)

    wl = widget_grounds(ACCENT_L, '#FFFFFF')
    wd = widget_grounds(ACCENT_D, '#211F1C')
    print(f'\n  widget 新合成底：浅 {[b for _, b in wl]}   暗 {[b for _, b in wd]}')

    for name, (fl, fd, why) in CAND.items():
        sub(f'{name}   浅 {fl} / 暗 {fd}   —— {why}')
        Ll, Cl, Hl = hex2oklch(fl)
        Ld, Cd, Hd = hex2oklch(fd)
        La, Ca, Ha = hex2oklch(ACCENT_L)
        Lb, Cb, Hb = hex2oklch(ACCENT_D)
        print(f'    oklch 浅 ({Ll:.3f} {Cl:.3f} {Hl:.1f})   accent浅 ({La:.3f} {Ca:.3f} {Ha:.1f})'
              f'   Δh {abs(((Hl-Ha+180) % 360)-180):.1f}°  ΔC {Cl-Ca:+.3f}  ΔL {Ll-La:+.3f}')
        print(f'    oklch 暗 ({Ld:.3f} {Cd:.3f} {Hd:.1f})   accent暗 ({Lb:.3f} {Cb:.3f} {Hb:.1f})'
              f'   Δh {abs(((Hd-Hb+180) % 360)-180):.1f}°  ΔC {Cd-Cb:+.3f}  ΔL {Ld-Lb:+.3f}')
        print(f'    色差 vs accent：浅 ΔEok {de_ok(fl, ACCENT_L):5.2f} / ΔE00 {de2000(fl, ACCENT_L):5.2f}'
              f'   ‖ 暗 ΔEok {de_ok(fd, ACCENT_D):5.2f} / ΔE00 {de2000(fd, ACCENT_D):5.2f}')
        print(f'    与新图表阶第 3 档（=accent）同上；与 danger 浅 #B4482F: '
              f'ΔEok {de_ok(fl, "#B4482F"):.1f}')
        print('    浅档逐底（4.5）：')
        wlo = row(fl, refund_grounds_light(fl), BODY)
        print('    浅档 widget（主位金额 ≈22pt 粗 → 3.0；⛔ 别下放到小字）：')
        row(fl, wl, LARGE)
        print('    暗档逐底（4.5）：')
        wdo = row(fd, refund_grounds_dark(fd), BODY)
        print('    暗档 widget：')
        row(fd, wd, LARGE)
        print(f'    → 浅最差 {wlo:.2f} / 暗最差 {wdo:.2f}')


USAGE = [
    'finance/TransactionListView.swift:1605   日段头合计里退款分量染色（AttributedString）',
    'finance/TransactionListView.swift:2179   概览卡「已花」净退款月整格染色',
    'finance/TransactionListView.swift:2983-2989  退款胶囊：自身 12% 底 + 同色字 + 同色金额',
    'finance/TransactionListView.swift:4109   账单行金额（amount < 0）',
    'finance/TransactionDetailView.swift:159  详情页金额',
    'finance/TransactionDetailView.swift:201  详情页退款行',
    'finance/AnalysisView.swift:1153          12 月柱：跨零月整根染 refund（面积，3:1 档）',
    'finance/AnalysisView.swift:1525          分析页退款行',
    'finance/AnalysisView.swift:2084          对账句里的退款分量（AttributedString）',
    'finance/AnalysisView.swift:2153          钻取页退款项',
    'finance/ReviewView.swift:523             回顾页合计 tint',
    'finance/CalendarView.swift:769           日历格底：refund 10% 填充（面积）',
    'finance/CalendarView.swift:808           日历格内净额小字（11pt micro）',
    'finance/CalendarView.swift:898           当日段头净额（subheadline ≈15pt）',
    'finance/CounterCard.swift:222            计数卡合计',
    'finance/AddTransactionFormView.swift:1526  表单金额（isRefund）',
    'finance/RecurringTemplatesView.swift:496/537  周期账两处合计 tint',
    'PayLogWidget/MonthSpendWidget.swift:597  widget 主位金额净退款月染色（第七个出口）',
    'DesignSystem.swift:207                   Palette.success = refund（别名，语义分家）：',
    '                                         TutorialView:511/699/1070、SmartSettingsView:1870、',
    '                                         TransactionSnippetViews:74 —— 换 refund 会连带改这五处',
]


# ============================== 其余复算 ==============================

def section_rest():
    head('5 · danger / hero 渐变 / widget 渐变 / 深色实心钮 / 分享卡 —— 全部复算')

    sub('5.1 danger（浅档三个候选 + 深档沿用现思路）')
    for c in ['#B4482F', '#C4453E', '#C6473E', '#B03A34', '#C7261F']:
        row(c, LIGHT_GROUNDS, BODY, f'白字压它 {contrast("#FFFFFF", c):.2f}')
    print('  深档：')
    for c in ['#FF453A', '#FF7B72', '#FF6961']:
        row(c, DARK_GROUNDS, BODY)

    sub('5.2 hero 渐变（设计稿松绿版：oklch(0.50 .095 163) → oklch(0.35 .08 168)）')
    a = oklch2hex(0.50, 0.095, 163)
    b = oklch2hex(0.35, 0.08, 168)
    print(f'  端点：{a} → {b}')
    for t in (0.0, 0.25, 0.5, 0.75, 1.0):
        h = lerp_hex(a, b, t)
        print(f'    t={t:<5} {h}  白字 {contrast("#FFFFFF", h):.2f}'
              f'{"" if contrast("#FFFFFF", h) >= BODY else " ✗"}'
              f'   近黑#141410 {contrast("#141410", h):.2f}  ← ⛔ 深档若把 onAccent 换成近黑会砸在这')
    print('  对照旧橙粉：', ' / '.join(
        f'{lerp_hex("#C2410C", "#BE185D", t)} {contrast("#FFFFFF", lerp_hex("#C2410C", "#BE185D", t)):.2f}'
        for t in (0.0, 0.5, 1.0)))

    sub('5.3 heroSoft（同渐变 12%）')
    for card, ink, lbl in [('#FFFFFF', '#1C1B18', '浅/卡'), ('#211F1C', '#F2F0EB', '暗/卡')]:
        for t, nm in ((0.0, '起'), (1.0, '止')):
            g = over(lerp_hex(a, b, t), 0.12, card)
            print(f'    {lbl} {nm}端 {g}  Ink.primary {contrast(ink, g):.2f}  '
                  f'Ink.secondary {contrast("#6E6B63" if card == "#FFFFFF" else "#A8A49B", g):.2f}')
        brd = over(oklch2hex(0.45, 0.09, 165), 0.20, card)
        print(f'    {lbl} 描边 oklch(0.45 .09 165)/20% = {brd}  与卡 {contrast(brd, card):.2f}:1')

    sub('5.4 widget 渐变底（card + accent 22% → 6%，取样 22/13/6）')
    for accent, card, inkp, inks, lbl in [(ACCENT_L, '#FFFFFF', '#1C1B18', '#6E6B63', '浅'),
                                          (ACCENT_D, '#211F1C', '#F2F0EB', '#A8A49B', '暗')]:
        print(f'  {lbl}档 accent {accent} 压 card {card}：')
        for al in (0.22, 0.13, 0.06):
            g = over(accent, al, card)
            print(f'    {int(al*100):>2}% = {g}   Ink.primary {contrast(inkp, g):5.2f}   '
                  f'Ink.secondary {contrast(inks, g):5.2f}'
                  f'{"" if contrast(inks, g) >= BODY else " ✗"}   '
                  f'accent柱 {contrast(accent, g):5.2f}'
                  f'{"" if contrast(accent, g) >= LARGE else " ✗"}   '
                  f'accentInk柱 {contrast("#005639" if lbl == "浅" else ACCENT_D, g):5.2f}')
        print(f'    ⚠️ 柱两档可分度：'
              f'{contrast(accent, "#005639" if lbl == "浅" else ACCENT_D):.2f}:1'
              f'（现役蓝：浅 1.75 / 暗 1.17）')

    sub('5.5 深色实心钮 · 分享卡')
    print(f'  近黑 #141410 on 抬亮绿 #64B893 : {contrast("#141410", "#64B893"):.2f}  [PASS @4.5]')
    print(f'  白字      on 抬亮绿 #64B893 : {contrast("#FFFFFF", "#64B893"):.2f}  [FAIL] ← H3')
    print(f'  分享卡 hero #64B893 on #000 : {contrast("#64B893", "#000000"):.2f}  '
          f'（设计稿蓝 #2AA0FF 为 {contrast("#2AA0FF", "#000000"):.2f}）')
    print(f'  分享卡 正文白 on #000       : {contrast("#FFFFFF", "#000000"):.2f}')
    print(f'  分享卡 白60% = {over("#FFFFFF", 0.6, "#000000")} on #000 : '
          f'{contrast(over("#FFFFFF", 0.6, "#000000"), "#000000"):.2f}')
    print(f'  分享卡 若 hero 用浅档 accent #0E6244 on #000 : '
          f'{contrast("#0E6244", "#000000"):.2f}  ← ⛔ 不可用')


if __name__ == '__main__':
    which = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if which in ('all', 'tokens'):
        section_tokens()
    if which in ('all', 'ramp'):
        section_ramp()
    if which in ('all', 'refund'):
        section_refund()
    if which in ('all', 'rest'):
        section_rest()

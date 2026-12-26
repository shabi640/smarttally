#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""A6 收尾专算：reskin_contrast.py 全表之外剩下的定稿题。

  A. CVD（deutan/protan）——refund 终选集 × 新 accent / caution / danger
  B. AccentColor 资产增强对比两槽的绿值提案
  C. widget 迷你柱「今天/其余」两档在暗档塌成同色的修法
  D. 日历热力底（accent 6→28% 压卡）换绿重算
  E. Chart 溢出灰定稿（§6 提名 #DAD7CF 不过 3:1，另定）
  F. danger 钉单值论证（与 caution 的距离 + CVD）
  G. caution 洗底（8%/10%）与全底重算
  H. heroSoft 12/10/8% 衰减研究（Ink.secondary 4.5 线）
  I. refund 终选补充（段头槽 / accentInk 距离 / 12 月柱 25% 面积档）
  J. §6 出入判定（未量化浮点 vs 8-bit hex）
"""

import math
from contrast_core import (contrast, over, lerp_hex, ds_ramp, oklch2hex, hex2oklch,
                           mix_perceptual, de_ok, de2000, luminance, hex2rgb,
                           oklab2lin, _s2l, _l2s, rgb2hex)
from cvd import simulate

PAGE_L, FORM_L, CARD_L, INSET_L, CHIP_L = '#F5F4F1', '#FBFAF8', '#FFFFFF', '#F1EFEA', '#F3F1EC'
PAGE_D, CARD_D, INSET_D = '#171614', '#211F1C', '#2C2A24'
ACC_L, ACC_D, ACCINK_L = '#0E6244', '#64B893', '#005639'
INKP_L, INKS_L, INKT_L = '#1C1B18', '#6E6B63', '#8A867D'
INKP_D, INKS_D, INKT_D = '#F2F0EB', '#A8A49B', '#8B877E'
CAUTION_L, CAUTION_D = '#A6540B', '#FF9F0A'
DANGER_L, DANGER_D, DANGER_DI = '#C7261F', '#FF453A', '#FF7B72'

CAND = {
    'R-A 翡翠': ('#0F7A50', '#4FD08A'),
    'R-B 苔金': ('#6B6212', '#C8B84A'),
    'R-C 湖青': ('#00707F', '#4FC8DC'),
    'R-D 现状': ('#147A3D', '#30D158'),
    'R-E 竹青': ('#1C7A2E', '#57D46A'),
}


def head(t):
    print()
    print('=' * 92)
    print(t)
    print('=' * 92)


def sim_pair(a, b, kind):
    return de2000(simulate(a, kind), simulate(b, kind))


# ---------------- A. CVD ----------------
head('A · CVD（deutan/protan，Viénot 1999 近似；tritan 该矩阵不适用，不采）')
print('refund 候选 vs 新 accent（模拟后 ΔE00；括号内 = 正常视觉 ΔE00）：')
for name, (fl, fd) in CAND.items():
    dl = sim_pair(fl, ACC_L, 'deutan');  pl = sim_pair(fl, ACC_L, 'protan')
    dd = sim_pair(fd, ACC_D, 'deutan');  pd = sim_pair(fd, ACC_D, 'protan')
    print(f'  {name}: 浅 deutan {dl:5.2f} / protan {pl:5.2f} (正常 {de2000(fl, ACC_L):5.2f})'
          f'   ‖ 暗 deutan {dd:5.2f} / protan {pd:5.2f} (正常 {de2000(fd, ACC_D):5.2f})')
print('\nrefund 候选 vs accentInk 浅 #005639（浅档绿字与绿字同屏那一对）：')
for name, (fl, fd) in CAND.items():
    print(f'  {name}: 正常 {de2000(fl, ACCINK_L):5.2f}   deutan {sim_pair(fl, ACCINK_L, "deutan"):5.2f}'
          f'   protan {sim_pair(fl, ACCINK_L, "protan"):5.2f}')
print('\nrefund 候选 vs caution（撞了会被读成「疑点」；deutan 下黄绿/橙是经典对撞）：')
for name, (fl, fd) in CAND.items():
    print(f'  {name}: 浅 正常 {de2000(fl, CAUTION_L):5.2f} deutan {sim_pair(fl, CAUTION_L, "deutan"):5.2f}'
          f' protan {sim_pair(fl, CAUTION_L, "protan"):5.2f}'
          f'   ‖ 暗 正常 {de2000(fd, CAUTION_D):5.2f} deutan {sim_pair(fd, CAUTION_D, "deutan"):5.2f}'
          f' protan {sim_pair(fd, CAUTION_D, "protan"):5.2f}')

# ---------------- B. AccentColor HC 槽 ----------------
head('B · AccentColor 资产 增强对比两槽（现役蓝 HC：浅 #1E6EF4 白字 4.57 / 暗 #5CB8FF 压#1C1C1E 7.90）')
print('浅 HC 候选（要求：白字、压纸、压卡全部 ≥ 基础档，且仍是同族松绿）：')
for label, h in [('基础档 #0E6244（对照）', ACC_L),
                 ('候选1 = accentInk #005639', '#005639'),
                 ('候选2 oklch(0.38 0.09 163)', oklch2hex(0.38, 0.09, 163)),
                 ('候选3 oklch(0.36 0.08 163)', oklch2hex(0.36, 0.08, 163))]:
    print(f'  {label:28} {h}  白字 {contrast("#FFFFFF", h):5.2f}  压卡 {contrast(h, CARD_L):5.2f}'
          f'  压纸 {contrast(h, PAGE_L):5.2f}  压inset {contrast(h, INSET_L):5.2f}')
print('暗 HC 候选（要求：压暗卡/暗纸 ≥ 基础档 6.90/7.59，近黑字 #141410 仍 ≥4.5）：')
for label, h in [('基础档 #64B893（对照）', ACC_D),
                 ('候选1 oklch(0.78 0.10 163)', oklch2hex(0.78, 0.10, 163)),
                 ('候选2 oklch(0.80 0.10 163)', oklch2hex(0.80, 0.10, 163)),
                 ('候选3 oklch(0.78 0.09 163)', oklch2hex(0.78, 0.09, 163))]:
    print(f'  {label:28} {h}  压暗卡 {contrast(h, CARD_D):5.2f}  压暗纸 {contrast(h, PAGE_D):5.2f}'
          f'  近黑字 {contrast("#141410", h):5.2f}  压inset {contrast(h, INSET_D):5.2f}')

# ---------------- C. widget 今天柱 ----------------
head('C · widget 迷你柱两档（今天 accentInk / 其余 accent）——暗档 §6 两 token 同值 ⇒ 1.00:1')
wl13 = over(ACC_L, 0.13, CARD_L)
wd13 = over(ACC_D, 0.13, CARD_D)
print(f'图表区底：浅 13% = {wl13}   暗 13% = {wd13}')
print('浅档现提案（今天 #005639 / 其余 #0E6244）：'
      f'互比 {contrast(ACCINK_L, ACC_L):.2f}:1  ΔEok {de_ok(ACCINK_L, ACC_L):.1f}'
      f'   两档压底 {contrast(ACCINK_L, wl13):.2f}/{contrast(ACC_L, wl13):.2f}（门槛 3.0）')
print('浅档备选（今天 = ramp深1 #063F2A）：'
      f'互比 {contrast("#063F2A", ACC_L):.2f}:1  ΔEok {de_ok("#063F2A", ACC_L):.1f}'
      f'   压底 {contrast("#063F2A", wl13):.2f}')
print('暗档修法候选（其余恒 #64B893，压底 %.2f）：' % contrast(ACC_D, wd13))
for label, h in [('ramp亮4 #82C5A6', '#82C5A6'), ('ramp亮5 #9FD2B9', '#9FD2B9'),
                 ('HC槽候选1 oklch(0.78 0.10 163)', oklch2hex(0.78, 0.10, 163)),
                 ('Ink.primary 暗 #F2F0EB', '#F2F0EB')]:
    print(f'  今天={label:26} 互比 {contrast(h, ACC_D):.2f}:1  ΔEok {de_ok(h, ACC_D):.1f}'
          f'  压底 {contrast(h, wd13):.2f}')
print(f'（对照：现役蓝 浅 accentInk/accent 互比 {contrast("#0A5FBF", "#0088FF"):.2f}'
      f'  暗 {contrast("#2AA0FF", "#0091FF"):.2f}）')

# ---------------- D. 日历热力底 ----------------
head('D · 日历热力底 accent α=0.06→0.28 压卡（CalendarView:772），换绿重算')
for lbl, acc, card, inkp in [('浅', ACC_L, CARD_L, INKP_L), ('暗', ACC_D, CARD_D, INKP_D)]:
    cells = [(a, over(acc, a, card)) for a in (0.06, 0.17, 0.28)]
    txt = '  '.join(f't={a:.2f} {g} Ink.primary {contrast(inkp, g):5.2f}' for a, g in cells)
    print(f'  {lbl}: {txt}')
    ring = '  '.join(f'{contrast(acc, g):4.2f}' for _, g in cells)
    print(f'      选中环 accent 压三档热力底（图形 3.0）：{ring}   压裸卡 {contrast(acc, card):.2f}')
rl = over('#00707F', 0.10, CARD_L)
rd = over('#4FC8DC', 0.10, CARD_D)
print(f'  退款日底（R-C 10%）：浅 {rl} 字 {contrast("#00707F", rl):.2f}   暗 {rd} 字 {contrast("#4FC8DC", rd):.2f}')
rl2 = over('#147A3D', 0.10, CARD_L)
print(f'  （对照 R-D 现状 10%：浅 {rl2} 字 {contrast("#147A3D", rl2):.2f}）')

# ---------------- E. 溢出灰 ----------------
head('E · Chart 溢出灰定稿（现役 Color.secondary；§6 提名 #DAD7CF 实算 1.44/1.31 不过 3:1）')
sec_l = over('#3C3C43', 0.60, CARD_L)   # secondaryLabel 浅 60%
sec_d = over('#EBEBF5', 0.60, CARD_D)   # secondaryLabel 暗 60%
print(f'  现役解析：浅 .secondary≈{sec_l} 压卡 {contrast(sec_l, CARD_L):.2f}'
      f'   暗 ≈{sec_d} 压暗卡 {contrast(sec_d, CARD_D):.2f}')
sl = ds_ramp(ACC_L, 5, 0.26, 0.36)
sd = ds_ramp(ACC_D, 5, 0.26, 0.36)
for h in ['#7C776C', '#847F74']:
    print(f'  浅定稿候选 {h}: 压卡 {contrast(h, CARD_L):.2f} 压纸 {contrast(h, PAGE_L):.2f}'
          f'  与最浅档 {sl[-1]} 互比 {contrast(h, sl[-1]):.2f} ΔEok {de_ok(h, sl[-1]):.1f}')
for h in ['#948F85', '#8B877E']:
    print(f'  暗定稿候选 {h}: 压暗卡 {contrast(h, CARD_D):.2f}'
          f'  与最亮档 {sd[-1]} 互比 {contrast(h, sd[-1]):.2f} ΔEok {de_ok(h, sd[-1]):.1f}')

# ---------------- F. danger 钉值 ----------------
head('F · danger 钉单值：与 caution 的距离（正常 + deutan/protan）')
for label, h in [('#C7261F 现值', DANGER_L), ('#B4482F §6下沿', '#B4482F'),
                 ('#B03A34 设计6u', '#B03A34'), ('#C4453E §6上沿(压inset已死)', '#C4453E')]:
    print(f'  {label:26} vs caution #A6540B: 正常 {de2000(h, CAUTION_L):5.2f}'
          f'  deutan {sim_pair(h, CAUTION_L, "deutan"):5.2f}'
          f'  protan {sim_pair(h, CAUTION_L, "protan"):5.2f}'
          f'   白字 {contrast("#FFFFFF", h):.2f}')
print(f'  暗档 #FF453A vs #FF9F0A: 正常 {de2000(DANGER_D, CAUTION_D):5.2f}'
      f'  deutan {sim_pair(DANGER_D, CAUTION_D, "deutan"):5.2f}'
      f'  protan {sim_pair(DANGER_D, CAUTION_D, "protan"):5.2f}')
print(f'  增强暗 #FF7B72 vs #FF9F0A: 正常 {de2000(DANGER_DI, CAUTION_D):5.2f}'
      f'  deutan {sim_pair(DANGER_DI, CAUTION_D, "deutan"):5.2f}')
print(f'  refund R-C 浅 #00707F vs danger #C7261F: 正常 {de2000("#00707F", DANGER_L):.2f}'
      f'  deutan {sim_pair("#00707F", DANGER_L, "deutan"):.2f}')

# ---------------- G. caution 全底 + 洗底 ----------------
head('G · caution 重算（现值 #A6540B/#FF9F0A；设计稿 #9A6A19 与横幅底 #FBF3E4 只作纠错记录）')
for h, grounds, lbl in [(CAUTION_L, [PAGE_L, FORM_L, CARD_L, INSET_L, CHIP_L], '浅 #A6540B'),
                        (CAUTION_D, [PAGE_D, CARD_D, INSET_D], '暗 #FF9F0A')]:
    print(f'  {lbl}: ' + '  '.join(f'{g} {contrast(h, g):5.2f}' for g in grounds))
w8_pl = over(CAUTION_L, 0.08, PAGE_L)
w8_cl = over(CAUTION_L, 0.08, CARD_L)
w10_pl = over(CAUTION_L, 0.10, PAGE_L)
print(f'  洗底浅：8%压纸 {w8_pl} 字 {contrast(CAUTION_L, w8_pl):.2f}'
      f'   8%压卡 {w8_cl} 字 {contrast(CAUTION_L, w8_cl):.2f}'
      f'   10%压纸 {w10_pl} 字/图标 {contrast(CAUTION_L, w10_pl):.2f}')
w8_pd = over(CAUTION_D, 0.08, PAGE_D)
w10_pd = over(CAUTION_D, 0.10, PAGE_D)
print(f'  洗底暗：8%压纸 {w8_pd} 字 {contrast(CAUTION_D, w8_pd):.2f}'
      f'   10%压纸 {w10_pd} 字 {contrast(CAUTION_D, w10_pd):.2f}')
print(f'  纠错记录：设计稿 #9A6A19 压白卡 {contrast("#9A6A19", CARD_L):.2f} 压纸 {contrast("#9A6A19", PAGE_L):.2f}'
      f'   压设计横幅底 #FBF3E4 {contrast("#9A6A19", "#FBF3E4"):.2f}')
print(f'  暗 caution 白字压实底？ {contrast("#FFFFFF", CAUTION_D):.2f}（若做实底徽章，暗档得配近黑字 '
      f'{contrast("#141410", CAUTION_D):.2f}）  浅 #A6540B 白字 {contrast("#FFFFFF", CAUTION_L):.2f}')

# ---------------- H. heroSoft 衰减 ----------------
head('H · heroSoft 衰减研究（绿端点 #207453→#004732；止端更深所以更紧）')
A_, B_ = '#207453', '#004732'
for alpha in (0.12, 0.10, 0.08):
    for card, inks, lbl in [(CARD_L, INKS_L, '浅'), (CARD_D, INKS_D, '暗')]:
        g0, g1 = over(A_, alpha, card), over(B_, alpha, card)
        print(f'  {lbl} {int(alpha*100)}%: 起 {g0} Ink.secondary {contrast(inks, g0):4.2f}'
              f' ‖ 止 {g1} Ink.secondary {contrast(inks, g1):4.2f}'
              f'   （Ink.primary {contrast(INKP_L if lbl == "浅" else INKP_D, g1):5.2f}）')
g12l_0, g12l_1 = over(A_, 0.12, CARD_L), over(B_, 0.12, CARD_L)
g12d_0, g12d_1 = over(A_, 0.12, CARD_D), over(B_, 0.12, CARD_D)
print(f'  hero 渐变当图形（TutorialView:236 bolt）压 12% 浅衬底：起端 {contrast(A_, g12l_0):.2f}'
      f' / 止端 {contrast(B_, g12l_1):.2f}（图形 3.0）')
print(f'  压 12% 暗衬底：{contrast(A_, g12d_0):.2f} / {contrast(B_, g12d_1):.2f}'
      f'  ← 暗档若沿用同一条钉死渐变，图形档过不了；hero 文字（ContentView:761）压暗纸 '
      f'{contrast(A_, PAGE_D):.2f}/{contrast(B_, PAGE_D):.2f}')
print(f'  hero 渐变当大字文字压浅纸（ContentView:761 ≥18pt → 3.0）：'
      f'{contrast(A_, PAGE_L):.2f} / {contrast(B_, PAGE_L):.2f}')
print(f'  暗档 hero 底上的白字（若深档也用同一条渐变）：{contrast("#FFFFFF", A_):.2f}–{contrast("#FFFFFF", B_):.2f}')

# ---------------- I. refund 终选补充 ----------------
head('I · refund 终选补充（R-C 湖青 #00707F/#4FC8DC 与 R-E 竹青对照）')
for name in ('R-C 湖青', 'R-E 竹青', 'R-D 现状'):
    fl, fd = CAND[name]
    el = over(fl, 0.875, PAGE_L)
    ed = over(fd, 0.875, PAGE_D)
    print(f'  {name} 段头槽（α.875）：浅 {fl}→{el} 压纸 {contrast(el, PAGE_L):.2f}'
          f'（灰基线 3.29 / 现状绿 3.95）   暗 {fd}→{ed} 压暗纸 {contrast(ed, PAGE_D):.2f}')
print('\n  12 月柱 25% 面积档（AnalysisView:1154 非当月柱；位置是主通道，颜色仅冗余）：')
for name in ('R-C 湖青', 'R-E 竹青', 'R-D 现状'):
    fl, fd = CAND[name]
    a25l, r25l = over(ACC_L, 0.25, CARD_L), over(fl, 0.25, CARD_L)
    a25d, r25d = over(ACC_D, 0.25, CARD_D), over(fd, 0.25, CARD_D)
    print(f'  {name}: 浅 accent25 {a25l} vs refund25 {r25l}  ΔE00 {de2000(a25l, r25l):5.2f}'
          f' deutan {sim_pair(a25l, r25l, "deutan"):5.2f}'
          f'   ‖ 暗 {a25d} vs {r25d}  ΔE00 {de2000(a25d, r25d):5.2f}'
          f' deutan {sim_pair(a25d, r25d, "deutan"):5.2f}')
print('\n  R-C 增强对比槽必要性：浅最紧 real 底 = 自12%压卡 '
      f'{contrast("#00707F", over("#00707F", 0.12, CARD_L)):.2f}；暗最紧 = 自12%压暗卡 '
      f'{contrast("#4FC8DC", over("#4FC8DC", 0.12, CARD_D)):.2f}（均 ≥4.5 ⇒ 与 accentFill 同策：不设）')
print(f'  R-C 与新 ramp 五档最近距离（环图相邻可分）：'
      + '  '.join(f'{s} ΔE00 {de2000("#00707F", s):.1f}' for s in sl))

# ---------------- J. §6 出入判定 ----------------
head('J · §6 出入判定（浮点 vs 8-bit；代码落 hex 字面量 ⇒ 以 8-bit 为准）')
rows = [
    ('accent 白字', 7.41, contrast('#FFFFFF', ACC_L)),
    ('accent 暗 压暗纸(「深底绿字」)', 7.62, contrast(ACC_D, PAGE_D)),
    ('accentInk 浅 压纸', 7.96, contrast(ACCINK_L, PAGE_L)),
    ('accentInk 暗 压暗纸', 7.63, contrast(ACC_D, PAGE_D)),
    ('onAccent 暗near黑', 7.79, contrast('#141410', ACC_D)),
    ('分享卡 hero on #000', 8.85, contrast(ACC_D, '#000000')),
    ('H3 弃值 白字 on #64B893', 2.37, contrast('#FFFFFF', ACC_D)),
]
for label, s6, mine in rows:
    print(f'  {label:34} §6 {s6:5.2f} → 8-bit {mine:5.2f}   Δ {mine - s6:+.2f}')

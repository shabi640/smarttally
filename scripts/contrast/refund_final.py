#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""H5 refund 定稿：三个候选 × 全部**真实存在**的底 × 与 accent 的色差。

底都是从调用点反查出来的，不是想当然：
  · 日历格底/格内小字   CalendarView.swift:769/808   → SectionCard(padding:.sm) 内 ⇒ card
  · 退款胶囊 12% 自底    TransactionListView.swift:2983 → 概览卡 SectionCard 内 ⇒ card
  · 日段头槽             TransactionListView.swift:1605 → `.plain` List 段头，系统再乘一道
                          次级层级；实测 #147A3D ⇒ #308855 压 #F1F1F6 = 3.86:1，
                          本脚本用 α=0.875 压页底复现（算得 #308954 / 3.86，逐位对上）
  · widget 主位金额      MonthSpendWidget.swift:597  → WidgetBackdrop 合成底三取样
"""

from contrast_core import contrast, over, de_ok, de2000, hex2oklch, oklch2hex

ACC_L, ACC_D = '#0E6244', '#64B893'
PAGE_L, CARD_L, INSET_L = '#F5F4F1', '#FFFFFF', '#F1EFEA'
PAGE_D, CARD_D, INSET_D = '#171614', '#211F1C', '#2C2A24'
HDR_ALPHA = 0.875          # `.plain` 段头槽的次级层级，实测反解
CAUTION_L, CAUTION_D = '#A6540B', '#FF9F0A'
DANGER_L, DANGER_D = '#B4482F', '#FF453A'

CANDS = [
    ('R1 新绿', '#107823', '#70D983',
     'oklch(0.50 0.15 145) / (0.80 0.155 148)：留在绿族，色相 -18°、彩度 1.7×，'
     '从「深松针」拉到「新叶」'),
    ('R2 湖青', '#00717C', '#5ED1DE',
     'oklch(0.50 0.09 205) / (0.80 0.105 205)：拉到青，色相 +42°，'
     '色差最大但不再是绿'),
    ('R3 现状', '#147A3D', '#30D158',
     '现役 refund 原样保留（零迁移；success 别名与 8 处文案/测试不动）'),
]


def grounds_light(fg):
    return [('card',      CARD_L,  4.5, '账单行/详情/分析/钻取/概览/计数/表单/周期账/回顾'),
            ('自12%底',   over(fg, 0.12, CARD_L), 4.5, '退款胶囊 TxList:2983（11pt）'),
            ('自10%底',   over(fg, 0.10, CARD_L), 4.5, '日历格 Calendar:769/808（11pt）'),
            ('段头槽/页', PAGE_L, 4.5, 'TxList:1605（前景先乘 0.875）'),
            ('page',      PAGE_L,  4.5, '（参考：现无调用点直接压页）'),
            ('inset',     INSET_L, 4.5, '（参考）')]


def grounds_dark(fg):
    return [('card',      CARD_D,  4.5, ''),
            ('自12%底',   over(fg, 0.12, CARD_D), 4.5, ''),
            ('自10%底',   over(fg, 0.10, CARD_D), 4.5, ''),
            ('段头槽/页', PAGE_D, 4.5, ''),
            ('page',      PAGE_D,  4.5, ''),
            ('inset',     INSET_D, 4.5, '')]


def widget_grounds(accent, card):
    return [(f'w{int(a*100)}%', over(accent, a, card)) for a in (0.22, 0.13, 0.06)]


WL = widget_grounds(ACC_L, CARD_L)
WD = widget_grounds(ACC_D, CARD_D)


def run(fg, grounds, page, tag):
    worst = 999.0
    print(f'    {tag}：')
    for name, bg, th, note in grounds:
        eff = over(fg, HDR_ALPHA, page) if name == '段头槽/页' else fg
        c = contrast(eff, bg)
        worst = min(worst, c)
        mark = '' if c + 1e-9 >= th else '  ✗'
        extra = f'  (前景解出 {eff})' if name == '段头槽/页' else ''
        print(f'      {name:9} {bg}  {c:5.2f}{mark}{extra}   {note}')
    return worst


print('=' * 88)
print('H5 refund 定稿 —— 三候选逐底实算（浅/深）')
print('=' * 88)
print(f'accent 浅 {ACC_L} = oklch{tuple(round(x, 3) for x in hex2oklch(ACC_L))}')
print(f'accent 暗 {ACC_D} = oklch{tuple(round(x, 3) for x in hex2oklch(ACC_D))}')
print(f'widget 合成底：浅 {[b for _, b in WL]} / 暗 {[b for _, b in WD]}')

summary = []
for name, fl, fd, why in CANDS:
    print()
    print('-' * 88)
    Ll, Cl, Hl = hex2oklch(fl)
    Ld, Cd, Hd = hex2oklch(fd)
    La, Ca, Ha = hex2oklch(ACC_L)
    Lb, Cb, Hb = hex2oklch(ACC_D)
    print(f'{name}   浅 {fl} / 暗 {fd}')
    print(f'  {why}')
    print(f'  浅 oklch({Ll:.3f} {Cl:.3f} {Hl:.1f})  vs accent({La:.3f} {Ca:.3f} {Ha:.1f})  '
          f'Δh {abs(((Hl-Ha+180) % 360)-180):5.1f}°  ΔC {Cl-Ca:+.3f}  ΔL {Ll-La:+.3f}')
    print(f'  暗 oklch({Ld:.3f} {Cd:.3f} {Hd:.1f})  vs accent({Lb:.3f} {Cb:.3f} {Hb:.1f})  '
          f'Δh {abs(((Hd-Hb+180) % 360)-180):5.1f}°  ΔC {Cd-Cb:+.3f}  ΔL {Ld-Lb:+.3f}')
    print(f'  与 accent 色差    浅 ΔEok {de_ok(fl, ACC_L):5.2f} / ΔE00 {de2000(fl, ACC_L):5.2f}'
          f'   ‖ 暗 ΔEok {de_ok(fd, ACC_D):5.2f} / ΔE00 {de2000(fd, ACC_D):5.2f}')
    print(f'  与 caution 色差   浅 ΔE00 {de2000(fl, CAUTION_L):5.2f}'
          f'   ‖ 暗 ΔE00 {de2000(fd, CAUTION_D):5.2f}   （撞了就会被读成「疑点」）')
    print(f'  与 danger  色差   浅 ΔE00 {de2000(fl, DANGER_L):5.2f}'
          f'   ‖ 暗 ΔE00 {de2000(fd, DANGER_D):5.2f}')
    wl = run(fl, grounds_light(fl), PAGE_L, '浅档（门槛 4.5）')
    print('      widget（≈22pt 粗，门槛 3.0）：' + '  '.join(
        f'{n} {contrast(fl, b):.2f}{"" if contrast(fl, b) >= 3 else " ✗"}' for n, b in WL))
    wd = run(fd, grounds_dark(fd), PAGE_D, '暗档（门槛 4.5）')
    print('      widget（门槛 3.0）：' + '  '.join(
        f'{n} {contrast(fd, b):.2f}{"" if contrast(fd, b) >= 3 else " ✗"}' for n, b in WD))
    print(f'  → 浅最差 {wl:.2f} / 暗最差 {wd:.2f}')
    summary.append((name, fl, fd, wl, wd, de2000(fl, ACC_L), de2000(fd, ACC_D)))

print()
print('=' * 88)
print('汇总（ΔE00 ≥ ~10 ≈「会被当成两种颜色」；≥ 2.3 只是「看得出不一样」）')
print('=' * 88)
print(f'{"候选":10} {"浅":9} {"暗":9} {"浅最差":>7} {"暗最差":>7} {"ΔE00浅":>8} {"ΔE00暗":>8}')
for s in summary:
    print(f'{s[0]:10} {s[1]:9} {s[2]:9} {s[3]:7.2f} {s[4]:7.2f} {s[5]:8.2f} {s[6]:8.2f}')

print()
print('段头槽专项（这一格现状 3.86，全 App 段头灰的既有档是 3.29）：')
for name, fl, fd, _ in CANDS:
    e_l = over(fl, HDR_ALPHA, PAGE_L)
    e_d = over(fd, HDR_ALPHA, PAGE_D)
    print(f'  {name}: 浅 {fl} → {e_l} 压 {PAGE_L} {contrast(e_l, PAGE_L):.2f}   '
          f'暗 {fd} → {e_d} 压 {PAGE_D} {contrast(e_d, PAGE_D):.2f}')

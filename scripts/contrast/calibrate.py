#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""校准：先证明这把尺子和仓库里已有的实测数字是同一把，再拿它去量新色。"""

from contrast_core import (contrast, over, lerp_hex, ds_ramp, oklch2hex, hex2oklch,
                           mix_perceptual, luminance)

def chk(label, got, want, tol=0.02, unit=''):
    if isinstance(got, str):
        ok = got.upper() == want.upper()
        print(f'{"OK " if ok else "!! "}{label}: 算得 {got}  期望 {want}')
    else:
        ok = abs(got - want) <= tol
        print(f'{"OK " if ok else "!! "}{label}: 算得 {got:.2f}{unit}  期望 {want}{unit}')
    return ok

print('=' * 78)
print('A. WCAG 对比度 —— 对 DesignSystem.swift 注释里的既有实测值')
print('=' * 78)
chk('refund #147A3D on 白底 (L182)',        contrast('#147A3D', '#FFFFFF'), 5.41)
chk('refund #147A3D on #F2F2F7',            contrast('#147A3D', '#F2F2F7'), 4.85)
chk('refund 暗 #30D158 on 纯黑',            contrast('#30D158', '#000000'), 10.39)
chk('refund 暗 #30D158 on #1C1C1E',         contrast('#30D158', '#1C1C1E'), 8.42)
chk('refund 暗 #30D158 on #2C2C2E',         contrast('#30D158', '#2C2C2E'), 6.89)
chk('caution 浅 #A6540B on 白底',           contrast('#A6540B', '#FFFFFF'), 5.39)
chk('danger 浅 #C7261F on 白底',            contrast('#C7261F', '#FFFFFF'), 5.64)
chk('danger 暗 #FF453A on #2C2C2E',         contrast('#FF453A', '#2C2C2E'), 4.09)
chk('danger 暗增强 #FF7B72 on #2C2C2E',     contrast('#FF7B72', '#2C2C2E'), 5.53)
chk('accentInk 浅 #0A5FBF on 白卡',         contrast('#0A5FBF', '#FFFFFF'), 6.17)
chk('accentInk 暗 #2AA0FF on 纯黑',         contrast('#2AA0FF', '#000000'), 7.57)
chk('accentFill 暗 #0F6ACD 白字',           contrast('#FFFFFF', '#0F6ACD'), 5.30)
chk('accent 浅 #0088FF 白字',               contrast('#FFFFFF', '#0088FF'), 3.52)

print()
print('=' * 78)
print('B. sRGB alpha 合成 —— 对既有注释里算出来的合成色')
print('=' * 78)
chk('白8% 压 #1C1C1E  (DS.Elevation:272)',  over('#FFFFFF', 0.08, '#1C1C1E'), '#2E2E30')
chk('refund12% 压白卡 (Palette.success)',   over('#147A3D', 0.12, '#FFFFFF'), '#E3EFE8')
chk('  → refund 字压它',                    contrast('#147A3D', '#E3EFE8'), 4.58)
chk('refund10% 压白卡 (CalendarView:769)',  over('#147A3D', 0.10, '#FFFFFF'), '#E8F2EC')
chk('  → refund 字压它',                    contrast('#147A3D', '#E8F2EC'), 4.71)
chk('widget 左上 22% (MonthSpend:114)',     over('#0088FF', 0.22, '#FFFFFF'), '#C7E5FF')
chk('widget 右下 6%',                       over('#0088FF', 0.06, '#FFFFFF'), '#F0F8FF')
chk('widget 暗左上 22%',                    over('#0091FF', 0.22, '#1C1C1E'), '#163650')
chk('widget 暗右下 6%',                     over('#0091FF', 0.06, '#1C1C1E'), '#1A232C')
chk('widget 图表区 13%',                    over('#0088FF', 0.13, '#FFFFFF'), '#DEF0FF')
chk('  → accentInk 压它',                   contrast('#0A5FBF', '#DEF0FF'), 5.29)
chk('  → accent 压它',                      contrast('#0088FF', '#DEF0FF'), 3.02)
chk('widget 暗图表区 13%',                  over('#0091FF', 0.13, '#1C1C1E'), '#182B3B')
chk('  → refund 压 widget 左上 #C7E5FF',    contrast('#147A3D', '#C7E5FF'), 4.14)
chk('  → refund 压 widget 右下 #F0F8FF',    contrast('#147A3D', '#F0F8FF'), 5.04)

print()
print('=' * 78)
print('C. hero 渐变的 sRGB 线性取样 —— 对 DS.Gradient.hero 注释')
print('=' * 78)
for t, want_hex, want_cr in [(0.0, '#C2410C', 5.18), (0.25, '#C13720', 5.48),
                             (0.5, '#C02D35', 5.74), (0.75, '#BF2249', 5.93),
                             (1.0, '#BE185D', 6.04)]:
    h = lerp_hex('#C2410C', '#BE185D', t)
    chk(f'hero t={t:<5} 色', h, want_hex)
    chk(f'hero t={t:<5} 白字', contrast('#FFFFFF', h), want_cr)

print()
print('=' * 78)
print('D. Oklab 混色 —— 对 DS.Chart.ramp 注释（deepen .22 / lighten .46）')
print('=' * 78)
light = ds_ramp('#0088FF')
for got, want, cr in zip(light, ['#0060B7', '#0074DB', '#0088FF', '#58A6FF', '#8DC2FF'],
                         [6.26, 4.67, 3.52, 2.52, 1.86]):
    chk(f'ramp浅 {want}', got, want)
    chk(f'  → 压白卡', contrast(got, '#FFFFFF'), cr)
dark = ds_ramp('#0091FF')
for got, want, cr in zip(dark, ['#0067B7', '#007BDB', '#0091FF', '#5BACFF', '#8FC6FF'],
                         [2.92, 3.95, 5.26, 7.17, 9.53]):
    chk(f'ramp暗 {want}', got, want)
    chk(f'  → 压 #1C1C1E', contrast(got, '#1C1C1E'), cr)

print()
print('=' * 78)
print('E. oklch → sRGB —— 对 ui-reskin-audit §6 给的三对')
print('=' * 78)
chk('oklch(0.44 0.09 163) = accent 浅',  oklch2hex(0.44, 0.09, 163), '#0E6244')
chk('oklch(0.40 0.09 163) = accentInk',  oklch2hex(0.40, 0.09, 163), '#005639')
chk('oklch(0.72 0.10 163) = accent 暗',  oklch2hex(0.72, 0.10, 163), '#64B893')
chk('  → 白字压 #0E6244',                contrast('#FFFFFF', '#0E6244'), 7.41)
chk('  → #64B893 压纯黑（分享卡）',      contrast('#64B893', '#000000'), 8.85)
chk('  → 近黑 #141410 压 #64B893',       contrast('#141410', '#64B893'), 7.79)
chk('  → 白字压 #64B893（H3 弃值）',     contrast('#FFFFFF', '#64B893'), 2.37)
chk('  → 设计稿蓝 #2AA0FF 压纯黑',       contrast('#2AA0FF', '#000000'), 7.57)

print()
print('=' * 78)
print('F. H2 硬伤复核 —— 设计稿自估不实的两个值')
print('=' * 78)
for bg, name in [('#FFFFFF', '卡'), ('#F5F4F1', '页'), ('#F1EFEA', 'inset')]:
    print(f'  #8A867D on {bg}({name}): {contrast("#8A867D", bg):.2f}   '
          f'#A8A49B on {bg}({name}): {contrast("#A8A49B", bg):.2f}   '
          f'#6E6B63 on {bg}({name}): {contrast("#6E6B63", bg):.2f}')
chk('#8B877E on #211F1C（深色档设计稿值）', contrast('#8B877E', '#211F1C'), 4.59)

print()
print('oklch 反查（把定稿表的 hex 转回 oklch，确认色相一族）：')
for h in ['#0E6244', '#005639', '#64B893', '#147A3D', '#30D158', '#DAD7CF']:
    L, C, hd = hex2oklch(h)
    print(f'  {h} = oklch({L:.4f} {C:.4f} {hd:.2f})   相对亮度 {luminance(h):.4f}')

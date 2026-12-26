#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""A1-tokens 蓝图的全部实算（复用已校准的 contrast_core）。

纪律：蓝图里每一个新断言的数都从这里出；accent 家族四槽の定稿值归 A6，
本脚本只算骨架推演需要的参考值（§6 表值 + 现值在新底上的落点）。
"""
from contrast_core import contrast, over, hex2oklch, oklch2hex

# ---------- §6 表面 / Ink ----------
L_PAGE, L_FORM, L_CARD, L_INSET, L_CHIP = '#F5F4F1', '#FBFAF8', '#FFFFFF', '#F1EFEA', '#F3F1EC'
D_PAGE, D_CARD, D_INSET = '#171614', '#211F1C', '#2C2A24'
INK1_L, INK2_L, INK3_L = '#1C1B18', '#6E6B63', '#8A867D'
INK1_D, INK2_D, INK3_D = '#F2F0EB', '#A8A49B', '#8B877E'

def row(label, fg, bgs):
    print(f'{label:46s} ' + '  '.join(f'{bg} {contrast(fg,bg):5.2f}' for bg in bgs))

print('== Ink 三档 · 浅 ==')
row('Ink.primary #1C1B18', INK1_L, [L_PAGE, L_CARD, L_FORM, L_INSET, L_CHIP])
row('Ink.secondary #6E6B63', INK2_L, [L_PAGE, L_CARD, L_FORM, L_INSET, L_CHIP])
row('Ink.tertiary #8A867D', INK3_L, [L_PAGE, L_CARD, L_FORM, L_INSET])
print('== Ink 三档 · 暗 ==')
row('Ink.primary #F2F0EB', INK1_D, [D_PAGE, D_CARD, D_INSET])
row('Ink.secondary #A8A49B', INK2_D, [D_PAGE, D_CARD, D_INSET])
row('Ink.tertiary #8B877E', INK3_D, [D_PAGE, D_CARD, D_INSET])

print('== 表面极性（卡 vs 页，宪章⑦）==')
for a, b, tag in [(L_CARD, L_PAGE, '浅 卡/页'), (L_CARD, L_FORM, '浅 卡/表单页#FBFAF8'),
                  (D_CARD, D_PAGE, '暗 卡/页'), (L_INSET, L_CARD, '浅 inset/卡'),
                  (L_CHIP, L_CARD, '浅 chip/卡'), (D_INSET, D_CARD, '暗 inset/卡'),
                  (L_INSET, L_PAGE, '浅 inset/页(6u 输入框边界)')]:
    print(f'  {tag:28s} {contrast(a,b):5.3f}:1')

# ---------- accent 骨架参考（定稿归 A6）----------
ACC_L, ACCINK_L, ACC_D = '#0E6244', '#005639', '#64B893'
ONACC_D = '#141410'
print('== accent 骨架参考（§6 表值；定稿以 A6 为准）==')
row('white on accent #0E6244', '#FFFFFF', [ACC_L])
row('accent #0E6244 on 浅底', ACC_L, [L_CARD, L_PAGE, L_INSET])
row('accentInk #005639 on 浅底', ACCINK_L, [L_CARD, L_PAGE, L_INSET])
acc10 = over(ACC_L, 0.10, L_CARD)
print(f'  accent10% 压白卡 = {acc10}   accentInk on it {contrast(ACCINK_L, acc10):5.2f}')
row('dark accent #64B893 on 暗底', ACC_D, [D_PAGE, D_CARD, '#000000'])
row('onAccent 暗档 #141410 on #64B893', ONACC_D, [ACC_D])
row('white on #64B893 (H3 反例)', '#FFFFFF', [ACC_D])

# ---------- 功能色在新纸上 ----------
print('== caution 现值在新底 ==')
row('#A6540B (caution 浅)', '#A6540B', [L_CARD, L_PAGE, L_FORM])
row('#FF9F0A (caution 暗)', '#FF9F0A', [D_PAGE, D_CARD, D_INSET])
print('== danger 现值 + §6 区间端点在新底 ==')
row('#C7261F (danger 现浅)', '#C7261F', [L_CARD, L_PAGE, L_FORM])
row('#B4482F (§6 下端)', '#B4482F', [L_CARD, L_PAGE])
row('#C4453E (§6 上端)', '#C4453E', [L_CARD, L_PAGE])
row('#FF453A (danger 现暗)', '#FF453A', [D_PAGE, D_CARD, D_INSET])
row('#FF7B72 (danger 暗增强)', '#FF7B72', [D_CARD, D_INSET])
print('== refund 现值在新底（H5 定稿另议）==')
row('#147A3D (refund 现浅)', '#147A3D', [L_CARD, L_PAGE])
row('#30D158 (refund 现暗)', '#30D158', [D_PAGE, D_CARD])

# ---------- Elevation ----------
print('== Elevation ==')
d_hl = over('#FFFFFF', 0.08, D_CARD)
print(f'  白8% 压暗卡 #211F1C = {d_hl}  vs 卡 {contrast(d_hl, D_CARD):5.3f}:1  (现 #1C1C1E 档为 1.26)')
d_hl_design = over('#F2F0EB', 0.05, D_CARD)
print(f'  设计稿暗描边 rgba(242,240,235,.05) 压暗卡 = {d_hl_design}  vs 卡 {contrast(d_hl_design, D_CARD):5.3f}:1')
l_stroke = over('#1C1B18', 0.06, L_CARD)
print(f'  设计稿浅分隔 rgba(28,27,24,.06) 压白卡 = {l_stroke}  vs 卡 {contrast(l_stroke, L_CARD):5.3f}:1')
row('#C9C6BE (设计稿 chevron)', '#C9C6BE', [L_CARD, L_PAGE])

# ---------- neutralChip ----------
print('== neutralChip 现值 vs §6 实色 ==')
cur_chip = over('#808080', 0.15, L_CARD)   # Color.gray = #808080 (SwiftUI .gray in sRGB ~ systemGray? 取保守 #8E8E93 另算)
cur_chip2 = over('#8E8E93', 0.15, L_CARD)
print(f'  gray15% 压白卡: #808080→{cur_chip} / systemGray #8E8E93→{cur_chip2}；§6 chip = {L_CHIP}')
print(f'  {L_CHIP} vs 白卡 {contrast(L_CHIP, L_CARD):5.3f}:1   {D_INSET} vs 暗卡 {contrast(D_INSET, D_CARD):5.3f}:1')

# ---------- hero 渐变退役：两案 ----------
print('== hero 渐变候选（4g B 案）==')
g1, g2 = '#207453', '#004732'
for x in (g1, g2):
    print(f'  端点 {x}: 白字 {contrast("#FFFFFF", x):5.2f}  近黑 #141410 {contrast(ONACC_D, x):5.2f}')
d1, d2 = '#6FBD97', '#3E8E6C'
for x in (d1, d2):
    print(f'  暗闪电端点 {x}: 近黑 {contrast(ONACC_D, x):5.2f}  白字 {contrast("#FFFFFF", x):5.2f}')
# heroSoft 绿 12%
hs1, hs2 = over(g1, 0.12, L_CARD), over(g2, 0.12, L_CARD)
print(f'  heroSoft 12% 压白卡: {hs1}/{hs2}，.primary(#1C1B18) {contrast(INK1_L, hs1):5.2f}/{contrast(INK1_L, hs2):5.2f}')
hs1d, hs2d = over(g1, 0.12, D_CARD), over(g2, 0.12, D_CARD)
print(f'  heroSoft 12% 压暗卡: {hs1d}/{hs2d}，.primary(#F2F0EB) {contrast(INK1_D, hs1d):5.2f}/{contrast(INK1_D, hs2d):5.2f}')

# ---------- 纯 accent 案（A 案：hero 直接用 accentFill 单色）----------
print('== hero A 案（退渐变，accentFill 单色）==')
print(f'  白 on #0E6244 {contrast("#FFFFFF", ACC_L):5.2f}（浅）；#141410 on #64B893 {contrast(ONACC_D, ACC_D):5.2f}（暗）')

# ---------- widget backdrop 换绿合成 ----------
print('== widget WidgetBackdrop 换绿合成 ==')
for tag, base, acc, ink_p, ink_s in [('浅', L_CARD, ACC_L, INK1_L, INK2_L), ('暗', D_CARD, ACC_D, INK1_D, INK2_D)]:
    tl, br = over(acc, 0.22, base), over(acc, 0.06, base)
    mid = over(acc, 0.13, base)
    print(f'  {tag}: 左上 {tl}  右下 {br}  中(0.13) {mid}')
    print(f'     .primary {contrast(ink_p, tl):5.2f}/{contrast(ink_p, br):5.2f}   Ink2 {contrast(ink_s, tl):5.2f}/{contrast(ink_s, br):5.2f}')
    print(f'     迷你柱底(中点): accent {contrast(acc, mid):5.2f}  accentInk {contrast(ACCINK_L if tag=="浅" else ACC_D, mid):5.2f}')

# ---------- ramp（复算 A4 §8.3，同一算法）----------
from contrast_core import mix_perceptual
def ramp(base, n=5, deepen=0.22, lighten=0.46):
    out = []
    for i in range(n):
        t = 0 if n == 1 else i / (n - 1)
        if t < 0.5:
            out.append(mix_perceptual(base, '#000000', (0.5 - t) * 2 * deepen))
        else:
            out.append(mix_perceptual(base, '#FFFFFF', (t - 0.5) * 2 * lighten))
    return out
print('== DS.Chart.ramp 换绿复算 ==')
rl = ramp(ACC_L)
print('  浅(基#0E6244):', '  '.join(f'{h} {contrast(h, L_CARD):4.2f}' for h in rl))
rd = ramp(ACC_D)
print('  暗(基#64B893) 压#211F1C:', '  '.join(f'{h} {contrast(h, D_CARD):4.2f}' for h in rd))
print(f'  溢出档 #DAD7CF 压白卡 {contrast("#DAD7CF", L_CARD):4.2f}  压纸 {contrast("#DAD7CF", L_PAGE):4.2f}')

# ---------- 杂项 ----------
print('== 杂项 ==')
acc35 = over(ACC_L, 0.35, L_CARD)
print(f'  预算超支段 accent35% 压白卡 = {acc35}  vs 轨/卡 {contrast(acc35, L_CARD):5.2f}')
acc50 = over(ACC_L, 0.50, L_CARD)
print(f'  新分类虚线 accent50% 压白卡 = {acc50}  {contrast(acc50, L_CARD):5.2f}')
print(f'  分享卡 #64B893 on #000 {contrast(ACC_D, "#000000"):5.2f}')
print(f'  段头灰 #6E6B63 压页 {contrast(INK2_L, L_PAGE):5.2f}（现 .secondary 3.29）')
# oklch 复核（§6 写法 → hex）
for lch, want in [((0.44, 0.09, 163), '#0E6244'), ((0.40, 0.09, 163), '#005639'), ((0.72, 0.10, 163), '#64B893')]:
    got = oklch2hex(*lch)
    print(f'  oklch{lch} = {got}  (§6 记 {want})')

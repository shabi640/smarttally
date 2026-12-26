#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
WP2 补缺实算：A6/A1 未覆盖、但 DesignSystem.swift 注释重写需要的几个合成值。
同一内核（contrast_core，与 a6_final.py 同源），⛔ 不改任何定稿值，只补缺格。
"""
from contrast_core import hex2rgb, rgb2hex
import contrast_core as cc

def over(fg_hex, alpha, bg_hex):
    """sRGB gamma 空间 alpha 合成（iOS 同式），返回 hex。"""
    f, b = hex2rgb(fg_hex), hex2rgb(bg_hex)
    return rgb2hex(tuple(alpha * fc + (1 - alpha) * bc for fc, bc in zip(f, b)))

def cr(a, b):
    return cc.contrast(a, b)

CARD_L, CARD_D = '#FFFFFF', '#211F1C'
ACCENT_L, ACCENT_D = '#0E6244', '#64B893'
INK_ACC_L = '#005639'

print('— EvidenceChip 未选态：accentInk 压 accent 10% 合成底 —')
bgl = over(ACCENT_L, 0.10, CARD_L)
bgd = over(ACCENT_D, 0.10, CARD_D)
print(f'  浅 10% 压白卡 = {bgl}   #005639 压它 = {cr(INK_ACC_L, bgl):.2f}')
print(f'  暗 10% 压暗卡 = {bgd}   #64B893 压它 = {cr(ACCENT_D, bgd):.2f}')

print('— CategoryChip/CategoryTile 系统 fill（保留系统件，底换新暗卡后的复核）—')
# iOS 26 系统值：tertiarySystemFill = rgba(0x767680, 24%) 暗 / rgba(0x767680, 12%) 浅
# quaternarySystemFill = rgba(0x767680, 18%) 暗 / rgba(0x747480, 8%) 浅
# secondaryLabel 暗 = rgba(0xEBEBF5, 60%)；label 暗 = #FFFFFF
tert_l = over('#767680', 0.12, CARD_L)
tert_d = over('#767680', 0.24, CARD_D)
quat_d = over('#767680', 0.18, CARD_D)
sec_label_d = over('#EBEBF5', 0.60, tert_d)
sec_label_d_q = over('#EBEBF5', 0.60, quat_d)
print(f'  浅 tertiaryFill 压白卡 = {tert_l}（旧注释 #EFEFF0 对照）')
print(f'  暗 tertiaryFill 压 #211F1C = {tert_d}')
print(f'  暗 secondaryLabel 解出 = {sec_label_d}  压 tertiary 合成底 = {cr(sec_label_d, tert_d):.2f}')
print(f'  暗 label(白) 压 tertiary 合成底 = {cr("#FFFFFF", tert_d):.2f}')
print(f'  暗 quaternaryFill 压 #211F1C = {quat_d}  secondaryLabel 压它 = {cr(sec_label_d_q, quat_d):.2f}')
print(f'  浅 .secondary(#838388 旧解) 压 {tert_l} = {cr("#838388", tert_l):.2f}（旧 3.25 对照）')
print(f'  浅 label(#000) 压 {tert_l} = {cr("#000000", tert_l):.2f}（旧 18.4 对照）')
print(f'  Ink.secondary 浅 #6E6B63 压 {tert_l} = {cr("#6E6B63", tert_l):.2f}   暗 #A8A49B 压 {tert_d} = {cr("#A8A49B", tert_d):.2f}')

print('— Fill.neutralChip 迁 Surface.chip：chip/卡 极性 —')
print(f'  浅 #F3F1EC vs #FFFFFF = {cr("#F3F1EC", CARD_L):.3f}   暗 #2C2A24 vs #211F1C = {cr("#2C2A24", CARD_D):.3f}')

print('— Elevation 暗档内高光：白 8% 压 #211F1C —')
hl = over('#FFFFFF', 0.08, CARD_D)
print(f'  合成 = {hl}   与卡面 = {cr(hl, CARD_D):.3f}')

print('— accent 压页面（IconRow .plain 档图形）—')
print(f'  浅 #0E6244 压 #F5F4F1 = {cr(ACCENT_L, "#F5F4F1"):.2f}   暗 #64B893 压 #171614 = {cr(ACCENT_D, "#171614"):.2f}')

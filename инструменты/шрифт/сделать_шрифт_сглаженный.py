#!/usr/bin/env python3
"""Делает шрифт со сглаживанием (256 уровней) для мини-ОС: те же знаки и тот же порядок, что у сделать_шрифт.py.

Использование:  python3 сделать_шрифт_сглаженный.py  путь/к/DejaVuSansMono.ttf  ШИРИНА ВЫСОТА РАЗМЕР ЛИНИЯ ИМЯ  > файл.s
  например:     ... DejaVuSansMono.ttf 8 16 13 12 8x16   > шрифт_8х16_сглаж.s
                ... DejaVuSansMono.ttf 7 15 11.5 11 7x15 > шрифт_7х15_сглаж.s
ЛИНИЯ — на какой строке клетки стоит базовая линия строки текста.

Глифы берутся из шрифта DejaVu Sans Mono (свободная лицензия Bitstream Vera / DejaVu, см. https://dejavu-fonts.github.io/License.html).
На каждый знак по ШИРИНА×ВЫСОТА байт (строки подряд): байт — насколько точка закрыта знаком (0 — пусто, 255 — сплошь).
"""
import sys
from PIL import Image, ImageDraw, ImageFont

путь = sys.argv[1]
Ш = int(sys.argv[2])
В = int(sys.argv[3])
шрифт = ImageFont.truetype(путь, float(sys.argv[4]))
линия = int(sys.argv[5])
имя = sys.argv[6]
коды = list(range(32, 127)) + list(range(0x410, 0x450)) + [0x401, 0x451, 0xAB, 0xBB, 0x2014, 0x2116]
print("# создано инструментом сделать_шрифт_сглаженный.py из DejaVu Sans Mono (лицензия Bitstream Vera / DejaVu).")
print("# 165 знаков по %d байт: %d строк по %d байт, байт — закрытость точки от 0 до 255." % (Ш * В, В, Ш))
print(".section .rodata")
print(".balign 16")
print(".global sfera_font_%s_aa" % имя)
print("sfera_font_%s_aa:" % имя)
for к in коды:
    картинка = Image.new("L", (Ш, В), 0)
    рис = ImageDraw.Draw(картинка)
    рис.text((0, линия), chr(к), font=шрифт, fill=255, anchor="ls")
    for у in range(В):
        print("    .byte " + ",".join("%d" % картинка.getpixel((х, у)) for х in range(Ш)) + ("   # U+%04X" % к if у == 0 else ""))

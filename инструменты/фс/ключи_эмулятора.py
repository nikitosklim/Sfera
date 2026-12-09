#!/usr/bin/env python3
"""Текст (по строке на команду) -> команды sendkey для монитора QEMU с учётом раскладки терминала (Ф1 переключает; старт — [рус])."""
import sys
рус = dict(zip("йцукенгшщзхъфывапролджэячсмитьбю", "q w e r t y u i o p bracket_left bracket_right a s d f g h j k l semicolon apostrophe z x c v b n m comma dot".split()))
лат_знак = {" ": "spc", "/": "slash", ".": "dot", "-": "minus", ",": "comma"}
def команды(текст, раскладка="рус"):
    вых = []
    for з in текст:
        if з in рус:
            нужна, ключ = "рус", рус[з]
        elif з.isascii() and з.isalpha():
            нужна, ключ = "лат", з
        elif з.isdigit() or з == " ":
            нужна, ключ = раскладка, "spc" if з == " " else з
        elif з in лат_знак:
            нужна, ключ = "лат", лат_знак[з]
        elif з == "\n":
            нужна, ключ = раскладка, "ret"
        else:
            raise SystemExit("нет клавиши для " + з)
        if нужна != раскладка:
            вых.append("f1"); раскладка = нужна
        вых.append(ключ)
    return вых, раскладка
if __name__ == "__main__":
    # печатает по одной строке на команду; раскладка переходит из команды в команду
    р = "рус"
    for строка in sys.argv[1:]:
        ключи, р = команды(строка + "\n", р)
        print(" ".join(ключи))

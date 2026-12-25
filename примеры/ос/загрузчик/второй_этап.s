# второй_этап.s — второй этап загрузчика Сферы.
#
# Работает по адресу 0x7E00, начинает в 16-битном «реальном» режиме. Что делает:
#   1. включает адресную линию А20 (доступ к памяти выше 1 МБ);
#   2. узнаёт у БСВВ объём памяти (функция E820);
#   3. читает ядро с диска в память по адресу 0x20000;
#   4. переходит в 32-битный защищённый режим, копирует ядро на 1 МБ и обнуляет его область bss;
#   5. передаёт ядру управление так же, как это делает загрузчик по стандарту мультизагрузки
#      (eax = 0x2BADB002, ebx = адрес сведений), поэтому то же ядро грузится и этим загрузчиком, и эмулятор напрямую.
#
# Числа ниже подставляет сборочный скрипт: ЯДРО_СЕКТОРОВ, ЯДРО_ПЕРВЫЙ_СЕКТОР, ЯДРО_ДВОЙНЫХ_СЛОВ,
# ЯДРО_КОНЕЦ_ОБРАЗА, BSS_ДВОЙНЫХ_СЛОВ, ЯДРО_ВХОД.

.intel_syntax noprefix
.set МАКС_ШИРИНА, 1920
.set МАКС_ВЫСОТА, 1200
.code16
.section .text
.global _start
_start:
    mov byte ptr [диск], dl
.ifdef ОТЛАДКАПОРТ
    call порт_иниц
    mov al, 0x30                    # '0' — загрузчик стартовал
    call порт_печать
.endif

    in al, 0x92                     # включаем А20 «быстрым» способом
    or al, 2
    and al, 0xFE
    out 0x92, al

    # сведения для ядра по адресу 0x6000: флаги, нижняя память (КБ), верхняя память (КБ)
    mov dword ptr [0x6000], 1
    mov dword ptr [0x6004], 639
    mov dword ptr [0x6008], 0
    mov di, 0x6058                  # поля экрана — нули, пока не найдём режим
    xor eax, eax
    mov ecx, 6
    cld
    rep stosd
    xor ebx, ebx
    mov di, 0x500
1:  mov eax, 0xE820
    mov edx, 0x534D4150
    mov ecx, 24
    int 0x15
    jc 3f
    cmp eax, 0x534D4150
    jne 3f
    cmp dword ptr [di], 0x100000    # нужна свободная область, начинающаяся с 1 МБ
    jne 2f
    cmp dword ptr [di + 4], 0
    jne 2f
    cmp dword ptr [di + 16], 1
    jne 2f
    mov eax, dword ptr [di + 8]
    shr eax, 10
    mov dword ptr [0x6008], eax
2:  test ebx, ebx
    jnz 1b
3:

    # графика через БСВВ (ВРБ): из режимов с 32 битами на точку и линейной видеопамятью берём самый большой по площади,
    # но не меньше 800×600 и не больше МАКС_ШИРИНА×МАКС_ВЫСОТА (так экран остаётся удобным, пока ядро не умеет масштабировать интерфейс)
    mov dword ptr [0x1300], 0       # площадь лучшего режима
    mov word ptr [0x1304], 0        # номер лучшего режима
    mov di, 0x1000
    mov ax, 0x4F00
    int 0x10
    cmp ax, 0x004F
    jne видео_нет
    mov si, word ptr [0x100E]       # список режимов: смещение и сегмент
    mov ax, word ptr [0x1010]
    mov fs, ax
перебор_режимов:
    mov cx, word ptr fs:[si]
    cmp cx, 0xFFFF
    je выбор_режима
    add si, 2
    push si
    push cx
    mov di, 0x1200
    mov ax, 0x4F01
    int 0x10
    pop cx
    pop si
    cmp ax, 0x004F
    jne перебор_режимов
    mov ax, word ptr [0x1200]       # свойства режима: поддерживается, цветной, графика, линейная память
    and ax, 0x99
    cmp ax, 0x99
    jne перебор_режимов
    cmp byte ptr [0x1219], 32
    jne перебор_режимов
    movzx eax, word ptr [0x1212]
    cmp eax, 800
    jb перебор_режимов
    cmp eax, МАКС_ШИРИНА
    ja перебор_режимов
    movzx edx, word ptr [0x1214]
    cmp edx, 600
    jb перебор_режимов
    cmp edx, МАКС_ВЫСОТА
    ja перебор_режимов
    imul eax, edx
    cmp eax, dword ptr [0x1300]
    jbe перебор_режимов
    mov dword ptr [0x1300], eax
    mov word ptr [0x1304], cx
    jmp перебор_режимов
выбор_режима:
    mov cx, word ptr [0x1304]
    test cx, cx
    jz видео_нет
    mov di, 0x1200                  # сведения о выбранном режиме (адрес, шаг строки, ширина, высота)
    mov ax, 0x4F01
    int 0x10
    cmp ax, 0x004F
    jne видео_нет
    mov bx, word ptr [0x1304]
    or bx, 0x4000                   # включить линейную видеопамять
    mov ax, 0x4F02
    int 0x10
    cmp ax, 0x004F
    jne видео_нет
    # сообщаем ядру, где экран (поля мультизагрузки: адрес, шаг строки, ширина, высота, глубина)
    mov dword ptr [0x6000], 0x1001
    mov eax, dword ptr [0x1228]
    mov dword ptr [0x6058], eax
    mov dword ptr [0x605C], 0
    movzx eax, word ptr [0x1210]
    mov dword ptr [0x6060], eax
    movzx eax, word ptr [0x1212]
    mov dword ptr [0x6064], eax
    movzx eax, word ptr [0x1214]
    mov dword ptr [0x6068], eax
    mov dword ptr [0x606C], 0x00010020
видео_нет:

    # читаем ядро кусками по 32 сектора; каждый кусок переносим на 1 МБ в защищённом
    # режиме обычным rep movsd. Раньше перенос делал БСВВ-вызовом 15h/87h — на старом
    # железе она иногда отрабатывает «успешно», но тишко копирует неверно, и ядро в
    # памяти оказывалось повреждённым (прыжок в ядро Lead сразу в мусор). cpu-копия
    # надёжна на любом БСВВ; без переноса ядро > 512 КБ до 1 МБ всё равно не влезло бы
    lgdt [указатель_gdt]
    mov word ptr [сегмент_чтения], 0x2000
    mov dword ptr [номер_сектора], ЯДРО_ПЕРВЫЙ_СЕКТОР
    mov ecx, ЯДРО_СЕКТОРОВ
4:  test ecx, ecx
    jz 6f
    mov ax, 32
    cmp ecx, 32
    jae 5f
    mov ax, cx
5:  mov word ptr [пакет + 2], ax
    mov bx, word ptr [сегмент_чтения]
    mov word ptr [пакет + 6], bx
    mov ebx, dword ptr [номер_сектора]
    mov dword ptr [пакет + 8], ebx
    movzx eax, ax
    mov dword ptr [куск_сект], eax
    mov dword ptr [остаток_сект], ecx     # ecx затирается в защищённом режиме — сохраняем остаток цикла
    push ax
    push ecx
.ifdef ОТЛАДКАПОРТ
    mov al, 0x2E                    # '.' — начало чтения куска
    call порт_печать
.endif
    mov si, offset пакет
    mov ah, 0x42
.ifdef ОТЛАДКАПОРТ
    mov al, 0x4B                    # 'K' — вызываем int13
    call порт_печать
.endif
    mov dl, byte ptr [диск]         # номер диска перечитываем ПОСЛЕ печати: она затирает dx
    int 0x13
    pop ecx
    pop ax
.ifdef ОТЛАДКАПОРТ
    mov al, 0x4A                    # 'J' — int13 вернул управление
    call порт_печать
.endif
    jc ошибка
    shl eax, 7                            # dword'ов = секторов * 128
    mov dword ptr [куск_слов], eax
.ifdef ОТЛАДКАПОРТ
    mov al, 0x2C                    # ',' — кусок прочитан успешно
    call порт_печать
.endif
    mov eax, cr0                          # вход в защищённый режим ради переноса куска
    or eax, 1
    mov cr0, eax
    jmp 0x08:.Lперенос
.Lперенос_назад:                          # возврат в реальный режим (код16), счётчики
.ifdef ОТЛАДКАПОРТ
    mov al, 0x52                    # 'R' — вернулись в реальный режим
    call порт_печать
.endif
    mov eax, cr0                          # снимаем защищённый режим уже внутри 16-битного кода
    and eax, 0xFFFFFFFE
    mov cr0, eax
    jmp 0x0000:.Lрежим_реал               # cs=0: в реальном режиме выборка кода идёт от cs<<4+ip,
                                          # а сегмент 0x18 дал бы сдвиг 0x180 и поток пошёл бы в мусор
.Lрежим_реал:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00                        # возвращаем стек на исходное место (после toggling он оставался 0x7000)
    mov eax, dword ptr [куск_сект]
    add dword ptr [номер_сектора], eax
    mov eax, dword ptr [куск_слов]
    shl eax, 2
    add dword ptr [скопировано], eax
    mov ecx, dword ptr [остаток_сект]
    sub ecx, dword ptr [куск_сект]
.ifdef ОТЛАДКАПОРТ
    mov al, 0x54                    # 'T' — счётчики цикла обновлены
    call порт_печать
.endif
    jmp 4b
.Lперенос:                                # код32: перенос куска 0x20000 -> 1 МБ +
    .code32
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x7000
    cld
.ifdef ОТЛАДКАПОРТ
    mov al, 0x2B                    # '+' — вошли в защищённый режим ради переноса
    call порт_печать32
.endif
    mov esi, 0x20000
    mov edi, dword ptr [скопировано]
    add edi, 0x100000
    mov ecx, dword ptr [куск_слов]
    rep movsd
.ifdef ОТЛАДКАПОРТ
    mov al, 0x3D                    # '=' — перенос куска завершён
    call порт_печать32
    # дамп сразу после ПЕРВОГО переноса: приёмник 1 МБ и источник 0x20000
    cmp dword ptr [скопировано], 0
    jne .d_пропуск1
    mov ebx, 0x100000
    mov ecx, 4
.d1_цикл:
    mov eax, dword ptr [ebx]
    call печ_хекс
    mov al, 0x20
    call порт_печать32
    add ebx, 4
    dec ecx
    jnz .d1_цикл
    mov al, 0x7C                    # '|'
    call порт_печать32
    mov ebx, 0x20000
    mov ecx, 4
.d1s_цикл:
    mov eax, dword ptr [ebx]
    call печ_хекс
    mov al, 0x20
    call порт_печать32
    add ebx, 4
    dec ecx
    jnz .d1s_цикл
.endif
.d_пропуск1:
    jmp 0x18:.Lперенос_назад
    .code16
6:
.ifdef ОТЛАДКАПОРТ
    mov al, 0x23                    # '#' — все куски прочитаны и перенесены
    call порт_печать
.endif
.ifdef ОТЛАДКАПОРТ
    mov al, 0x40                    # '@' — цикл завершён, входя в защищённый режим
    call порт_печать
.endif

    cli
    lgdt [указатель_gdt]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp 0x08:protected

ошибка:
.ifdef ОТЛАДКАПОРТ
    mov al, 0x78                    # 'x' — ошибка чтения диска
    call порт_печать
.endif
    mov si, offset сообщение_ошибки
7:  lodsb
    test al, al
    jz 8f
    mov ah, 0x0E
    mov bx, 7
    int 0x10
    jmp 7b
8:  hlt
    jmp 8b

.code32
protected:
.ifdef ОТЛАДКАПОРТ
    mov al, 0x53                    # 'S' — защищены й режим после цикла
    call порт_печать32
    # контрольная сумма ядра в памяти: сумма dword'ов по области ядра
.ifdef ОТЛАДКАПОРТ
    mov al, 0x63                    # 'c' — считаем контрольную сумму
    call порт_печать32
.endif
    xor eax, eax
    mov ebx, 0x100000
    mov ecx, ЯДРО_ДВОЙНЫХ_СЛОВ
.х_сум:
    add eax, dword ptr [ebx]
    add ebx, 4
    dec ecx
    jnz .х_сум
.ifdef ОТЛАДКАПОРТ
    mov al, 0x68                    # 'h' — сумма посчитана, печатаем
    call порт_печать32
.endif
    call печ_хекс
.ifdef ОТЛАДКАПОРТ
    mov al, 0x69                    # 'i' — hex напечатан
    call порт_печать32
    # дамп памяти: по 4 dword с 0x100000 и с 0x300000 (сравнить с файлом ядра)
    mov ebx, 0x100000
    mov ecx, 4
.d_цикл:
    mov eax, dword ptr [ebx]
    call печ_хекс
    mov al, 0x20
    call порт_печать32
    add ebx, 4
    dec ecx
    jnz .d_цикл
    mov al, 0x7C                    # '|'
    call порт_печать32
    mov ebx, 0x1B0000
    mov ecx, 4
.d2_цикл:
    mov eax, dword ptr [ebx]
    call печ_хекс
    mov al, 0x20
    call порт_печать32
    add ebx, 4
    dec ecx
    jnz .d2_цикл
.endif
    mov al, 0x20                    # пробел-разделитель
    call порт_печать32
.endif
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov fs, ax
    mov gs, ax
    mov esp, 0x7000
    cld
    cmp dword ptr [0x6058], 0       # если экран включён — рисуем сообщение нашим шрифтом (с кириллицей)
    je 9f
    mov edi, dword ptr [0x6058]     # фон
    mov edx, 600
11: mov ecx, 800
    mov eax, 0x00104040             # отладочный маркер: бирюзовый фон = надпись нарисована
    rep stosd
    mov eax, dword ptr [0x6060]
    sub eax, 3200
    add edi, eax
    dec edx
    jnz 11b
    mov esi, offset сообщение_загрузчика
    mov edi, dword ptr [0x6058]
    mov ebp, dword ptr [0x6060]
12: movzx eax, byte ptr [esi]
    cmp al, 255
    je 9f
    inc esi
    shl eax, 4
    add eax, offset sfera_font_8x16
    push edi
    mov ecx, 16
13: mov dl, byte ptr [eax]
    inc eax
    push edi
    mov bl, 8
14: test dl, 0x80
    jz 15f
    mov dword ptr [edi], 0x00DCE6F0
15: shl dl, 1
    add edi, 4
    dec bl
    jnz 14b
    pop edi
    add edi, ebp
    dec ecx
    jnz 13b
    pop edi
    add edi, 32
    jmp 12b
9:
# для отладки: -defsym ПАУЗА=1 останавливает загрузчик после вывода сообщения
.ifdef ПАУЗА
    cli
99: hlt
    jmp 99b
.endif
    # ядро уже на 1 МБ: куски переносились по ходу чтения
    mov edi, ЯДРО_КОНЕЦ_ОБРАЗА      # обнуляем bss ядра
    mov ecx, BSS_ДВОЙНЫХ_СЛОВ
    xor eax, eax
    rep stosd
.ifdef ОТЛАДКАПОРТ
    mov al, 0x42                    # 'B' — bss обнулён
    call порт_печать32
.endif
    # отладочный маркер: bss обнулён, сейчас передаём управление ядру — красим в оранжевый
    cmp dword ptr [0x6058], 0
    je .Lоранж_конец
    mov edi, dword ptr [0x6058]
    mov edx, 600
.Lоранж_строка:
    mov ecx, 800
    mov eax, 0x00402000
    rep stosd
    mov eax, dword ptr [0x6060]
    sub eax, 3200
    add edi, eax
    dec edx
    jnz .Lоранж_строка
.Lоранж_конец:
.ifdef ОТЛАДКАПОРТ
    mov al, 0x47                    # 'G' — передаём управление ядру
    call порт_печать32
.endif
    mov eax, 0x2BADB002
    mov ebx, 0x6000
    mov ecx, ЯДРО_ВХОД
    jmp ecx

.ifdef ОТЛАДКАПОРТ
# отладочный вывод в COM1 (0x3F8) для диагностики на реальном железе; в релизе выключено
.code16
порт_иниц:
    mov dx, 0x3FB
    mov al, 0x83                    # DLAB=1
    out dx, al
    mov dx, 0x3F8
    xor al, al
    out dx, al
    inc dx
    mov al, 1
    out dx, al
    mov dx, 0x3FB
    mov al, 3                       # DLAB=0, 8N1
    out dx, al
    ret
порт_печать:                        # символ в al
    push ax
.печ_ожид:
    mov dx, 0x3FD
    in al, dx
    test al, 0x20                   # THR empty?
    jz .печ_ожид
    pop ax
    mov dx, 0x3F8
    out dx, al
    ret
.code32
порт_печать32:                      # тот же символ в al, для вызова из защищённого режима
    push ax
.печ32_ожид:
    mov dx, 0x3FD
    in al, dx
    test al, 0x20
    jz .печ32_ожид
    pop ax
    mov dx, 0x3F8
    out dx, al
    ret
печ_хекс:                           # напечатать eax восемью hex-цифрами
    push eax
    mov ecx, 8
.х_цикл:
    rol eax, 4
    mov edx, eax
    and edx, 0xF
    cmp edx, 10
    jb .х_меньше
    add edx, 0x57                   # 'a' + (d-10)
.х_меньше:
    mov al, dl
    call порт_печать32
    dec ecx
    jnz .х_цикл
    pop eax
    ret
.code16
.endif

сообщение_загрузчика:
    .include "сообщение.inc"
.include "шрифт_8х16.s"
.section .text
.balign 8
gdt:
    .quad 0
    .quad 0x00CF9A000000FFFF        # 32-битный код, 4 ГБ
    .quad 0x00CF92000000FFFF        # 32-битные данные, 4 ГБ
    .quad 0x00009A000000FFFF        # 16-битный код: возврат из защищённого режима в цикл чтения
    .quad 0x000092000000FFFF        # 16-битные данные
указатель_gdt:
    .word указатель_gdt - gdt - 1
    .long gdt

диск:
    .byte 0
.balign 4
номер_сектора:
    .long 0
сегмент_чтения:
    .word 0
.balign 8
таблица_копирования:                # для БСВВ 15h/87h: пустая, сама таблица, откуда (0x20000), куда (1 МБ + уже перенесённое), две служебные
    .quad 0
    .quad 0
    .word 0xFFFF, 0x0000
    .byte 0x02, 0x93, 0, 0
    .word 0xFFFF, 0x0000
    .byte 0x10, 0x93, 0, 0
    .quad 0
    .quad 0
скопировано:
    .long 0
куск_сект:
    .long 0
куск_слов:
    .long 0
остаток_сект:
    .long 0
сообщение_ошибки:
    .asciz "Sfera: oshibka chteniya yadra\r\n"
.balign 4
пакет:
    .byte 0x10, 0
    .word 0
    .word 0                         # смещение
    .word 0                         # сегмент
    .quad 0

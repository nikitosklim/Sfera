# запуск_х86_64.s — (стартовый код без вывода на экран и без printf: всё остальное делает рантайм на Сфере)
# Исходный комментарий ядро_64.s:
# ядро_64.s — второй, решающий шаг к настоящей загрузке "на голом
# железе": полный переход из 32-битного защищённого режима (в котором
# мультизагрузка передаёт управление) в 64-битный (long mode) — тот самый,
# в котором работает весь наш компилятор — чтобы наконец вызвать
# настоящую, скомпилированную языком Сфера функцию "main" БЕЗ какой-либо
# операционной системы вообще.
#
# Последовательность перехода — хорошо документированная (см. OSDev
# wiki "Setting Up Long Mode"), но объёмная: настройка таблиц страниц,
# включение PAE, загрузка адреса таблиц в CR3, включение long mode через
# регистр EFER, включение самой страничной адресации, и, наконец,
# загрузка 64-битной ГТД с дальним переходом в 64-битный код.

.intel_syntax noprefix

.set MULTIBOOT_МАГИЯ, 0x1BADB002
.set MULTIBOOT_ФЛАГИ, 0x0
.set MULTIBOOT_КОНТРОЛЬНАЯ_СУММА, -(MULTIBOOT_МАГИЯ + MULTIBOOT_ФЛАГИ)

.section .multiboot,"a"
.align 4
    .long MULTIBOOT_МАГИЯ
    .long MULTIBOOT_ФЛАГИ
    .long MULTIBOOT_КОНТРОЛЬНАЯ_СУММА

.section .bss
.align 16
стек_снизу:
    .skip 16384
стек_сверху:

# Таблицы страниц для перехода в long mode — используем страницы по 2 МБ
# ("huge pages"), это позволяет обойтись всего одной записью на каждом
# уровне вместо полной четырёхуровневой иерархии с 4 КБ страницами.
# Каждая таблица обязана быть выровнена по границе 4 КБ.
.align 4096
пмл4:
    .skip 4096
пдпт:
    .skip 4096
пд:
    .skip 4096
пд_высокий:
    .skip 4096
пд_средний:
    .skip 4096
.align 8
инфо_загрузчика:
    .skip 8

# НОВОЕ: область памяти для распределителя структур (см. подробное
# объяснение в арена_распределитель.код — тот же самый bump allocator,
# написанный на языке Сфера, что уже работал в автономном Linux-режиме,
# просто теперь со своей, отдельной ареной прямо здесь). Помещается в
# только что расширенное отображение памяти (0-4 МБ).
.align 16
арена64:
    .skip 1048576

.section .rodata
.align 8
подпись_результата:
    .asciz "\nResult: "

.align 8
gdt64:
    .quad 0                              # обязательный нулевой дескриптор
    .quad 0x00209A0000000000              # 64-битный код: present, исполняемый, кольцо 0, бит L (long mode)
    .quad 0x0000920000000000              # данные: present, доступен для записи, кольцо 0
    .quad 0x0000F20000000000              # 0x18: данные пользователя (кольцо 3)
    .quad 0x0020FA0000000000              # 0x20: 64-битный код пользователя (кольцо 3)
gdt64_tss:
    .quad 0                               # 0x28: дескриптор ССЗ (16 байт) — заполняется в sfera_tss_init
    .quad 0
gdt64_конец:
gdt64_указатель:
    .word gdt64_конец - gdt64 - 1
    .quad gdt64

.section .text
.global _start
.code32
_start:
    mov dword ptr [инфо_загрузчика], ebx
    mov esp, offset стек_сверху
    # отладочный маркер: управление передано ядру — красим экран в синий (до включения paging, плоские сегменты)
    mov esi, dword ptr [инфо_загрузчика]
    cmp dword ptr [esi + 0x58], 0
    je .Lсиний_конец
    mov edi, dword ptr [esi + 0x58]
    mov edx, 600
.Lсиний_строка:
    mov ecx, 800
    mov eax, 0x00202080
    rep stosd
    mov eax, dword ptr [esi + 0x60]
    sub eax, 3200
    add edi, eax
    dec edx
    jnz .Lсиний_строка
.Lсиний_конец:

    # --- Шаг 1: строим таблицы страниц (identity mapping первых 2 МБ) ---
    # PML4[0] -> PDPT (present + доступна для записи)
    mov eax, offset пдпт
    or eax, 0b11
    mov dword ptr [пмл4], eax
    mov dword ptr [пмл4 + 4], 0

    # PDPT[0] -> PD (present + доступна для записи)
    mov eax, offset пд
    or eax, 0b11
    mov dword ptr [пдпт], eax
    mov dword ptr [пдпт + 4], 0

    # PD[0] и PD[1] -> две страницы по 2 МБ (0-2МБ и 2-4МБ), начиная с
    # физического адреса 0 (present + доступна для записи + флаг
    # "страница 2 МБ") — расширено с одной страницы до двух, чтобы
    # осталось место для арены распределителя памяти (см. ниже) —
    # ядро загружается по адресу 1 МБ, значит одной страницы (0-2МБ)
    # было бы впритык.
    # PD: первый гигабайт целиком (512 страниц по 2 МБ), физический адрес = виртуальному
    xor ecx, ecx
1:  mov eax, ecx
    shl eax, 21
    or eax, 0x83
    mov dword ptr [пд + ecx * 8], eax
    mov dword ptr [пд + ecx * 8 + 4], 0
    inc ecx
    cmp ecx, 512
    jne 1b

    # PDPT[3] -> таблица на 1 ГБ (адреса 0xC0000000–0xFFFFFFFF, там видеопамять и устройства СПК);
    # страницы по 2 МБ, без кэширования (бит PCD)
    mov eax, offset пд_высокий
    or eax, 0b11
    mov dword ptr [пдпт + 24], eax
    mov dword ptr [пдпт + 28], 0
    xor ecx, ecx
2:  mov eax, ecx
    shl eax, 21
    add eax, 0xC0000000
    or eax, 0x93
    mov dword ptr [пд_высокий + ecx * 8], eax
    mov dword ptr [пд_высокий + ecx * 8 + 4], 0
    inc ecx
    cmp ecx, 512
    jne 2b

    # PDPT[2] -> таблица на 2–3 ГБ (0x80000000–0xBFFFFFFF). Видеобиос/БСВВ часто кладёт
    # туда линейную видеопамять — ровно то же делает UEFI-путь (_старт_уефи) ниже. В
    # BIOS-пути этого отображения не было: ядро не могло обратиться к фреймбуферу в 2–3 ГБ
    # и умирало при первом же рисовании, поэтому на экране висела надпись загрузчика.
    mov eax, offset пд_средний
    or eax, 0b11
    mov dword ptr [пдпт + 16], eax
    mov dword ptr [пдпт + 20], 0
    xor ecx, ecx
3:  mov eax, ecx
    shl eax, 21
    add eax, 0x80000000
    or eax, 0x93
    mov dword ptr [пд_средний + ecx * 8], eax
    mov dword ptr [пд_средний + ecx * 8 + 4], 0
    inc ecx
    cmp ecx, 512
    jne 3b

    # --- Шаг 2: включаем PAE (Physical Address Extension) — бит 5 в CR4 ---
    mov eax, cr4
    or eax, 1 << 5
    mov cr4, eax

    # --- Шаг 3: загружаем физический адрес PML4 в CR3 ---
    mov eax, offset пмл4
    mov cr3, eax

    # --- Шаг 4: включаем Long Mode — бит LME в MSR EFER (адрес 0xC0000080) ---
    mov ecx, 0xC0000080
    rdmsr
    or eax, 1 << 8
    wrmsr

    # --- Шаг 5: включаем саму страничную адресацию — бит PG в CR0 (бит 31) ---
    mov eax, cr0
    or eax, 1 << 31
    mov cr0, eax

    # --- Шаг 6: загружаем 64-битную ГТД и делаем дальний переход ---
    # Именно этот переход и переключает процессор в полноценный
    # 64-битный режим выполнения — до этого момента, несмотря на все
    # предыдущие шаги, инструкции всё ещё декодируются как 32-битные.
    lgdt [gdt64_указатель]
    jmp 0x08:точка_входа_64

.code64
точка_входа_64:
    # Настраиваем сегментные регистры данных на наш сегмент данных
    # (индекс 2 в ГТД, то есть смещение 2*8=0x10) — в 64-битном режиме
    # они по большей части игнорируются процессором, но должны быть
    # валидными, иначе последующие инструкции с памятью могут вызвать
    # исключение.
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax

    # Тот же стек, что использовался в 32-битном коде, — он уже
    # идентично отображён (identity-mapped) и полностью годится для
    # использования как RSP в 64-битном режиме.
    mov rsp, offset стек_сверху

    # ЗДЕСЬ И ПРОИСХОДИТ ГЛАВНОЕ: вызов настоящей, скомпилированной
    # языком Сфера функции "main" — БЕЗ Linux, БЕЗ libc, БЕЗ вообще
    # какой-либо операционной системы, только что включённый нами самими
    # 64-битный режим процессора.
    # Включаем SSE: без этого любые дробные вычисления вызывают исключение
    # «неверная команда» (процессор в long mode считает дробные числа через SSE).
    mov rax, cr0
    and ax, 0xFFFB          # CR0.EM = 0 (эмуляции сопроцессора нет)
    or ax, 0x2              # CR0.MP = 1
    mov cr0, rax
    mov rax, cr4
    or ax, 0x600            # CR4.OSFXSR и CR4.OSXMMEXCPT
    mov cr4, rax

    call sfera_idt_init
    call sfera_tss_init
    call main

остановка:
    cli
    hlt
    jmp остановка

# ---------------- Вход из ЕРИП ----------------
# Загрузчик ЕРИП (уефи/загрузчик_уефи.s) уже включил 64-битный режим и положил ядро по адресу 1 МБ.
# Здесь мы строим свои таблицы страниц и ГТД, как в 32-битном пути выше, и идём в main.
# На входе: rbx — адрес «сведений загрузчика» (в том же виде, что у мультизагрузки), память после ядра обнулена.
.global _старт_уефи
.code64
_старт_уефи:
    cli
    mov dword ptr [rip + инфо_загрузчика], ebx
    lea rsp, [rip + стек_сверху]
    lea rax, [rip + пдпт]
    or rax, 3
    mov qword ptr [rip + пмл4], rax
    lea rax, [rip + пд]
    or rax, 3
    mov qword ptr [rip + пдпт], rax
    lea rdx, [rip + пд]
    xor ecx, ecx
1:  mov rax, rcx
    shl rax, 21
    or rax, 0x83
    mov qword ptr [rdx + rcx * 8], rax
    inc ecx
    cmp ecx, 512
    jne 1b
    # 3–4 ГБ (видеопамять и устройства СПК) и 2–3 ГБ (туда ЕРИП часто ставит видеопамять): без кэширования
    lea rax, [rip + пд_высокий]
    or rax, 3
    mov qword ptr [rip + пдпт + 24], rax
    lea rdx, [rip + пд_высокий]
    xor ecx, ecx
2:  mov rax, rcx
    shl rax, 21
    mov r8, 0xC0000000
    add rax, r8
    or rax, 0x93
    mov qword ptr [rdx + rcx * 8], rax
    inc ecx
    cmp ecx, 512
    jne 2b
    lea rax, [rip + пд_средний]
    or rax, 3
    mov qword ptr [rip + пдпт + 16], rax
    lea rdx, [rip + пд_средний]
    xor ecx, ecx
3:  mov rax, rcx
    shl rax, 21
    mov r8, 0x80000000
    add rax, r8
    or rax, 0x93
    mov qword ptr [rdx + rcx * 8], rax
    inc ecx
    cmp ecx, 512
    jne 3b
    lea rax, [rip + пмл4]
    mov cr3, rax
    lea rax, [rip + gdt64_указатель]
    lgdt [rax]
    push 0x08
    lea rax, [rip + 4f]
    push rax
    lretq
4:  mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    xor eax, eax
    mov fs, ax
    mov gs, ax
    mov rax, cr0
    and ax, 0xFFFB
    or ax, 0x2
    mov cr0, rax
    mov rax, cr4
    or ax, 0x600
    mov cr4, rax
    call sfera_idt_init
    call sfera_tss_init
    call main
    jmp остановка

# Куча для распределителя на Сфере (стандартная_библиотека/голое_железо.код).
.global sfera_куча_начало
sfera_куча_начало:
    lea rax, [rip + арена64]
    ret

.global sfera_куча_размер
sfera_куча_размер:
    mov rax, 1048576
    ret


# ---------------- Прерывания ----------------
# Таблица дескрипторов прерываний (ТДП): 256 записей по 16 байт.
.section .bss
.align 16
idt:
    .skip 4096
idt_указатель:
    .skip 16

.section .text
# rdx = адрес записи в ТДП, rax = адрес обработчика
записать_ворота:
    mov word ptr [rdx], ax
    mov word ptr [rdx + 2], 0x08          # сегмент кода
    mov byte ptr [rdx + 4], 0
    mov byte ptr [rdx + 5], 0x8E          # present, кольцо 0, «шлюз прерывания»
    mov r8, rax
    shr r8, 16
    mov word ptr [rdx + 6], r8w
    shr r8, 16
    mov dword ptr [rdx + 8], r8d
    mov dword ptr [rdx + 12], 0
    ret

.macro вектор номер, метка
    lea rax, [rip + \метка]
    lea rdx, [rip + idt + \номер * 16]
    call записать_ворота
.endm

.global sfera_idt_init
sfera_idt_init:
    # все 256 прерываний по умолчанию ведут в «аварийный» обработчик
    lea rax, [rip + прерывание_авария]
    lea rdx, [rip + idt]
    mov rcx, 256
1:  call записать_ворота
    add rdx, 16
    dec rcx
    jnz 1b
    вектор 0, авария_0
    вектор 1, авария_1
    вектор 2, авария_2
    вектор 3, авария_3
    вектор 4, авария_4
    вектор 5, авария_5
    вектор 6, авария_6
    вектор 7, авария_7
    вектор 8, авария_8
    вектор 9, авария_9
    вектор 10, авария_10
    вектор 11, авария_11
    вектор 12, авария_12
    вектор 13, авария_13
    вектор 15, авария_15
    вектор 16, авария_16
    вектор 17, авария_17
    вектор 18, авария_18
    вектор 19, авария_19
    вектор 20, авария_20
    вектор 21, авария_21
    вектор 22, авария_22
    вектор 23, авария_23
    вектор 24, авария_24
    вектор 25, авария_25
    вектор 26, авария_26
    вектор 27, авария_27
    вектор 28, авария_28
    вектор 29, авария_29
    вектор 30, авария_30
    вектор 31, авария_31
    вектор 34, авария_34
    вектор 35, авария_35
    вектор 36, авария_36
    вектор 37, авария_37
    вектор 38, авария_38
    вектор 40, авария_40
    вектор 41, авария_41
    вектор 42, авария_42
    вектор 43, авария_43
    вектор 44, авария_44
    вектор 45, авария_45
    вектор 46, авария_46
    вектор 39, ложное_прерывание_7
    вектор 47, ложное_прерывание_15
    вектор 14, прерывание_страницы        # ошибка страницы
    вектор 32, прерывание_таймер          # ЗП0 — таймер
    вектор 33, прерывание_клавиатура      # ЗП1 — клавиатура
    вектор 128, прерывание_сисвызов       # int 0x80 — системный вызов
    mov byte ptr [rip + idt + 128 * 16 + 5], 0xEE   # кольцо 3 разрешено вызывать: present, DPL=3, шлюз прерывания
    lea rax, [rip + idt]
    mov word ptr [rip + idt_указатель], 4095
    mov qword ptr [rip + idt_указатель + 2], rax
    lidt [rip + idt_указатель]
    ret

# Ложное прерывание контроллера (ЗП7 и ЗП15 бывают «пустыми» на настоящем железе): считаем и возвращаемся без EOI.
ложное_прерывание_7:
    push rax
    mov rax, 0x301060
    inc qword ptr [rax]
    pop rax
    iretq
ложное_прерывание_15:
    push rax
    mov rax, 0x301060
    inc qword ptr [rax]
    mov al, 0x20
    out 0x20, al
    pop rax
    iretq

# Аварии процессора и неожиданные прерывания: кладём в стек «номер» (и фиктивный код ошибки, если процессор его не кладёт),
# затем общий обработчик рисует сообщение на экране (sfera_avariya на Сфере) и останавливается.
авария_0:
    push 0
    push 0
    jmp общая_авария

авария_1:
    push 0
    push 1
    jmp общая_авария

авария_2:
    push 0
    push 2
    jmp общая_авария

авария_3:
    push 0
    push 3
    jmp общая_авария

авария_4:
    push 0
    push 4
    jmp общая_авария

авария_5:
    push 0
    push 5
    jmp общая_авария

авария_6:
    push 0
    push 6
    jmp общая_авария

авария_7:
    push 0
    push 7
    jmp общая_авария

авария_8:
    push 8
    jmp общая_авария

авария_9:
    push 0
    push 9
    jmp общая_авария

авария_10:
    push 10
    jmp общая_авария

авария_11:
    push 11
    jmp общая_авария

авария_12:
    push 12
    jmp общая_авария

авария_13:
    push 13
    jmp общая_авария

авария_15:
    push 0
    push 15
    jmp общая_авария

авария_16:
    push 0
    push 16
    jmp общая_авария

авария_17:
    push 17
    jmp общая_авария

авария_18:
    push 0
    push 18
    jmp общая_авария

авария_19:
    push 0
    push 19
    jmp общая_авария

авария_20:
    push 0
    push 20
    jmp общая_авария

авария_21:
    push 21
    jmp общая_авария

авария_22:
    push 0
    push 22
    jmp общая_авария

авария_23:
    push 0
    push 23
    jmp общая_авария

авария_24:
    push 0
    push 24
    jmp общая_авария

авария_25:
    push 0
    push 25
    jmp общая_авария

авария_26:
    push 0
    push 26
    jmp общая_авария

авария_27:
    push 0
    push 27
    jmp общая_авария

авария_28:
    push 0
    push 28
    jmp общая_авария

авария_29:
    push 0
    push 29
    jmp общая_авария

авария_30:
    push 30
    jmp общая_авария

авария_31:
    push 0
    push 31
    jmp общая_авария

авария_34:
    push 0
    push 34
    jmp общая_авария

авария_35:
    push 0
    push 35
    jmp общая_авария

авария_36:
    push 0
    push 36
    jmp общая_авария

авария_37:
    push 0
    push 37
    jmp общая_авария

авария_38:
    push 0
    push 38
    jmp общая_авария

авария_40:
    push 0
    push 40
    jmp общая_авария

авария_41:
    push 0
    push 41
    jmp общая_авария

авария_42:
    push 0
    push 42
    jmp общая_авария

авария_43:
    push 0
    push 43
    jmp общая_авария

авария_44:
    push 0
    push 44
    jmp общая_авария

авария_45:
    push 0
    push 45
    jmp общая_авария

авария_46:
    push 0
    push 46
    jmp общая_авария

общая_авария:
    cli
    # Исключение произошло в пользовательской программе (cs с кольцом 3): завершаем только программу, ядро живёт дальше.
    test qword ptr [rsp + 24], 3
    jz 2f
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    and rsp, -16
    call "sfera_исключение_пользователя"
    mov qword ptr [0x300E08], 1
    mov qword ptr [0x300E10], -1
    jmp выйти_из_пользователя
2:
    mov rdi, [rsp]
    mov rsi, [rsp + 8]
    mov rdx, [rsp + 16]
    and rsp, -16
    call sfera_avariya
1:  hlt
    jmp 1b
.weak sfera_avariya
sfera_avariya:
    ret
.weak "sfera_исключение_пользователя"
"sfera_исключение_пользователя":
    ret

# Любое неожиданное прерывание или исключение: пишем «!» в COM1 и останавливаемся.
прерывание_авария:
    mov dx, 0x3F8
    mov al, 33
    out dx, al
    cli
1:  hlt
    jmp 1b

# Вход в прерывание: сохраняем регистры и состояние сопроцессора, зовём функцию Сферы.
.macro вход_в_прерывание функция
    push rbp
    push rax
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rbp, rsp
    and rsp, -16
    sub rsp, 512
    fxsave [rsp]
    call \функция
    fxrstor [rsp]
    mov rsp, rbp
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
    iretq
.endm

# Прерывание таймера — переключение задач. Сохраняем все регистры и состояние сопроцессора на стеке
# текущей задачи (кадр 640 байт: 512 — fxsave, 8 — выравнивание, 80 — регистры, 40 — кадр прерывания),
# зовём sfera_irq_timer(кадр) на Сфере и переходим на стек того кадра, который она вернёт.
# Если задач нет, функция возвращает тот же кадр.
прерывание_таймер:
    push rbp
    push rax
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    sub rsp, 520
    fxsave [rsp]
    mov rdi, rsp
    call sfera_irq_timer
    mov rsp, rax
    fxrstor [rsp]
    add rsp, 520
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
    iretq
прерывание_клавиатура:
    вход_в_прерывание sfera_irq_kbd

# ---------------- Пользовательский режим (кольцо 3) ----------------
.section .bss
.align 16
tss:
    .skip 104
сохранённый_стек_ядра:
    .skip 8

.section .text
# Заполняет дескриптор ССЗ в ГТД и загружает регистр задачи. При входе из кольца 3 процессор берёт стек ядра из tss.rsp0.
.global sfera_tss_init
sfera_tss_init:
    lea rax, [rip + tss]
    lea rdx, [rip + gdt64_tss]
    mov word ptr [rdx], 103
    mov word ptr [rdx + 2], ax
    shr rax, 16
    mov byte ptr [rdx + 4], al
    mov byte ptr [rdx + 5], 0x89          # present, ССЗ 64 бита (свободный)
    mov byte ptr [rdx + 6], 0
    mov byte ptr [rdx + 7], ah
    shr rax, 16
    mov dword ptr [rdx + 8], eax
    mov dword ptr [rdx + 12], 0
    mov ax, 0x28
    ltr ax
    ret

# sfera_войти_в_пользователя(вход, вершина_стека): переходит в кольцо 3 и возвращается, когда программа
# вызвала «выход» (или нарушила защиту): тогда возвращает код завершения.
.global "sfera_войти_в_пользователя"
"sfera_войти_в_пользователя":
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov [rip + сохранённый_стек_ядра], rsp
    mov rax, rsp
    and rax, -16
    lea rdx, [rip + tss]
    mov [rdx + 4], rax                    # rsp0: сюда процессор положит кадр при прерывании из кольца 3
    push 0x1B                             # ss пользователя
    push rsi                              # rsp пользователя
    push 0x202                            # rflags: прерывания разрешены
    push 0x23                             # cs пользователя
    push rdi                              # rip
    iretq

# Возврат из пользовательского режима в ядро (код завершения лежит по адресу 0x300E10).
выйти_из_пользователя:
    mov qword ptr [0x300E08], 0
    mov rax, [0x300E10]
    mov rsp, [rip + сохранённый_стек_ядра]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    sti
    ret

# Системный вызов int 0x80: rax — номер, rdi, rsi, rdx — параметры; результат в rax.
# Зовёт sfera_сисвызов_ядро(номер, а, б, в).
прерывание_сисвызов:
    push rbp
    push rax
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rcx, rdx
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, rax
    mov rbp, rsp
    and rsp, -16
    sub rsp, 512
    fxsave [rsp]
    call "sfera_сисвызов_ядро"
    fxrstor [rsp]
    mov rsp, rbp
    cmp qword ptr [0x300E08], 0
    jne выйти_из_пользователя
    mov [rsp + 64], rax                   # результат — в сохранённый rax пользователя
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
    iretq

# Ошибка страницы: процессор кладёт в стек код ошибки; адрес обращения лежит в CR2.
# Вызываем sfera_pf(код_ошибки, адрес). Если функция вернулась, обращение повторяется.
прерывание_страницы:
    push rbp
    mov rbp, rsp
    push rax
    push rcx
    push rdx
    push rsi
    push rdi
    push r8
    push r9
    push r10
    push r11
    mov rdi, [rbp + 8]
    mov rsi, cr2
    and rsp, -16
    sub rsp, 512
    fxsave [rsp]
    call sfera_pf
    cmp qword ptr [0x300E08], 0
    jne выйти_из_пользователя
    fxrstor [rsp]
    lea rsp, [rbp - 72]
    pop r11
    pop r10
    pop r9
    pop r8
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rax
    pop rbp
    add rsp, 8
    iretq

# Для программы на Сфере: данные загрузчика, регистр CR3 и сброс записи в кэше страниц.
.global "sfera_инфо_загрузчика"
"sfera_инфо_загрузчика":
    mov eax, dword ptr [rip + инфо_загрузчика]
    ret
.global "sfera_cr3"
"sfera_cr3":
    mov rax, cr3
    ret
.global "sfera_сбросить_страницу"
"sfera_сбросить_страницу":
    invlpg [rdi]
    ret

# Адреса пропорционального шрифта интерфейса (Inter, формат «.шрифт»): для масштаба 1 и для масштаба 2.
.global "sfera_шрифт_инт1_адрес"
"sfera_шрифт_инт1_адрес":
    lea rax, [rip + sfera_font_inter1]
    ret

.global "sfera_шрифт_инт2_адрес"
"sfera_шрифт_инт2_адрес":
    lea rax, [rip + sfera_font_inter2]
    ret

# Адрес сглаженного шрифта 12×28 для масштаба 2 (по 336 байт на знак).
.global "sfera_шрифт_сглаж12_адрес"
"sfera_шрифт_сглаж12_адрес":
    lea rax, [rip + sfera_font_12x28_aa]
    ret

# Адрес сглаженного шрифта 14×30 для масштаба 2 (по 420 байт на знак).
.global "sfera_шрифт_сглаж14_адрес"
"sfera_шрифт_сглаж14_адрес":
    lea rax, [rip + sfera_font_14x30_aa]
    ret

# Адрес сглаженного шрифта 16×32 для масштаба 2 (по 512 байт на знак).
.global "sfera_шрифт_сглаж16_адрес"
"sfera_шрифт_сглаж16_адрес":
    lea rax, [rip + sfera_font_16x32_aa]
    ret

# Адрес сглаженного шрифта 7×15 (по 105 байт на знак).
.global "sfera_шрифт_сглаж7_адрес"
"sfera_шрифт_сглаж7_адрес":
    lea rax, [rip + sfera_font_7x15_aa]
    ret

# Адрес сглаженного шрифта 8×16 (по 128 байт на знак).
.global "sfera_шрифт_сглаж_адрес"
"sfera_шрифт_сглаж_адрес":
    lea rax, [rip + sfera_font_8x16_aa]
    ret

# Адрес растрового шрифта для программы на Сфере.
.global "sfera_шрифт_адрес"
"sfera_шрифт_адрес":
    lea rax, [rip + sfera_font_8x16]
    ret

# Если программа не определила обработчики, ничего не делаем и подтверждаем прерывание.
.weak sfera_irq_timer
sfera_irq_timer:
    mov rax, rdi
    ret
.weak sfera_pf
sfera_pf:
    cli
1:  hlt
    jmp 1b
.weak "sfera_сисвызов_ядро"
"sfera_сисвызов_ядро":
    mov rax, -1
    ret
.weak sfera_irq_kbd
sfera_irq_kbd:
    ret

.section .note.GNU-stack,"",@progbits

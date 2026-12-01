# рамдиск.s — системный диск в памяти: готовый образ СФС (рамдиск.img, 256 секторов) внутри ядра.
.intel_syntax noprefix
.section .rodata
.align 4096
рамдиск_начало:
    .incbin "рамдиск.img"

.text
.global "sfera_рамдиск_адрес"
"sfera_рамдиск_адрес":
    lea rax, [rip + рамдиск_начало]
    ret

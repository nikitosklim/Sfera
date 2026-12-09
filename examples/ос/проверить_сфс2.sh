#!/bin/bash
# Проверка чтения СФС2 в ядре. Собирает том из examples/ос/сфс2_образец (инструмент инструменты/фс/сфс2.py),
# загружает ядро в эмулятор с этим томом вторым диском, набирает команды «том …» и сверяет вывод последовательного порта с ос.ожидание_сфс2.
# Затем портит последнюю ячейку главного блока (ядро обязано подключить прошлое поколение) и блок данных файла big.bin (чтение обязано отказать по сумме).
# Требуется: qemu-system-x86_64, python3, as, ld. Раскладку терминала ведёт инструменты/фс/ключи_эмулятора.py.
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
FS="$DIR/../../инструменты/фс"
WORK=$(mktemp -d)
cd "$WORK"
"$DIR/собрать_ядро.sh" "$WORK/ос.bin"
python3 -I "$FS/сфс2.py" создать том.img 2
python3 -I "$FS/сфс2.py" положить том.img "$DIR/сфс2_образец"
python3 -I "$FS/сфс2.py" проверить том.img >/dev/null

run_qemu() {
    IMG="$1"; OUT="$2"; shift 2
    rm -f "$OUT"
    KEYS=$(python3 -I "$FS/ключи_эмулятора.py" "$@")
    ( sleep 4
      N=0; until grep -aq 'Система готова' "$OUT" 2>/dev/null || [ $N -ge 120 ]; do sleep 0.5; N=$((N+1)); done; sleep 1
      echo "$KEYS" | while IFS= read -r LINE; do
          for K in $LINE; do echo "sendkey $K"; sleep 0.18; done; sleep 1.2
      done
      sleep 1; echo quit ) | timeout 240 qemu-system-x86_64 -m 64M -kernel ос.bin -drive "file=$IMG,format=raw,if=ide,index=2" -vga std -display none -serial "file:$OUT" -monitor stdio -no-reboot >/dev/null 2>&1 || true
    sed -n '/Система готова/,$p' "$OUT" | tail -n +2 | tr -d '\r' | sed 's/^\[лат\]/[рус]/' | python3 -I -c "import sys; [print(л.rstrip('\\n')[:90]) for л in sys.stdin]"
}

OK=1
cp том.img чистый.img
run_qemu чистый.img в1.txt "том" "том список" "том список docs" "том список docs/глубже" "том читать привет.txt" "том читать docs/readme.txt" "том читать docs/глубже/файл.txt" "том читать big.bin" "том читать docs" "том список нет" > итог1.txt
if [ -f "$DIR/ос.ожидание_сфс2" ] && diff -u "$DIR/ос.ожидание_сфс2" итог1.txt > разница1.txt; then
    echo "ПРОЙДЕНО: чтение СФС2 в ядре"
else
    echo "НЕ ПРОЙДЕНО: чтение СФС2 в ядре"; cat итог1.txt; OK=0
    [ -n "$SFS2_RECORD" ] && cp итог1.txt "$DIR/ос.ожидание_сфс2"
fi

cp том.img битый.img
python3 -I - <<'P'
f = open("битый.img", "r+b"); f.seek(2 * 4096 + 20); f.write(b"\xff\xff\xff\xff"); f.close()
P
run_qemu битый.img в2.txt "том" > итог2.txt
if grep -q "ПОДКЛЮЧЕНО ПРОШЛОЕ ПОКОЛЕНИЕ" итог2.txt; then
    echo "ПРОЙДЕНО: откат на прошлое поколение при порче главного блока"
else
    echo "НЕ ПРОЙДЕНО: откат на прошлое поколение"; cat итог2.txt; OK=0
fi

cp том.img данные.img
python3 - "$FS" <<'P'
import sys
sys.path.insert(0, sys.argv[1])
import сфс2 as ф
т = ф.открыть("данные.img")
_, у, _ = т.найти("big.bin")
участки = т._файл(у)[2]
т.закрыть() if hasattr(т, "закрыть") else None
f = open("данные.img", "r+b"); f.seek(участки[0][0] * 4096 + 777); f.write(b"Z"); f.close()
P
run_qemu данные.img в3.txt "том читать big.bin" > итог3.txt
if grep -q "сумма не сошлась" итог3.txt; then
    echo "ПРОЙДЕНО: порча данных замечена"
else
    echo "НЕ ПРОЙДЕНО: порча данных не замечена"; cat итог3.txt; OK=0
fi
[ $OK = 1 ]

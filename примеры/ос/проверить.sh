#!/bin/sh
# Собирает мини-ОС на Сфере, запускает в эмуляторе без окна, «набирает» команды на клавиатуре,
# сверяет вывод последовательного порта с ос.ожидание и снимок экрана — с ос.экран.md5.
# Режим «диск»:  ./проверить.sh диск  — ядро грузится с образа диска нашим загрузчиком (без -kernel).
# Режим «сата»:  ./проверить.sh сата  — диск с файлами подключён как ПИПН (контроллер РИВК), а не ИЭН.
# Режим «упш»:  ./проверить.sh упш  — в эмулятор добавлены контроллер УлИВК и накопитель УПШ (драйвер УПШ находит и опознаёт его).
# Режим «уефи»:  ./проверить.sh уефи  — загрузка через ЕРИП (прошивка ОПВМ, наш загрузчик уефи/BOOTX64.EFI), диск ПИПН.
# Требуется: qemu-system-x86_64, as, ld, собранный компилятор. Память эмулятора — 64 МБ.
set -e
DIR=$(cd "$(dirname "$0")" && pwd)
SFERA="${SFERA_BIN:-$DIR/../../target/release/запустить}"
WORK=$(mktemp -d)
MASHTAB=1
cd "$WORK"
"$DIR/собрать_ядро.sh" "$WORK/ос.bin"
rm -f ос.вывод экран.ppm
DATA="-drive file=данные.img,format=raw,if=ide,index=2"
SATA="-device ich9-ahci,id=ahci -drive file=данные.img,if=none,id=d0,format=raw -device ide-hd,drive=d0,bus=ahci.0"
WAIT=1
EXPECT="$DIR/ос.ожидание"
EXPECT_SCREEN="$DIR/ос.экран.md5"
if [ "$1" = "диск" ]; then
    "$DIR/собрать_образ.sh" ос.bin диск.img >/dev/null
    BOOT="-drive format=raw,file=диск.img"
    # загрузчик включает большой VBE-режим, масштаб интерфейса становится 2×, и сдвиг
    # мыши «упшпроба» докладывается в точках интерфейса ( вдвое меньше, чем при -kernel)
    EXPECT="$DIR/ос.ожидание_диск"
    EXPECT_SCREEN="$DIR/ос.экран_диск.md5"
    MASHTAB=2
    TITLE="мини-ОС с диска"
elif [ "$1" = "сата" ]; then
    BOOT="-kernel ос.bin"
    DATA="$SATA"
    EXPECT_SCREEN="$DIR/ос.экран_сата.md5"
    TITLE="мини-ОС, диск ПИПН"
elif [ "$1" = "уефи" ]; then
    mkdir -p esp/EFI/BOOT
    UEFI_MAX_W=800 UEFI_MAX_H=600 "$DIR/уефи/собрать_уефи.sh" ос.bin esp/EFI/BOOT/BOOTX64.EFI >/dev/null
    BOOT="-bios /usr/share/ovmf/OVMF.fd -drive file=fat:rw:esp,format=raw"
    DATA="$SATA"
    WAIT=18
    EXPECT="$DIR/ос.ожидание_уефи"
    EXPECT_SCREEN="$DIR/ос.экран_уефи.md5"
    TITLE="мини-ОС через ЕРИП"
elif [ "$1" = "упш" ]; then
    # контроллер УлИВК с высокоскоростным устройством (накопитель): проверяются запуск контроллера, сброс порта, описатели
    truncate -s 1M упш.img
    BOOT="-kernel ос.bin"
    DATA="$DATA -device usb-ehci,id=ehci -drive if=none,id=ud,file=упш.img,format=raw -device usb-storage,bus=ehci.0,drive=ud"
    EXPECT="$DIR/ос.ожидание_упш"
    EXPECT_SCREEN="$DIR/ос.экран_упш.md5"
    TITLE="мини-ОС с УПШ"
else
    BOOT="-kernel ос.bin"
    TITLE="мини-ОС"
fi
# «помощь» (русская раскладка по умолчанию), Ввод, Шифт+В Шифт+Ы, Ввод, «память», «страницы», «память»,
# «задачи», «программа» (кольцо 3), «нарушение» (защита памяти), «создать/показать/удалить» (запись файлов на диск), щелчки мышью («Все приложения» на верхней панели, «О системе», закрыть окно), Проводник и Редактор (создать файл «тест», написать «мир», сохранить, показать в Терминале), «сбой» (ошибка страницы → паника), снимок экрана, выход из эмулятор
( sleep $WAIT
  # ждём приглашения ядра (под ЕРИП загрузка прошивки занимает разное время)
  N=0; until grep -aq 'Система готова' ос.вывод 2>/dev/null || [ $N -ge 120 ]; do sleep 0.5; N=$((N+1)); done; sleep 1
  for K in g j v j o m ret shift-d shift-s ret g f v z n m ret c n h f y b w s ret g f v z n m ret p f l f x b ret g h j u h f v v f ret y f h e i t y b t ret a f q k s ret p f g e c n b n m spc g h b d t n ret p f g e c n b n m spc c x b n f k r f ret p f g e c n b n m spc y t n ret c j p l f n m spc f spc g h b d t n spc v b h ret g j r f p f n m spc f ret c j p l f n m spc f spc n t c n ret g j r f p f n m spc f ret e l f k b n m spc f ret a f q k s ret; do echo "sendkey $K"; sleep 0.15; done
  # мышь: курсор всегда ставим от левого верхнего угла (драйвер удваивает сдвиги), затем щёлкаем
  idti() {
    echo "mouse_move -300 -300"; sleep 0.5; echo "mouse_move -300 -300"; sleep 0.5
    X=$(( $1 * MASHTAB / 2 )); Y=$(( $2 * MASHTAB / 2 ))
    while [ $X -gt 0 ] || [ $Y -gt 0 ]; do
      DX=$X; [ $DX -gt 100 ] && DX=100
      DY=$Y; [ $DY -gt 100 ] && DY=100
      echo "mouse_move $DX $DY"; sleep 0.4
      X=$(( X - DX )); Y=$(( Y - DY ))
    done
    sleep 0.6
  }
  shchelk() { echo "mouse_button 1"; sleep 0.2; echo "mouse_button 0"; sleep 0.8; }
  dvoynoy() { echo "mouse_button 1"; sleep 0.2; echo "mouse_button 0"; sleep 0.3; echo "mouse_button 1"; sleep 0.2; echo "mouse_button 0"; sleep 1.5; }
  # «Все приложения» → пункт «О системе» (открывается окно) → кнопка закрытия окна (фокус возвращается в Терминал)
  idti 41 12; shchelk
  idti 60 130; shchelk
  idti 674 103; shchelk
  # окно «Сфера» (кнопка слева на панели): «Проверить обновления» и закрытие окна
  idti 15 12; shchelk
  idti 340 337; shchelk
  idti 604 73; shchelk
  # Проводник: двойной щелчок по значку «Файлы», «Создать» и имя «тест», двойной щелчок по новому файлу (откроется Редактор),
  # текст «мир» и Ф2 (сохранить), затем кнопка «Терминал» на верхней панели и команда «показать тест»
  idti 45 170; dvoynoy
  idti 310 86; shchelk
  for K in n t c n ret; do echo "sendkey $K"; sleep 0.2; done; sleep 1
  idti 250 158; dvoynoy
  for K in v b h f2; do echo "sendkey $K"; sleep 0.2; done; sleep 1
  idti 70 12; shchelk
  for K in g j r f p f n m spc n t c n ret; do echo "sendkey $K"; sleep 0.2; done; sleep 1
  # «Настройки»: Пуск → пункт «Настройки», карточка «Внешний вид», цвет акцента (зелёный) и обои (фиолетовые), затем кнопка «Терминал» на верхней панели
  idti 41 12; shchelk
  idti 60 158; shchelk
  idti 302 194; shchelk
  idti 284 218; shchelk
  idti 360 280; shchelk
  idti 70 12; shchelk
  # значки: перетаскиваем значок «Терминал» на другое место сетки и ставим ярлык файла кнопкой «На стол»
  idti 45 64; echo "mouse_button 1"; sleep 0.3; echo "mouse_move 20 20"; sleep 0.5; echo "mouse_move 20 50"; sleep 0.5; echo "mouse_move 20 25"; sleep 0.5; echo "mouse_button 0"; sleep 1
  # «Приложения»: Пуск → пункт «Приложения», кнопка «Файлы» на панели, перетаскиваем файл из списка в окно «Приложения»,
  # затем кнопка «На стол» (значок приложения появляется на рабочем столе)
  idti 41 12; shchelk
  idti 60 186; shchelk
  idti 97 12; shchelk
  idti 250 158; echo "mouse_button 1"; sleep 0.3; echo "mouse_move 100 40"; sleep 0.5; echo "mouse_move 100 40"; sleep 0.5; echo "mouse_move 5 5"; sleep 0.5; echo "mouse_button 0"; sleep 1
  idti 530 433; shchelk
  # «Устройства»: Пуск → пункт «Устройства» (перебор шины СПК), затем кнопка «Терминал» на верхней панели
  idti 41 12; shchelk
  idti 60 214; shchelk
  sleep 3
  # потом «упшпроба» сама сдвигает курсор на 20 точек и «нажимает» кнопку: ставим курсор левее, чтобы щелчок пришёлся на ту же кнопку «Терминал»
  idti 62 12; shchelk
  # контекстное меню: правая кнопка на пустом месте стола, пункт «Терминал»
  idti 500 560; echo "mouse_button 2"; sleep 0.2; echo "mouse_button 0"; sleep 0.8
  idti 560 501; shchelk
  # УПШ: «упшпроба» (разбор отчётов мыши и клавиатуры без устройства) и «упш» (что нашёл драйвер)
  for K in e g i g h j comma f ret; do echo "sendkey $K"; sleep 0.15; done; sleep 1
  for K in e g i ret; do echo "sendkey $K"; sleep 0.15; done; sleep 1
  # исключение в программе (файл с байтом 0x61 — неверная команда в 64-битном режиме): гибнет программа, ядро живёт
  for K in c j p l f n m spc e spc f1 a f1 ret; do echo "sendkey $K"; sleep 0.15; done; sleep 1
  for K in p f g e c n b n m spc e ret; do echo "sendkey $K"; sleep 0.15; done; sleep 2
  for K in c comma j q ret; do echo "sendkey $K"; sleep 0.15; done
  sleep 1; echo "screendump $WORK/экран.ppm"; sleep 0.5; echo quit ) | timeout 200 qemu-system-x86_64 -m 64M $BOOT $DATA -vga std -display none -serial "file:ос.вывод" -monitor stdio -no-reboot >/dev/null 2>&1 || true
if [ "$1" = "уефи" ]; then
    # в последовательный порт пишет и прошивка (её сообщения и управляющие коды) — оставляем вывод ядра
    sed -n '/^Сфера ОС /,$p' ос.вывод > ос.вывод.чистый && mv ос.вывод.чистый ос.вывод
fi
RESULT=0
# снимок можно сохранить для просмотра:  SNIMOK=/путь/снимок.ppm ./проверить.sh
[ -n "$SNIMOK" ] && cp экран.ppm "$SNIMOK" 2>/dev/null
if cmp -s ос.вывод "$EXPECT"; then
    echo "ПРОЙДЕНО: $TITLE, вывод"
else
    echo "НЕ ПРОЙДЕНО: $TITLE, вывод"
    echo "--- получено:"; cat ос.вывод 2>/dev/null || true
    echo "--- ожидалось:"; cat "$EXPECT"
    RESULT=1
fi
# в снимке сравниваем всё, кроме верхней панели (строки 0–24 px): часы на панели меняются от запуска к запуску
SUM=$(python3 -c "
import hashlib,sys
d=open('экран.ppm','rb').read()
i=0
for _ in range(3):
    i=d.index(b'\\n',i)+1
w,h=[int(x) for x in d.split(b'\\n')[1].split()]
m=2 if w>=1900 and h>=1000 else 1
print(hashlib.md5(d[i+24*m*w*3:i+h*w*3]).hexdigest())" 2>/dev/null)
if [ "$SUM" = "$(cat "$EXPECT_SCREEN")" ]; then
    echo "ПРОЙДЕНО: $TITLE, снимок экрана"
else
    echo "НЕ ПРОЙДЕНО: $TITLE, снимок экрана ($SUM)"
    RESULT=1
fi
exit $RESULT

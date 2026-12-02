#!/bin/bash
# Проверка русского отладчика: сеанс в gdb (и в lldb, если есть) на маленькой программе.
# Запуск из корня репозитория после cargo build --release.
set -u
BIN="$(pwd)/target/release"
TMP="$(mktemp -d)"
cd "$TMP" || exit 1
cat > отладка.код <<'EOF'
функция удвоить(целое х): целое
    целое итог = х * 2
    вернуть итог
конец

функция главная()
    целое а = удвоить(21)
    вывести "%а%"
конец
EOF
export PATH="$BIN:$PATH"
FAILED=0
for ENGINE in gdb lldb; do
    if ! command -v "$ENGINE" >/dev/null 2>&1 && ! command -v "${ENGINE}-18" >/dev/null 2>&1; then
        echo "пропуск: нет $ENGINE"
        continue
    fi
    OUT="$(printf 'остановка на 3\nзапуск\nпеременные\nзначение итог + 1\nгде\nприсвоить итог = 5\nзначение итог\nдальше\nвыход\n' | env "СФЕРА_ДВИЖОК=$ENGINE" "$BIN/отладчик" отладка.код 2>&1)"
    for NEED in "х = 21" "итог = 42" "43" "удвоить" "Программа завершилась"; do
        if ! printf '%s\n' "$OUT" | grep -q "$NEED"; then
            echo "ОШИБКА ($ENGINE): нет «$NEED»"
            FAILED=1
        fi
    done
    [ "$FAILED" = 0 ] && echo "ок: $ENGINE"
done
rm -rf "$TMP"
exit $FAILED

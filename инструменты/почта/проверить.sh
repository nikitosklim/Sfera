#!/bin/sh
# проверить.sh — проверки «Почты Сферы» без человека (Linux и macOS).
# Окно не нужно: SDL работает в режиме без экрана. Хранилище паролей подменяется имитацией,
# настоящая «Связка ключей» не затрагивается.
#
#   ./инструменты/почта/проверить.sh            — из корня репозитория
#
# Нужны SDL2 и SDL2_ttf (на Mac: brew install sdl2 sdl2_ttf) и собранный компилятор (./собрать.sh).
cd "$(dirname "$0")" || exit 1
if command -v запустить >/dev/null 2>&1; then
  RUNNER="запустить"
elif [ -x ../../target/release/запустить ]; then
  RUNNER="../../target/release/запустить"
else
  echo "Не найден компилятор «запустить». Сначала ./собрать.sh"; exit 1
fi
LIBS="--линковать SDL2 --линковать SDL2_ttf --линковать m --линковать ssl --линковать crypto"
WORK="$(mktemp -d)"
export SDL_VIDEODRIVER=dummy
export HOME="$WORK/home"
mkdir -p "$HOME"
export FAKE_STORE="$WORK/store.txt"
CHEAT="$(pwd)/имитация_связки"
bad=0
run_one() {
  echo "== $1"
  $RUNNER "$1" $LIBS || bad=$((bad + 1))
}
run_one проверка_правки.код
run_one проверка_книги.код
PATH="$CHEAT:$PATH" run_one проверка_связки.код
PATH="$CHEAT:$PATH" run_one проверка_клиента.код
run_one проверка_отображения.код
rm -rf "$WORK"
rm -f проверка_правки проверка_книги проверка_связки проверка_клиента проверка_отображения *.ll *.o
if [ "$bad" -eq 0 ]; then echo "Все проверки прошли."; else echo "Не прошли проверок: $bad"; exit 1; fi

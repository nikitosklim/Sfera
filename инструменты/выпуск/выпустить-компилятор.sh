#!/bin/bash
# выпустить-компилятор.sh — выпуск новой версии компилятора одной командой.
#
#   ./выпустить-компилятор.sh              следующая малая версия (0.4.4 → 0.4.5)
#   ./выпустить-компилятор.sh 0.5.0        указанная версия
#   ./выпустить-компилятор.sh --проверка   только показать, что будет выпущено
#
# Скрипт поднимает версию в Cargo.toml, делает коммит и метку compiler-vВЕРСИЯ и отправляет их на GitHub.
# Дальше всё делает GitHub Actions («Сборка компилятора»): собирает Linux, Windows, macOS (Apple Silicon и Intel),
# публикует релиз с описанием из коммитов. Панель Сферы сама увидит релиз и предложит обновиться.
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
cd "$ROOT"
DRYRUN=0; NEWTAG=""
for ARG in "$@"; do
  case "$ARG" in
    --проверка) DRYRUN=1 ;;
    -h|--help|--помощь) sed -n 2,10p "$0"; exit 0 ;;
    *) NEWTAG="$ARG" ;;
  esac
done

CURVER=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)".*/\1/')
if [ -z "$NEWTAG" ]; then
  NEWTAG="${CURVER%.*}.$(( ${CURVER##*.} + 1 ))"
fi
echo "$NEWTAG" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Версия должна быть вида 0.5.1, а не «$NEWTAG»"; exit 1; }
TAG="compiler-v$NEWTAG"
git rev-parse -q --verify "refs/tags/$TAG" >/dev/null && { echo "Метка $TAG уже есть."; exit 1; }

BRANCH=$(git rev-parse --abbrev-ref HEAD)
echo "Версия:  $CURVER → $NEWTAG"
echo "Метка:   $TAG (ветка $BRANCH)"
echo
bash инструменты/выпуск/заметки-релиза.sh "$TAG"
echo

if [ "$DRYRUN" = 1 ]; then echo "Проверка: ничего не изменено."; exit 0; fi
[ "$BRANCH" = "main" ] || { echo "Выпуск делается из ветки main, сейчас $BRANCH."; exit 1; }
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "Есть незафиксированные изменения: сначала сделайте коммит."; exit 1; }
git fetch -q origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || [ -z "$(git log HEAD..origin/main --oneline)" ] || { echo "На GitHub есть новые коммиты: выполните git pull --rebase."; exit 1; }

read -r -p "Выпустить $NEWTAG? [д/Н] " ANSWER
case "$ANSWER" in д|Д|y|Y) ;; *) echo "Отменено."; exit 1 ;; esac

perl -i -pe 'if (!$done && /^version = "/) { s/"[^"]*"/"'"$NEWTAG"'"/; $done = 1 }' Cargo.toml
[ "$(grep -m1 '^version' Cargo.toml)" = "version = \"$NEWTAG\"" ] || { echo "Не удалось поменять версию в Cargo.toml."; exit 1; }
cargo update -p sfera --offline >/dev/null 2>&1 || cargo metadata --format-version 1 >/dev/null
# Версия панелей хранится в трёх файлах отдельно от Cargo.toml: поднимаем вместе, чтобы
# имена установщиков и проверка обновлений на сайте совпадали с версией выпуска.
for PANELFILE in инструменты/панель-разработчика/панель.код инструменты/панель-разработчика/панель_unix.код инструменты/панель-разработчика/панель_windows.код; do
  perl -i -pe 'if (!$done && /вернуть "[0-9]+\.[0-9]+\.[0-9]+";/) { s/"[0-9]+\.[0-9]+\.[0-9]+"/"'"$NEWTAG"'"/; $done = 1 }' "$PANELFILE"
done
git add Cargo.toml Cargo.lock инструменты/панель-разработчика/панель.код инструменты/панель-разработчика/панель_unix.код инструменты/панель-разработчика/панель_windows.код
git commit -q -m "Версия $NEWTAG"
git tag -a "$TAG" -m "Компилятор $NEWTAG"
git push origin main "$TAG"
echo
echo "Готово. Сборка идёт здесь: https://github.com/nikitosklim/Sfera/actions"
echo "Через 20–40 минут релиз появится на https://github.com/nikitosklim/Sfera/releases, и панели предложат обновиться."

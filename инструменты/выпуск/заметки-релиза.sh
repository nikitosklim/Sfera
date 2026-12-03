#!/bin/bash
# заметки-релиза.sh — описание релиза компилятора из коммитов между двумя метками.
#   заметки-релиза.sh НОВАЯ_МЕТКА [ПРЕДЫДУЩАЯ_МЕТКА]
# Новая метка может быть ещё не создана (тогда берётся HEAD). Предыдущая по умолчанию — самая свежая
# метка compiler-v* до новой; если выпусков ещё не было, берутся последние 50 коммитов.
set -e
NEWTAG="$1"
[ -n "$NEWTAG" ] || { echo "Использование: заметки-релиза.sh НОВАЯ_МЕТКА [ПРЕДЫДУЩАЯ_МЕТКА]"; exit 1; }
OLDTAG="$2"
if git rev-parse -q --verify "refs/tags/$NEWTAG" >/dev/null; then ENDREF="$NEWTAG"; else ENDREF="HEAD"; fi
if [ -z "$OLDTAG" ]; then
  OLDTAG=$(git tag --list 'compiler-v*' --sort=-v:refname | grep -vx "$NEWTAG" | while read -r T; do
    if git merge-base --is-ancestor "$T" "$ENDREF" 2>/dev/null; then echo "$T"; break; fi
  done)
fi
if [ -n "$OLDTAG" ]; then RANGE="$OLDTAG..$ENDREF"; else RANGE="-50 $ENDREF"; fi

NEWVER="${NEWTAG#compiler-v}"
OLDVER="${OLDTAG#compiler-v}"
if [ -n "$OLDTAG" ]; then echo "## Обновление с $OLDVER на $NEWVER"; else echo "## Версия $NEWVER"; fi
echo

# Служебные коммиты (версия, слияния, черновики) в описание не попадают.
SUBJECTS=$(git log --no-merges --pretty='%s' $RANGE | grep -viE '^(версия |merge|wip|fixup|squash)' || true)
if [ -z "$SUBJECTS" ]; then echo "Изменений в коде компилятора нет."; exit 0; fi

PRINTGROUP() { # заголовок, регулярное выражение
  LINES=$(echo "$SUBJECTS" | grep -E "$2" || true)
  [ -n "$LINES" ] && { echo "### $1"; echo "$LINES" | sed 's/^/- /'; echo; }
  return 0
}
PRINTGROUP "Новое" '^(Добавлен|Новый|Новая|Новое|Команда)'
PRINTGROUP "Исправлено" '^(Исправлен|Починен|Устранен)'
OTHER=$(echo "$SUBJECTS" | grep -vE '^(Добавлен|Новый|Новая|Новое|Команда|Исправлен|Починен|Устранен)' || true)
[ -n "$OTHER" ] && { echo "### Прочее"; echo "$OTHER" | sed 's/^/- /'; echo; }
echo "Всего коммитов: $(echo "$SUBJECTS" | wc -l | tr -d ' ')"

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
# Коммиты, которые меняют только файлы сайта (папка «сайт/»), тоже не
# попадают: это описание компилятора, а не журнал изменений сайта —
# реклама, подтверждения домена и вёрстка страниц к нему не относятся.
ONLY_SITE() { # хеш коммита
  local FILES
  FILES=$(git -c core.quotepath=false diff-tree --no-commit-id --name-only -r "$1" 2>/dev/null) || return 1
  [ -n "$FILES" ] || return 1
  ! printf '%s\n' "$FILES" | grep -qv '^сайт/'
}

SUBJECTS=""
while IFS=$'\t' read -r HASH SUBJ; do
  [ -n "$HASH" ] || continue
  echo "$SUBJ" | grep -qiE '^(версия |merge|wip|fixup|squash)' && continue
  ONLY_SITE "$HASH" && continue
  SUBJECTS="${SUBJECTS}${SUBJ}"$'\n'
done < <(git log --no-merges --pretty='%H%x09%s' $RANGE)
SUBJECTS="${SUBJECTS%$'\n'}"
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

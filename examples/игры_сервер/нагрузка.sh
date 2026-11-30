#!/bin/sh
# Нагрузочная проверка параллельного сервера: много игроков одновременно регистрируются,
# ставят рекорды и получают достижения; потом проверяем, что ничего не потерялось.
# Запуск: sh examples/игры_сервер/нагрузка.sh [число_игроков]
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
RUN="$HERE/../../target/release/запустить"
COUNT=${1:-60}
WORK=$(mktemp -d)
cd "$WORK" || exit 1
cp "$HERE/игровой_сервер_параллельный.код" .
"$RUN" игровой_сервер_параллельный.код --только-собрать >/dev/null 2>&1 || { echo "сборка не удалась"; exit 1; }
./игровой_сервер_параллельный 9200 >сервер.лог 2>&1 &
PID=$!
sleep 1
URL=http://127.0.0.1:9200
export URL
one() {
  N=$1
  R=$(curl -s -m 30 -X POST "$URL/игра/регистрация" -d "имя=игрок$N&пароль=пароль$N")
  TOK=$(echo "$R" | sed 's/.*"токен":"\([A-Za-z0-9]*\)".*/\1/')
  curl -s -m 30 -X POST "$URL/игра/рекорд" -d "токен=$TOK&таблица=нагрузка&очки=$((N * 10))" >/dev/null
  curl -s -m 30 -X POST "$URL/игра/достижение" -d "токен=$TOK&название=первое" >/dev/null
  curl -s -m 30 -X POST "$URL/игра/сохранить" --data-urlencode "токен=$TOK" -d "слот=с1" --data-urlencode "данные=игрок $N" >/dev/null
}
export -f one 2>/dev/null || true
START=$(date +%s)
i=1
while [ "$i" -le "$COUNT" ]; do
  one "$i" &
  i=$((i + 1))
done
wait $(jobs -p | grep -v "^$PID$") 2>/dev/null
END=$(date +%s)
FAIL=0
R=$(curl -s -m 30 "$URL/игра/лидеры?таблица=нагрузка&сколько=100")
GOT=$(echo "$R" | grep -o '"имя"' | wc -l | tr -d ' ')
WANT=$COUNT
[ "$WANT" -gt 100 ] && WANT=100
echo "игроков в таблице рекордов: $GOT (ожидаем $WANT, сервер отдаёт не больше 100) за $((END - START)) с"
[ "$GOT" = "$WANT" ] || FAIL=1
TOP=$(echo "$R" | sed 's/^[^[]*\[{"имя":"\([^"]*\)","очки":\([0-9]*\)}.*/\1 \2/')
echo "первый в таблице: $TOP (ожидаем игрок$COUNT $((COUNT * 10)))"
[ "$TOP" = "игрок$COUNT $((COUNT * 10))" ] || FAIL=1
R=$(curl -s -m 30 -X POST "$URL/игра/вход" -d "имя=игрок7&пароль=пароль7")
echo "$R" | grep -q '"успешно":true' && echo "вход после нагрузки: ok" || { echo "вход после нагрузки: FAIL $R"; FAIL=1; }
kill $PID 2>/dev/null
cd / && rm -rf "$WORK"
if [ "$FAIL" = 0 ]; then echo "нагрузочная проверка пройдена"; else echo "есть ошибки"; exit 1; fi

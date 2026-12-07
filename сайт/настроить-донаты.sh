#!/bin/bash
# настроить-донаты.sh — один раз подключает список поддержавших к DonationAlerts так, что токен потом
# обновляется сам. Запускать НА СЕРВЕРЕ от root из папки сайта:
#   cd /opt/sfera/сайт && bash настроить-донаты.sh
#
# Что нужно заранее:
#   1. Приложение на donationalerts.com/application/clients (ID, секретный ключ и адрес перенаправления).
#   2. Одноразовый код авторизации. Он живёт считанные минуты, поэтому получайте его последним, когда скрипт уже
#      ждёт ввода кода. Откройте в браузере (подставьте ID и закодированный адрес перенаправления):
#        https://www.donationalerts.com/oauth/authorize?client_id=ID&redirect_uri=АДРЕС&response_type=code&scope=oauth-donation-index
#      Нажмите «Разрешить»: в адресной строке после перенаправления будет «?code=…» — это и есть код.
# Скрипт сразу меняет код на токены (сайт потом продлевает их сам). Секреты вводятся без показа на экране
# и сохраняются только в файлах данных/ (права 600).
set -e
cd "$(dirname "$0")"
mkdir -p данные
echo "Подключение DonationAlerts к сайту."
read -r -p "ID приложения: " DAID
read -r -s -p "Секретный ключ приложения (не показывается): " DASECRET; echo
read -r -p "Адрес перенаправления (как в приложении, например http://localhost): " DAURI
[ -n "$DAID" ] && [ -n "$DASECRET" ] && [ -n "$DAURI" ] || { echo "Заполните ID, секретный ключ и адрес."; exit 1; }
echo "Теперь откройте ссылку авторизации в браузере, нажмите «Разрешить», скопируйте значение после code= и сразу вставьте сюда."
read -r -s -p "Одноразовый код (не показывается): " DACODE; echo
DACODE=$(printf '%s' "$DACODE" | tr -d '\r\n ')
[ -n "$DACODE" ] || { echo "Код пустой."; exit 1; }
umask 077
DATMP=$(mktemp -d)
trap 'rm -rf "$DATMP"' EXIT
printf 'data-urlencode = "grant_type=authorization_code"\ndata-urlencode = "scope=oauth-donation-index"\ndata-urlencode = "client_id=%s"\ndata-urlencode = "client_secret=%s"\ndata-urlencode = "code=%s"\ndata-urlencode = "redirect_uri=%s"\n' "$DAID" "$DASECRET" "$DACODE" "$DAURI" > "$DATMP/запрос.cfg"
curl -sS -m 20 -X POST -K "$DATMP/запрос.cfg" -o "$DATMP/ответ.json" https://www.donationalerts.com/oauth/token || { echo "Не удалось связаться с DonationAlerts."; exit 1; }
DAACCESS=$(grep -o '"access_token": *"[^"]*"' "$DATMP/ответ.json" | head -1 | sed 's/^"access_token": *"//; s/"$//; s#\\/#/#g')
DAREFRESH=$(grep -o '"refresh_token": *"[^"]*"' "$DATMP/ответ.json" | head -1 | sed 's/^"refresh_token": *"//; s/"$//; s#\\/#/#g')
if [ -z "$DAACCESS" ] || [ -z "$DAREFRESH" ]; then
  if grep -q 'access_token' "$DATMP/ответ.json"; then
    echo "DonationAlerts вернул токены, но скрипт не смог их разобрать (ответ не показываю: в нём секреты)."
  else
    echo "DonationAlerts отказал (в ответе нет секретов, его можно показывать):"
    cat "$DATMP/ответ.json"; echo
  fi
  exit 1
fi
printf '%s\n%s\n%s\n' "$DAID" "$DASECRET" "$DAURI" > данные/donationalerts-app.txt
printf '%s' "$DAACCESS" > данные/donationalerts-token.txt
printf '%s' "$DAREFRESH" > данные/donationalerts-refresh.txt
rm -f данные/donationalerts-code.txt данные/донатеры.время
chown sfera:sfera данные/donationalerts-app.txt данные/donationalerts-token.txt данные/donationalerts-refresh.txt 2>/dev/null || true
chmod 600 данные/donationalerts-app.txt данные/donationalerts-token.txt данные/donationalerts-refresh.txt
echo "Готово: токены получены и сохранены, дальше сайт продлевает их сам."
echo "Откройте на сайте страницу «Поддержать», подождите минуту и обновите её."

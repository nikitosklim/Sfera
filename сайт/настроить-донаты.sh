#!/bin/bash
# настроить-донаты.sh — один раз подключает список поддержавших к DonationAlerts так, что токен потом
# обновляется сам. Запускать НА СЕРВЕРЕ от root из папки сайта:
#   cd /opt/sfera/сайт && bash настроить-донаты.sh
#
# Что нужно заранее:
#   1. Приложение на donationalerts.com/application/clients (ID, секретный ключ и адрес перенаправления).
#   2. Одноразовый код авторизации. Откройте в браузере (подставьте ID и закодированный адрес перенаправления):
#        https://www.donationalerts.com/oauth/authorize?client_id=ID&redirect_uri=АДРЕС&response_type=code&scope=oauth-donation-index
#      Нажмите «Разрешить»: в адресной строке после перенаправления будет «?code=…» — это и есть код.
#      Он живёт недолго, поэтому запускайте этот скрипт сразу.
# Секреты вводятся без показа на экране и сохраняются только в файлах данных/ (права 600).
set -e
cd "$(dirname "$0")"
mkdir -p данные
echo "Подключение DonationAlerts к сайту."
read -r -p "ID приложения: " DAID
read -r -s -p "Секретный ключ приложения (не показывается): " DASECRET; echo
read -r -p "Адрес перенаправления (как в приложении, например http://localhost): " DAURI
read -r -s -p "Одноразовый код авторизации (не показывается): " DACODE; echo
[ -n "$DAID" ] && [ -n "$DASECRET" ] && [ -n "$DAURI" ] && [ -n "$DACODE" ] || { echo "Заполните все четыре поля."; exit 1; }
umask 077
printf '%s\n%s\n%s\n' "$DAID" "$DASECRET" "$DAURI" > данные/donationalerts-app.txt
printf '%s' "$DACODE" > данные/donationalerts-code.txt
rm -f данные/донатеры.время
unset DAID DASECRET DAURI DACODE
chown sfera:sfera данные/donationalerts-app.txt данные/donationalerts-code.txt 2>/dev/null || true
chmod 600 данные/donationalerts-app.txt данные/donationalerts-code.txt
echo "Готово. Откройте на сайте страницу «Поддержать», подождите минуту и обновите её."
echo "Результат обмена кода на токены: cat данные/donationalerts-статус.txt"

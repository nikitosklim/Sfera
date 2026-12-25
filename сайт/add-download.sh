#!/bin/sh
# Копирует файл в загрузки/ и добавляет строку (с SHA-256) в загрузки/list.txt.
# Использование: ./add-download.sh путь/к/файлу "Название" "Описание"
set -e
[ -f "$1" ] || { echo "Файл не найден: $1"; exit 1; }
src=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
cd "$(dirname "$0")"
name=$(basename "$src")
case "$name" in *[!A-Za-z0-9._-]*) echo "Имя файла только латиницей, цифры . _ -"; exit 1;; esac
cp "$src" "загрузки/$name"
sum=$(sha256sum "загрузки/$name" 2>/dev/null || shasum -a 256 "загрузки/$name")
sum=${sum%% *}
echo "$name | ${2:-$name} | ${3:-} | $sum" >> загрузки/list.txt
echo "Добавлено: $name ($sum)"

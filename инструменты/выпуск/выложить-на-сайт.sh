#!/bin/bash
# выложить-на-сайт.sh — скачивает готовые артефакты «Сборки релиза» с GitHub
# и загружает панели Сферы на сайт (через /upload API).
# Публичный релиз GitHub для панелей не нужен: скрипт берёт artifacts удачного
# запуска workflow «Сборка релиза». Публичные релизы GitHub — только компиляторы.
#
#   ./инструменты/выпуск/выложить-на-сайт.sh                 последний удачный запуск «Сборки релиза»
#   ./инструменты/выпуск/выложить-на-сайт.sh 43              конкретный номер запуска
#   ./инструменты/выпуск/выложить-на-сайт.sh --заменить      перезалить файлы, если такие уже есть
#   ./инструменты/выпуск/выложить-на-сайт.sh --проверка      только скачать и разложить, не загружать
#
# Нужны: gh (вход выполнен: gh auth login), curl, python3 (для кодирования заголовков)
# и токен сайта в ~/.sfera-token (или задайте SFERA_TOKEN_FILE=путь).
# Адрес сайта — переменная SFERA_SITE (по умолчанию https://языксфера.рф в punycode).
#
# Скрипт ничего не меняет в репозитории: всё скачивается во временную папку и удаляется.

set -e

ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SITE=${SFERA_SITE:-https://xn--80ajfm5aev7c8a.xn--p1ai}
TOKEN_FILE=${SFERA_TOKEN_FILE:-$HOME/.sfera-token}
REPLACE=0
DRY=0
RUN=""

for ARG in "$@"; do
    case "$ARG" in
        --заменить) REPLACE=1 ;;
        --проверка) DRY=1 ;;
        -h|--помощь|--help) sed -n '2,15p' "$0"; exit 0 ;;
        --*) echo "Неизвестный ключ: $ARG"; exit 1 ;;
        *) RUN="$ARG" ;;
    esac
done

# --- Проверки окружения ---
command -v gh >/dev/null 2>&1 || { echo "Нет программы gh (GitHub CLI). Установите: brew install gh"; exit 1; }
command -v curl >/dev/null 2>&1 || { echo "Нет программы curl"; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "Нет программы python3"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "Вход в GitHub не выполнен: gh auth login"; exit 1; }

sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1" | awk '{print $1}'
    else
        shasum -a 256 "$1" | awk '{print $1}'
    fi
}

encode() {
    python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$1"
}

# --- Находим запуск ---
if [ -z "$RUN" ]; then
    RUN=$(gh run list --workflow release.yml --status success --limit 1 --json databaseId --jq '.[0].databaseId')
else
    # Можно указать номер запуска (43) или его внутренний id: приводим к id.
    ID=$(gh run view "$RUN" --json databaseId --jq '.databaseId' 2>/dev/null || true)
    if [ -z "$ID" ]; then
        ID=$(gh run list --workflow release.yml --limit 200 --json databaseId,number \
            --jq ".[] | select(.number == $RUN) | .databaseId" | head -n 1)
    fi
    RUN="$ID"
fi
[ -n "$RUN" ] || { echo "Не найден удачный запуск «Сборки релиза» на GitHub."; exit 1; }
echo "Запуск «Сборки релиза»: $RUN"

# --- Токен сайта ---
if [ "$DRY" = "0" ]; then
    [ -f "$TOKEN_FILE" ] || { echo "Нет файла токена: $TOKEN_FILE"; exit 1; }
    TOKEN=$(tr -d '\r\n' < "$TOKEN_FILE")
    [ -n "$TOKEN" ] || { echo "Файл токена пуст: $TOKEN_FILE"; exit 1; }
    CODE=$(curl -sS -o /dev/null -w '%{http_code}' -H "Authorization: Bearer $TOKEN" "$SITE/upload-check")
    if [ "$CODE" != "200" ]; then
        echo "Сайт не принял токен (ответ $CODE). Проверьте токен в $TOKEN_FILE."
        exit 1
    fi
    echo "Токен сайта принят."
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/sfera-выкладка.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
RAW="$WORK/скачано"
OUT="$WORK/выгрузка"
mkdir -p "$RAW" "$OUT"

# --- Скачиваем только нужные артефакты (без запасных образов macOS) ---
for A in sfera-panel-linux sfera-panel-windows sfera-panel-macos-arm64 sfera-panel-macos-intel sfera-panel-android; do
    echo "Скачиваю артефакт ${A}…"
    if ! gh run download "$RUN" -n "$A" -D "$RAW"; then
        echo "ВНИМАНИЕ: артефакт ${A} не скачан — эта платформа, видимо, не собралась. Продолжаю с остальными."
    fi
done

# --- Версия из имени установщика ---
VERSION=$(ls "$RAW"/Sfera-Setup-Linux-*.deb 2>/dev/null | head -n 1 | sed -E 's#.*/Sfera-Setup-Linux-(.*)\.deb#\1#')
if [ -z "$VERSION" ]; then
    VERSION=$(ls "$RAW"/Sfera-Setup-Linux-*.rpm 2>/dev/null | head -n 1 | sed -E 's#.*/Sfera-Setup-Linux-(.*)\.rpm#\1#')
fi
if [ -z "$VERSION" ]; then
    VERSION=$(grep -m1 '^version' "$ROOT/Cargo.toml" | sed 's/.*"\(.*\)".*/\1/')
fi
[ -n "$VERSION" ] || { echo "Не удалось определить версию сборки."; exit 1; }
echo "Версия: $VERSION"

stage() {
    local src="$1" dst="$2"
    if [ ! -f "$src" ]; then
        echo "  Не найден файл из артефакта: $src — пропускаю."
        return 0
    fi
    cp "$src" "$OUT/$dst"
}

# --- Даём файлам имена, по которым сайт определяет систему и версию ---
stage "$RAW/Sfera-Panel-Linux.tar.xz"           "Sfera-Panel-Linux-$VERSION.tar.xz"
stage "$RAW/Sfera-Setup-Linux-$VERSION.deb"     "Sfera-Setup-Linux-$VERSION.deb"
stage "$RAW/Sfera-Setup-Linux-$VERSION.rpm"     "Sfera-Setup-Linux-$VERSION.rpm"
stage "$RAW/Sfera-Panel-Windows.zip"            "Sfera-Panel-Windows-$VERSION.zip"
stage "$RAW/Sfera-Setup-Windows-$VERSION.exe"   "Sfera-Setup-Windows-$VERSION.exe"
stage "$RAW/Sfera-Panel-macOS.zip"              "Sfera-Panel-macOS-ARM-$VERSION.zip"
stage "$RAW/Sfera-Setup-macOS-ARM-$VERSION.dmg" "Sfera-Setup-macOS-ARM-$VERSION.dmg"
stage "$RAW/Sfera-Panel-macOS-Intel.zip"        "Sfera-Panel-macOS-Intel-$VERSION.zip"
stage "$RAW/Sfera-Setup-macOS-Intel-$VERSION.dmg" "Sfera-Setup-macOS-Intel-$VERSION.dmg"
stage "$RAW/Sfera-Panel-Android.apk"            "Sfera-$VERSION.apk"
stage "$RAW/Sfera-App-Template.apk"             "Sfera-App-Template-$VERSION.apk"

# --- Название и описание для страницы загрузок ---
title_description() {
    case "$1" in
        Sfera-Panel-Linux-*.tar.xz)
            TITLE="Сфера для Linux: архив"
            DESC="Универсальный архив для Linux. Debian/Ubuntu: sudo apt install clang libsdl2-dev libsdl2-ttf-dev. ALT Linux p11: sudo apt-get install clang libSDL2-devel libSDL2_ttf-devel libffi8 libzstd libtinfo6 zlib. Затем запустите ./Sfera-Panel.sh." ;;
        Sfera-Setup-Linux-*.deb)
            TITLE="Сфера для Linux: пакет .deb"
            DESC="Пакет для Ubuntu 22.04+, Debian 12+, Astra Linux 1.8 и производных. Установка: sudo apt install ./$1. Зависимости подтянутся сами, пункт «Панель Сферы» появится в меню приложений." ;;
        Sfera-Setup-Linux-*.rpm)
            TITLE="Сфера для Linux: пакет .rpm (ALT Linux p11)"
            DESC="Пакет для ALT Linux p11. Установка: sudo apt-get install ./$1 (или sudo rpm -Uvh $1). Зависимости подтянутся из репозитория ALT, пункт «Панель Сферы» появится в меню приложений." ;;
        Sfera-Panel-macOS-ARM-*.zip)
            TITLE="Сфера для macOS: архив (Apple Silicon)"
            DESC="Приложение в архиве для Mac с чипами M1 и новее. Распакуйте и перенесите в «Программы». Из этого архива панель обновляет сама себя." ;;
        Sfera-Setup-macOS-ARM-*.dmg)
            TITLE="Сфера для macOS: Apple Silicon"
            DESC="Образ диска для Mac с чипами M1 и новее. Откройте и перетащите «Панель Сферы» в «Программы». При первом запуске нажмите правой кнопкой → «Открыть»." ;;
        Sfera-Panel-macOS-Intel-*.zip)
            TITLE="Сфера для macOS: архив (Intel)"
            DESC="Приложение в архиве для Mac с процессором Intel. Распакуйте и перенесите в «Программы». Из этого архива панель обновляет сама себя." ;;
        Sfera-Setup-macOS-Intel-*.dmg)
            TITLE="Сфера для macOS: Intel"
            DESC="Образ диска для Mac с процессором Intel. Откройте и перетащите «Панель Сферы» в «Программы». При первом запуске нажмите правой кнопкой → «Открыть»." ;;
        Sfera-Panel-Windows-*.zip)
            TITLE="Сфера для Windows: архив"
            DESC="Портативная версия без установщика: распакуйте в любую папку и запустите Sfera-Panel.exe. Из этого архива панель обновляет сама себя." ;;
        Sfera-Setup-Windows-*.exe)
            TITLE="Сфера для Windows: установщик"
            DESC="Программа установки панели Сферы для Windows 10 и 11 (64-бит). Создаёт ярлыки и запись в «Приложениях», права администратора не нужны. После установки откройте «Панель Сферы» и нажмите «Установить Сферу»." ;;
        Sfera-App-Template-*.apk)
            TITLE="Сфера для Android: шаблон приложений"
            DESC="Заготовка для команды «сфера собрать-android»: в неё подставляется ваша программа, получается своё приложение для телефона. Положите файл в ~/.sfera/android/ под именем Sfera-App-Template.apk." ;;
        Sfera-*.apk)
            TITLE="Сфера для Android"
            DESC="Редактор, запуск программ прямо на телефоне, документация и уроки без интернета. Разрешите установку из браузера или файлового менеджера; обновления ставятся поверх." ;;
        *)
            TITLE="$1"
            DESC="" ;;
    esac
}

upload() {
    local name="$1" title="$2" desc="$3"
    local path="$OUT/$name"
    local sum enc_title enc_desc code resp
    sum=$(sha256 "$path")
    enc_title=$(encode "$title")
    enc_desc=$(encode "$desc")

    if [ "$DRY" = "1" ]; then
        printf '  [проверка] %-38s %6s  %s\n' "$name" "$(du -h "$path" | cut -f1)" "$sum"
        return 0
    fi

    if [ "$REPLACE" = "1" ]; then
        code=$(curl -sS -o /dev/null -w '%{http_code}' -X DELETE -H "Authorization: Bearer $TOKEN" "$SITE/upload/$name" || true)
        if [ "$code" = "404" ]; then
            :   # файла ещё не было — идём на загрузку
        fi
    fi

    resp="$WORK/ответ.json"
    echo "Загружаю $name ($(du -h "$path" | cut -f1))…"
    code=$(curl -sS --max-time 1800 -o "$resp" -w '%{http_code}' -X PUT \
        -H "Authorization: Bearer $TOKEN" \
        -H "X-Title: $enc_title" \
        -H "X-Description: $enc_desc" \
        -H "X-Sha256: $sum" \
        -H "Expect:" \
        --data-binary "@$path" \
        "$SITE/upload/$name")
    case "$code" in
        201) echo "  Готово: $(cat "$resp")" ;;
        409) echo "  Такой файл уже есть на сайте — пропускаю (перезалить: --заменить)." ;;
        *)   echo "  ОШИБКА (ответ $code): $(cat "$resp")"; return 1 ;;
    esac
    rm -f "$resp"
    return 0
}

# --- Загрузка ---
for f in "$OUT"/*; do
    name=$(basename "$f")
    title_description "$name"
    upload "$name" "$TITLE" "$DESC" || { echo "Загрузка остановлена на файле $name."; exit 1; }
done

if [ "$DRY" = "1" ]; then
    echo "Проверка закончена, ничего не загружено."
else
    echo "Готово. Страница загрузок: https://языксфера.рф/загрузки"
fi

#!/bin/bash
# собрать-релиз-macos.sh — собирает «Панель Сферы.app» и архив
# Sfera-Panel-macOS.zip: панель разработчика + компилятор + стандартная
# библиотека. Запускать из корня репозитория на Mac:
#   ./собрать-релиз-macos.sh
#
# Нужны (один раз):  brew install llvm@18 sdl2 sdl2_ttf   и   Rust (rustup).
# Сборка идёт под архитектуру вашего Mac (Intel или Apple Silicon).
#
# Приложение не нотаризовано (для этого нужен платный аккаунт Apple). Если macOS
# пишет «повреждено», один раз выполните:
#   xattr -dr com.apple.quarantine "/Applications/Панель Сферы.app"
# Ещё надёжнее скачать архив через curl (он не ставит карантин), а не через Safari.
# Копировать приложение нужно именно в /Applications: оттуда панель берёт
# компилятор при нажатии «Установить Сферу».

set -e
# Минимальная версия macOS: без этого бинарники берут версию раннера (macOS 15), и на более
# старых системах значок приложения перечёркнут.
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-11.0}"
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)".*/\1/')

brew list llvm@18 >/dev/null 2>&1 || { echo "Не хватает пакета: brew install llvm@18"; exit 1; }
export LLVM_SYS_180_PREFIX=$(brew --prefix llvm@18)

# SDL2 и SDL2_ttf. На Apple Silicon их ставит Homebrew: brew install sdl2 sdl2_ttf.
# На Intel macOS Homebrew больше не даёт готовых сборок (macOS 15 Intel официально
# не поддерживается с сентября 2026) и собирает SDL2 из исходников вместе с cmake и
# Python по часу — поэтому сборочный конвейер кладёт официальные SDL2/SDL2_ttf из
# libsdl.org в /usr/local/lib. Проверяем, что компоновщик видит обе библиотеки.
LIBDIR="$(brew --prefix)/lib"
SDL_MISSING=0
for LIB in libSDL2.dylib libSDL2_ttf.dylib; do
    if [ ! -e "$LIBDIR/$LIB" ] && [ ! -e "/usr/local/lib/$LIB" ]; then SDL_MISSING=1; fi
done
if [ "$SDL_MISSING" = "1" ]; then
    echo "Не найден SDL2. На Apple Silicon: brew install sdl2 sdl2_ttf. На Intel положите libSDL2-2.0.0.dylib и libSDL2_ttf-2.0.0.dylib в /usr/local/lib (в сборке это делает шаг «SDL2 и SDL2_ttf из официальных сборок libsdl.org») и создайте на них ссылки libSDL2.dylib и libSDL2_ttf.dylib."
    exit 1
fi

PANEL_VERSION=$(grep -A1 'функция текущая_версия' инструменты/панель-разработчика/панель_unix.код | grep -o '"[^"]*"' | head -1 | tr -d '"')
[ -n "$PANEL_VERSION" ] || PANEL_VERSION="$VERSION"

echo "1/5  Собираю компилятор..."
cargo build --release

echo "2/5  Собираю панель разработчика..."
(cd инструменты/панель-разработчика && "$ROOT/target/release/запустить" панель_unix.код --только-собрать --линковать SDL2 --линковать SDL2_ttf --линковать m)

echo "3/5  Собираю приложение..."
OUT="$ROOT/релиз"
APP="$OUT/Панель Сферы.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/bin" "$APP/Contents/Resources/lib/sfera"
cp инструменты/панель-разработчика/панель_unix "$APP/Contents/MacOS/Sfera-Panel"
for NAME in запустить сфера_lsp сфера_пакеты отладчик сфера; do cp "target/release/$NAME" "$APP/Contents/Resources/bin/$NAME"; done
cp examples/привет.код "$APP/Contents/Resources/bin/привет.код"
cp README.md "$APP/Contents/Resources/README.md"
cp инструменты/иконки/Sfera.icns "$APP/Contents/Resources/Sfera.icns"
cp -r стандартная_библиотека "$APP/Contents/Resources/lib/sfera/стандартная_библиотека"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Панель Сферы</string>
  <key>CFBundleDisplayName</key><string>Панель Сферы</string>
  <key>CFBundleIdentifier</key><string>ru.sfera.panel</string>
  <key>CFBundleExecutable</key><string>Sfera-Panel</string>
  <key>CFBundleIconFile</key><string>Sfera</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>11.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
chmod +x "$APP/Contents/MacOS/Sfera-Panel" "$APP"/Contents/Resources/bin/запустить "$APP"/Contents/Resources/bin/сфера_lsp "$APP"/Contents/Resources/bin/сфера_пакеты "$APP"/Contents/Resources/bin/отладчик "$APP"/Contents/Resources/bin/сфера

# Подпись «ad hoc» нужна только Apple Silicon: без неё arm64-приложение не запускается
# совсем. На Intel не подписываем: с ad-hoc подписью macOS при скачивании через браузер
# (карантин) пишет «приложение повреждено», а без подписи показывает обычное
# «не удалось проверить разработчика» с возможностью «Всё равно открыть».
# Настоящая подпись Developer ID и нотаризация требуют платного аккаунта Apple.
if [ "$(uname -m)" = "arm64" ]; then
    codesign --force --deep -s - "$APP" || echo "Предупреждение: codesign не сработал"
fi

echo "4/5  Упаковываю архив..."
(cd "$OUT" && rm -f Sfera-Panel-macOS.zip && ditto -c -k --keepParent "Панель Сферы.app" Sfera-Panel-macOS.zip)
echo "Готово: $OUT/Sfera-Panel-macOS.zip"

# Установочный образ: открываешь .dmg и перетаскиваешь «Панель Сферы» в «Программы».
echo "5/5  Собираю установочный образ (.dmg)..."
case "$(uname -m)" in arm64) ARCH_LABEL=ARM ;; *) ARCH_LABEL=Intel ;; esac
DMG="$OUT/Sfera-Setup-macOS-$ARCH_LABEL-$PANEL_VERSION.dmg"
STAGE=$(mktemp -d)
ditto "$APP" "$STAGE/Панель Сферы.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -volname "Панель Сферы" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
rm -rf "$STAGE"
echo "Готово: $DMG ($(du -h "$DMG" | cut -f1))"

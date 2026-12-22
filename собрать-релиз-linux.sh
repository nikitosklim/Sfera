#!/bin/bash
# собрать-релиз-linux.sh — собирает архив Sfera-Panel-Linux.tar.xz: панель
# разработчика + компилятор + стандартная библиотека. Запускать из корня
# репозитория на Linux (нужны Rust, LLVM 18, libsdl2-dev, libsdl2-ttf-dev,
# dpkg-dev и rpm для сборки .deb и .rpm):
#   LLVM_SYS_180_PREFIX=/usr/lib/llvm-18 ./собрать-релиз-linux.sh
#
# Архив собирается под системную glibc. Собирайте на Ubuntu 22.04 (glibc 2.35):
# тогда он запускается на Ubuntu 22.04+, Debian 12+, Astra Linux 1.8+ и других
# системах с glibc не новее 2.35. Сборка на Ubuntu 24.04 требует glibc 2.38/2.39.

set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)".*/\1/')

PANEL_VERSION=$(grep -A1 'функция текущая_версия' инструменты/панель-разработчика/панель_unix.код | grep -o '"[^"]*"' | head -1 | tr -d '"')
[ -n "$PANEL_VERSION" ] || PANEL_VERSION="$VERSION"

echo "1/6  Собираю компилятор..."
cargo build --release

echo "2/6  Собираю панель разработчика..."
(cd инструменты/панель-разработчика && "$ROOT/target/release/запустить" панель_unix.код --только-собрать --линковать SDL2 --линковать SDL2_ttf --линковать m)

echo "3/6  Раскладываю файлы..."
OUT="$ROOT/релиз"
DIR="$OUT/Sfera-Panel-Linux"
rm -rf "$DIR"
mkdir -p "$DIR/bin" "$DIR/lib/sfera"
cp инструменты/панель-разработчика/панель_unix "$DIR/Sfera-Panel"
for NAME in запустить сфера_lsp сфера_пакеты отладчик сфера; do cp "target/release/$NAME" "$DIR/bin/$NAME"; done
cp examples/привет.код "$DIR/bin/привет.код"
cp README.md "$DIR/README.md"
cp инструменты/иконки/окно.bmp "$DIR/Sfera-Panel.bmp"
mkdir -p "$DIR/icons"
cp инструменты/иконки/linux/*.png "$DIR/icons/"
cp -r стандартная_библиотека "$DIR/lib/sfera/стандартная_библиотека"
cat > "$DIR/Sfera-Panel.sh" <<'LAUNCH'
#!/bin/sh
cd "$(dirname "$0")" && exec ./Sfera-Panel
LAUNCH
chmod +x "$DIR/Sfera-Panel" "$DIR/Sfera-Panel.sh" "$DIR"/bin/запустить "$DIR"/bin/сфера_lsp "$DIR"/bin/сфера_пакеты "$DIR"/bin/отладчик "$DIR"/bin/сфера
# Ярлык для меню приложений (с иконкой): ./Установить-ярлык.sh
cat > "$DIR/Установить-ярлык.sh" <<'DESKTOP'
#!/bin/sh
# Добавляет «Панель Сферы» в меню приложений текущего пользователя.
D=$(cd "$(dirname "$0")" && pwd)
for N in 16 24 32 48 64 128 256 512; do
    mkdir -p "$HOME/.local/share/icons/hicolor/${N}x${N}/apps"
    cp "$D/icons/${N}x${N}.png" "$HOME/.local/share/icons/hicolor/${N}x${N}/apps/sfera-panel.png"
done
mkdir -p "$HOME/.local/share/applications"
cat > "$HOME/.local/share/applications/sfera-panel.desktop" <<ENTRY
[Desktop Entry]
Type=Application
Name=Панель Сферы
Comment=Установка и обновление языка Сфера
Exec=$D/Sfera-Panel.sh
Path=$D
Icon=sfera-panel
Terminal=false
Categories=Development;
ENTRY
command -v update-desktop-database >/dev/null && update-desktop-database "$HOME/.local/share/applications" 2>/dev/null
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q "$HOME/.local/share/icons/hicolor" 2>/dev/null
echo "Готово: «Панель Сферы» появилась в меню приложений."
DESKTOP
chmod +x "$DIR/Установить-ярлык.sh"
cat > "$DIR/ЧИТАЙ_МЕНЯ.txt" <<README
Сфера $VERSION — панель разработчика для Linux

1. Установите зависимости (Ubuntu 22.04+, Debian 12+, Astra Linux 1.8+):
     sudo apt install clang libsdl2-2.0-0 libsdl2-ttf-2.0-0 libffi8 libzstd1 libtinfo6 zenity
   ALT Linux p11:
     sudo apt-get install libSDL2-devel libSDL2_ttf-devel clang libffi8 libzstd libtinfo6 zlib
2. Запустите панель:   ./Sfera-Panel.sh
   (значок в меню приложений: ./Установить-ярлык.sh)
3. На вкладке «Сфера» нажмите «Установить Сферу» и выберите папку
   (по умолчанию ~/.sfera). Добавьте <папка>/bin в PATH:
     echo 'export PATH="\$HOME/.sfera/bin:\$PATH"' >> ~/.bashrc
4. Проверка:   запустить --help
5. Запускать панель при входе в систему: галочка на вкладке «Среда» (по умолчанию снята).

Можно обойтись без панели: bin/запустить — это сам компилятор.
Исходный код и документация: https://github.com/nikitosklim/Sfera
README

echo "4/6  Упаковываю архив..."
strip "$DIR/Sfera-Panel" "$DIR"/bin/запустить "$DIR"/bin/сфера_lsp "$DIR"/bin/сфера_пакеты "$DIR"/bin/отладчик "$DIR"/bin/сфера 2>/dev/null || true
rm -f "$OUT/Sfera-Panel-Linux.tar.gz"
tar -cJf "$OUT/Sfera-Panel-Linux.tar.xz" -C "$OUT" Sfera-Panel-Linux
echo "Готово: $OUT/Sfera-Panel-Linux.tar.xz ($(du -h "$OUT/Sfera-Panel-Linux.tar.xz" | cut -f1))"

echo "5/6  Собираю установочный пакет (.deb)..."
./инструменты/установщик/собрать-deb.sh "$DIR" "$OUT" "$PANEL_VERSION"

echo "6/6  Собираю установочный пакет (.rpm для ALT Linux p11)..."
./инструменты/установщик/собрать-rpm.sh "$DIR" "$OUT" "$PANEL_VERSION"

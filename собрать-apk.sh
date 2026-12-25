#!/bin/bash
# собрать-apk.sh — собирает Sfera-Panel-Android.apk (панель разработчика
# для Android): SDL2 + SDL2_ttf под ARM64, панель на Сфере (libmain.so),
# маленькая Java-обвязка SDL, подпись. Работает на Linux (так её запускает
# GitHub Actions) и на macOS.
#
# Нужны: Android SDK (build-tools, platforms) и Android NDK, Java (javac,
# keytool), python3, git. Пути берутся из переменных ANDROID_HOME и
# ANDROID_NDK (в GitHub Actions они уже заданы).
#
#   ANDROID_NDK=~/Library/Android/sdk/ndk/27.2.12479018 \
#   ANDROID_HOME=~/Library/Android/sdk  bash ./собрать-apk.sh
#
# Подпись: если задан файл SFERA_KEYSTORE (пароль SFERA_KEYSTORE_PASS,
# псевдоним key), используется он — тогда новые версии устанавливаются
# поверх старых. Иначе создаётся одноразовый ключ: перед установкой новой
# сборки старую версию нужно удалить с телефона.
#
# Если рядом есть релиз/android-bin (запустить + lld), компилятор вкладывается в
# APK, и вкладка «Запуск» собирает и выполняет программу на самом телефоне.
# targetSdk=28: с 29-й версии Android запрещает приложению запускать файлы из
# своей папки данных, а собранная на телефоне программа запускается именно оттуда.

set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
VERSION=$(grep -m1 '^version' Cargo.toml | sed 's/.*"\(.*\)".*/\1/')
CODE=$(echo "$VERSION" | awk -F. '{ printf "%d", $1*10000 + $2*100 + $3 }')

SDK="${ANDROID_HOME:-$ANDROID_SDK_ROOT}"
NDK="${ANDROID_NDK:-$ANDROID_NDK_LATEST_HOME}"
[ -d "$SDK" ] || { echo "Не найден Android SDK: задайте ANDROID_HOME"; exit 1; }
[ -d "$NDK" ] || { echo "Не найден Android NDK: задайте ANDROID_NDK"; exit 1; }
HOST_TAG=linux-x86_64
[ "$(uname -s)" = "Darwin" ] && HOST_TAG=darwin-x86_64
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG"
SYSROOT="$TOOLCHAIN/sysroot"
BT=$(ls -d "$SDK"/build-tools/* | sort -V | tail -1)
ANDROID_JAR=$(ls -d "$SDK"/platforms/android-*/android.jar | sort -V | tail -1)
echo "NDK: $NDK"
echo "build-tools: $BT"
echo "android.jar: $ANDROID_JAR"

FONT="${SFERA_FONT:-/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf}"
[ -f "$FONT" ] || { echo "Нет шрифта с кириллицей: $FONT (задайте SFERA_FONT=путь/к/шрифту.ttf)"; exit 1; }

MONO="${SFERA_FONT_MONO:-/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf}"
[ -f "$MONO" ] || { echo "Нет моноширинного шрифта: $MONO (задайте SFERA_FONT_MONO=путь.ttf)"; exit 1; }

W="$ROOT/релиз/apk-work"
OUT="$ROOT/релиз"
mkdir -p "$W" "$OUT"

if [ ! -x target/release/запустить ]; then
    echo "0/8  Собираю компилятор..."
    cargo build --release
fi

echo "1/8  Загружаю SDL2 и SDL2_ttf..."
[ -d "$W/SDL" ] || git clone --quiet --depth 1 --branch release-2.30.8 https://github.com/libsdl-org/SDL "$W/SDL"
[ -d "$W/SDL_ttf" ] || git clone --quiet --depth 1 --branch release-2.22.0 --recurse-submodules --shallow-submodules https://github.com/libsdl-org/SDL_ttf "$W/SDL_ttf"

echo "2/8  Собираю SDL2 и SDL2_ttf под ARM64 (ndk-build)..."
mkdir -p "$W/jni"
ln -sfn "$W/SDL" "$W/jni/SDL2"
ln -sfn "$W/SDL_ttf" "$W/jni/SDL2_ttf"
echo 'include $(call all-subdir-makefiles)' > "$W/jni/Android.mk"
printf 'APP_ABI := arm64-v8a\nAPP_PLATFORM := android-21\nAPP_STL := c++_shared\n' > "$W/jni/Application.mk"
"$NDK/ndk-build" -C "$W" NDK_PROJECT_PATH="$W" APP_BUILD_SCRIPT="$W/jni/Android.mk" \
    NDK_APPLICATION_MK="$W/jni/Application.mk" NDK_LIBS_OUT="$W/libs" NDK_OUT="$W/obj" -j2
LIBS="$W/libs/arm64-v8a"
ls "$LIBS"

echo "3/8  Компилирую панель на Сфере (libmain.so)..."
rm -rf "$W/src"; mkdir -p "$W/src"
cp инструменты/андроид/панель_android.код "$W/src/"
cp инструменты/панель-разработчика/тема.код "$W/src/"
sed -i "s|вернуть \"[0-9.]*\"; // @ВЕРСИЯ@|вернуть \"$VERSION\"; // @ВЕРСИЯ@|" "$W/src/панель_android.код"
(cd "$W/src" && PATH="$TOOLCHAIN/bin:$PATH" SFERA_ANDROID_LIBDIR="$LIBS" \
    "$ROOT/target/release/запустить" панель_android.код --только-собрать \
    --целевая-платформа aarch64-linux-android21 --android-sysroot "$SYSROOT" --android-so \
    --линковать SDL2 --линковать SDL2_ttf)
cp "$W/src/панель_android" "$LIBS/libmain.so"

# Шаблон для приложений пользователя: окно SDL + SDL2 + шрифты, без компилятора и документации.
# `сфера собрать-android` (и кнопка «Собрать APK» в панели) подставляет в него libmain.so,
# меняет имя и идентификатор и подписывает своим ключом (src/bin/сфера_apk.rs).
echo "3a/8  Собираю шаблон приложений Sfera-App-Template.apk..."
T="$W/шаблон"
rm -rf "$T"; mkdir -p "$T/classes" "$T/dex" "$T/libs"
javac --release 8 -nowarn -cp "$ANDROID_JAR" -d "$T/classes" \
    $(find "$W/SDL/android-project/app/src/main/java" -name '*.java') \
    инструменты/андроид/приложение/AppActivity.java 2>&1 | grep -v '^Note:\|warning' || true
"$BT/d8" --lib "$ANDROID_JAR" --min-api 21 --output "$T/dex" $(find "$T/classes" -name '*.class')
for so in libSDL2.so libSDL2_ttf.so libc++_shared.so; do
    [ -f "$LIBS/$so" ] && cp "$LIBS/$so" "$T/libs/$so"
done
cp "$LIBS/libmain.so" "$T/libs/libmain.so"   # заглушка: при упаковке заменяется программой пользователя
"$BT/aapt2" compile --dir инструменты/андроид/apk/res -o "$T/res.zip"
"$BT/aapt2" link -o "$T/base.apk" "$T/res.zip" -I "$ANDROID_JAR" --manifest инструменты/андроид/приложение/AndroidManifest.xml \
    --min-sdk-version 21 --target-sdk-version 28 --version-code "$CODE" --version-name "$VERSION"
python3 - "$T" "$FONT" "$MONO" <<'PYEND'
import sys, glob, os, zipfile
t, font, mono = sys.argv[1:4]
with zipfile.ZipFile(os.path.join(t, "base.apk"), "a") as z:
    z.write(os.path.join(t, "dex", "classes.dex"), "classes.dex", zipfile.ZIP_DEFLATED)
    for so in sorted(glob.glob(os.path.join(t, "libs", "*.so"))):
        z.write(so, "lib/arm64-v8a/" + os.path.basename(so), zipfile.ZIP_STORED)
    z.write(font, "assets/font.ttf", zipfile.ZIP_DEFLATED)
    z.write(mono, "assets/mono.ttf", zipfile.ZIP_DEFLATED)
    # Фон главной страницы: сцена «Тайга» с сайта, 540x960.
    z.write("инструменты/андроид/apk/assets/fon.bmp", "assets/fon.bmp", zipfile.ZIP_DEFLATED)
PYEND
cp "$T/base.apk" "$OUT/Sfera-App-Template.apk"
if [ -f target/release/сфера_apk ]; then
    # Проверка: упаковка шаблона даёт валидный подписанный APK.
    target/release/сфера_apk упаковать --шаблон "$OUT/Sfera-App-Template.apk" --библиотека "$T/libs/libmain.so" \
        --имя "Проверка" --ключ "$W/app-key.txt" --выход "$T/проверка.apk"
    "$BT/apksigner" verify "$T/проверка.apk"
fi


# Компилятор внутри APK: «запустить» и lld (из релиз/android-bin, собираются
# скриптом собрать-android-компилятор.sh), замена clang и файлы NDK для линковки.
# Android распаковывает при установке только файлы с именами lib*.so, поэтому
# всё упаковано под такими именами; panel_android.код находит их в каталоге библиотек.
BIN="${SFERA_ANDROID_BIN:-$ROOT/релиз/android-bin}"
if [ -f "$BIN/запустить" ] && [ -f "$BIN/lld" ]; then
    echo "3b/8  Добавляю компилятор в APK..."
    cp "$BIN/запустить" "$LIBS/libsferac.so"
    cp "$BIN/lld" "$LIBS/liblld.so"
    "$TOOLCHAIN/bin/aarch64-linux-android23-clang" -O2 инструменты/андроид/apk/clang_shim.c -o "$LIBS/libsfera_clang.so"
    SR="$SYSROOT/usr/lib/aarch64-linux-android/23"
    cp "$SR/crtbegin_dynamic.o" "$LIBS/libsfera_crtbegin.so"
    cp "$SR/crtend_android.o" "$LIBS/libsfera_crtend.so"
    cp "$SR/crtbegin_so.o" "$LIBS/libsfera_crtbegin_so.so"
    cp "$SR/crtend_so.o" "$LIBS/libsfera_crtend_so.so"
    cp "$SR/libc.so" "$LIBS/libsfera_c.so"
    cp "$SR/libm.so" "$LIBS/libsfera_m.so"
    cp "$SR/libdl.so" "$LIBS/libsfera_dl.so"
    BUILTINS=$(find "$NDK" -name "libclang_rt.builtins-aarch64-android.a" | head -1)
    cp "$BUILTINS" "$LIBS/libsfera_builtins.so"
    tar -cf "$LIBS/libsfera_stdlib.so" -C "$ROOT" стандартная_библиотека
    # «Собрать APK» на телефоне: упаковщик (сфера_apk для Android) и шаблон приложения.
    if [ -f "$BIN/сфера_apk" ]; then
        cp "$BIN/сфера_apk" "$LIBS/libsfera_apk.so"
        cp "$OUT/Sfera-App-Template.apk" "$LIBS/libsfera_template.so"
    else
        echo "Нет $BIN/сфера_apk — кнопка «APK» в панели работать не будет."
    fi
    ls -la "$LIBS"
else
    echo "Компилятор для Android не найден ($BIN) — собираю APK без вкладки «Запуск»."
fi

# Документация, уроки и примеры внутри приложения (читаются без интернета).
mkdir -p "$LIBS"
DOCS_STAGE="$W/docs-stage"
rm -rf "$DOCS_STAGE"; mkdir -p "$DOCS_STAGE"
cp -r "$ROOT/сайт/content/документация" "$DOCS_STAGE/документация"
cp -r "$ROOT/сайт/content/уроки" "$DOCS_STAGE/уроки"
cp -r "$ROOT/примеры" "$DOCS_STAGE/примеры"
tar -cf "$LIBS/libsfera_docs.so" -C "$DOCS_STAGE" документация уроки примеры

echo "4/8  Компилирую Java-обвязку SDL..."
rm -rf "$W/classes" "$W/dex"; mkdir -p "$W/classes" "$W/dex"
javac --release 8 -nowarn -cp "$ANDROID_JAR" -d "$W/classes" \
    $(find "$W/SDL/android-project/app/src/main/java" -name '*.java') \
    инструменты/андроид/apk/PanelActivity.java инструменты/андроид/apk/NetBridge.java \
    инструменты/андроид/apk/ApkProvider.java 2>&1 | grep -v '^Note:\|warning' || true
"$BT/d8" --lib "$ANDROID_JAR" --min-api 21 --output "$W/dex" $(find "$W/classes" -name '*.class')

echo "5/8  Собираю APK..."
rm -f "$W/res.zip"
"$BT/aapt2" compile --dir инструменты/андроид/apk/res -o "$W/res.zip"
"$BT/aapt2" link -o "$W/base.apk" "$W/res.zip" -I "$ANDROID_JAR" --manifest инструменты/андроид/apk/AndroidManifest.xml \
    --min-sdk-version 21 --target-sdk-version 28 --version-code "$CODE" --version-name "$VERSION"
python3 - "$W" "$LIBS" "$FONT" "$MONO" <<'PY'
import sys, glob, os, zipfile
w, libs, font, mono = sys.argv[1:5]
with zipfile.ZipFile(os.path.join(w, "base.apk"), "a") as z:
    z.write(os.path.join(w, "dex", "classes.dex"), "classes.dex", zipfile.ZIP_DEFLATED)
    for so in sorted(glob.glob(os.path.join(libs, "*.so"))):
        z.write(so, "lib/arm64-v8a/" + os.path.basename(so), zipfile.ZIP_STORED)
    z.write(font, "assets/font.ttf", zipfile.ZIP_DEFLATED)
    z.write(mono, "assets/mono.ttf", zipfile.ZIP_DEFLATED)
PY

echo "6/8  Выравниваю и подписываю..."
"$BT/zipalign" -f -p 4 "$W/base.apk" "$W/aligned.apk"
if [ -n "$SFERA_KEYSTORE" ]; then
    KS="$SFERA_KEYSTORE"; KP="${SFERA_KEYSTORE_PASS:-android}"
else
    KS="$W/debug.keystore"; KP=android
    [ -f "$KS" ] || keytool -genkeypair -keystore "$KS" -storepass android -keypass android \
        -alias key -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Sfera"
fi
"$BT/apksigner" sign --ks "$KS" --ks-pass "pass:$KP" --key-pass "pass:$KP" --out "$OUT/Sfera-Panel-Android.apk" "$W/aligned.apk"
"$BT/apksigner" verify "$OUT/Sfera-Panel-Android.apk"

echo "8/8  Готово: $OUT/Sfera-Panel-Android.apk и $OUT/Sfera-App-Template.apk"

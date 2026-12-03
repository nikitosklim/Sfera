#!/bin/bash
# собрать-android-архив.sh — упаковывает компилятор для Android в релиз/Sfera-Compiler-Android.zip.
# Этот архив панель на телефоне скачивает из релиза compiler-v* и ставит вместо встроенного компилятора.
# Состав такой же, как у библиотек компилятора внутри APK панели (собрать-apk.sh, шаг 3b):
# libsferac.so, liblld.so, libsfera_clang.so, файлы NDK для линковки, libsfera_stdlib.so, libsfera_apk.so.
# Шаблон приложений и документацию панель берёт из своего APK.
#
# Нужны: релиз/android-bin (запустить, lld, сфера_apk — после собрать-android-компилятор.sh и
# собрать-android-упаковщик.sh), Android NDK (ANDROID_NDK), python3.
set -e
ROOT=$(cd "$(dirname "$0")" && pwd)
cd "$ROOT"
NDK="${ANDROID_NDK:-$ANDROID_NDK_LATEST_HOME}"
[ -d "$NDK" ] || { echo "Не найден Android NDK: задайте ANDROID_NDK"; exit 1; }
HOST_TAG=linux-x86_64
[ "$(uname -s)" = "Darwin" ] && HOST_TAG=darwin-x86_64
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/$HOST_TAG"
SYSROOT="$TOOLCHAIN/sysroot"
BIN="${SFERA_ANDROID_BIN:-$ROOT/релиз/android-bin}"
for F in запустить lld сфера_apk; do
    [ -f "$BIN/$F" ] || { echo "Нет $BIN/$F: сначала соберите компилятор для Android"; exit 1; }
done
OUT="$ROOT/релиз"
S="$OUT/android-архив"
rm -rf "$S"; mkdir -p "$S"
cp "$BIN/запустить" "$S/libsferac.so"
cp "$BIN/lld" "$S/liblld.so"
cp "$BIN/сфера_apk" "$S/libsfera_apk.so"
"$TOOLCHAIN/bin/aarch64-linux-android23-clang" -O2 инструменты/android/apk/clang_shim.c -o "$S/libsfera_clang.so"
SR="$SYSROOT/usr/lib/aarch64-linux-android/23"
cp "$SR/crtbegin_dynamic.o" "$S/libsfera_crtbegin.so"
cp "$SR/crtend_android.o" "$S/libsfera_crtend.so"
cp "$SR/crtbegin_so.o" "$S/libsfera_crtbegin_so.so"
cp "$SR/crtend_so.o" "$S/libsfera_crtend_so.so"
cp "$SR/libc.so" "$S/libsfera_c.so"
cp "$SR/libm.so" "$S/libsfera_m.so"
cp "$SR/libdl.so" "$S/libsfera_dl.so"
BUILTINS=$(find "$NDK" -name "libclang_rt.builtins-aarch64-android.a" | head -1)
[ -n "$BUILTINS" ] || { echo "Нет libclang_rt.builtins в NDK"; exit 1; }
cp "$BUILTINS" "$S/libsfera_builtins.so"
tar -cf "$S/libsfera_stdlib.so" -C "$ROOT" стандартная_библиотека
python3 - "$S" "$OUT/Sfera-Compiler-Android.zip" <<'PY'
import sys, os, zipfile
src, dst = sys.argv[1:3]
if os.path.exists(dst):
    os.remove(dst)
with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for name in sorted(os.listdir(src)):
        z.write(os.path.join(src, name), name)
print("Архив:", dst, os.path.getsize(dst), "байт")
PY

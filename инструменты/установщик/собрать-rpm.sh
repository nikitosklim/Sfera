#!/bin/bash
# собрать-rpm.sh ПАПКА_ЛИНУКС_СБОРКИ ВЫХОДНАЯ_ПАПКА ВЕРСИЯ — делает RPM-пакет
# Sfera-Setup-Linux-<версия>.rpm для ALT Linux p11 из готовой папки Sfera-Panel-Linux.
# Нужен rpmbuild (в Ubuntu/Debian пакет rpm). Установка на ALT Linux:
#   sudo apt-get install ./Sfera-Setup-Linux-<версия>.rpm
# или:
#   sudo rpm -Uvh Sfera-Setup-Linux-<версия>.rpm
set -e
SRC=$(cd "$1" && pwd); OUT=$(cd "$2" && pwd); VERSION="$3"
[ -n "$VERSION" ] || { echo "Не указана версия"; exit 1; }
command -v rpmbuild >/dev/null 2>&1 || {
    echo "Нет rpmbuild. На Ubuntu/Debian установите пакет rpm: sudo apt install rpm"
    exit 1
}

ARCH=$(uname -m)
WORK="$OUT/rpm-сборка"
rm -rf "$WORK"
mkdir -p "$WORK/rpmbuild/BUILD" "$WORK/rpmbuild/RPMS" "$WORK/rpmbuild/SOURCES" "$WORK/rpmbuild/SPECS" "$WORK/rpmbuild/SRPMS"
STAGE="$WORK/sfera-panel-$VERSION"
mkdir -p "$STAGE"
cp -a "$SRC/." "$STAGE/"
# Эти файлы нужны только архиву и .deb: в RPM ярлык и значки ставит сам пакет.
rm -rf "$STAGE/Установить-ярлык.sh"
tar -cJf "$WORK/rpmbuild/SOURCES/sfera-panel-$VERSION.tar.xz" -C "$WORK" "sfera-panel-$VERSION"

BUILD_DATE=$(LC_ALL=C date '+%a %b %d %Y')
cat > "$WORK/rpmbuild/SPECS/sfera-panel.spec" <<'SPEC'
%define debug_package %{nil}
%define __os_install_post %{nil}
%define _build_id_links none

Name: sfera-panel
Version: @VERSION@
Release: alt1
Summary: Панель Сферы — установка и обновление языка программирования Сфера
License: MIT
Group: Development/Other
URL: https://языксфера.рф
Source0: sfera-panel-%{version}.tar.xz
BuildArch: @ARCH@
AutoReqProv: no
# Имена пакетов — для ALT Linux p11. Именно их используют apt-get и rpm в ALT.
Requires: libSDL2
Requires: libSDL2_ttf
Requires: libSDL2-devel
Requires: libSDL2_ttf-devel
Requires: clang
Requires: libffi8
Requires: libzstd
Requires: libtinfo6
Requires: zlib
Requires: libstdc++6
Requires: libgcc1
Requires: glibc-core

%description
Панель разработчика языка Сфера с компилятором, стандартной библиотекой
и пакетным менеджером. Ставит команду sfera-panel, пункт «Панель Сферы»
в меню приложений и значки. После установки запустите панель, откройте
вкладку «Сфера» и нажмите «Установить Сферу».

%prep
%setup -q -n sfera-panel-%{version}

%build

%install
rm -rf %{buildroot}
mkdir -p %{buildroot}/opt/sfera-panel
cp -a . %{buildroot}/opt/sfera-panel/
rm -rf %{buildroot}/opt/sfera-panel/icons %{buildroot}/opt/sfera-panel/Установить-ярлык.sh
for N in 16 24 32 48 64 128 256 512; do
    install -Dm644 icons/${N}x${N}.png %{buildroot}/usr/share/icons/hicolor/${N}x${N}/apps/sfera-panel.png
done
mkdir -p %{buildroot}/usr/bin %{buildroot}/usr/share/applications
cat > %{buildroot}/usr/bin/sfera-panel <<'LAUNCH'
#!/bin/sh
cd /opt/sfera-panel && exec ./Sfera-Panel "$@"
LAUNCH
chmod 755 %{buildroot}/usr/bin/sfera-panel %{buildroot}/opt/sfera-panel/Sfera-Panel %{buildroot}/opt/sfera-panel/Sfera-Panel.sh
cat > %{buildroot}/usr/share/applications/sfera-panel.desktop <<'ENTRY'
[Desktop Entry]
Type=Application
Name=Панель Сферы
Comment=Установка и обновление языка Сфера
Exec=sfera-panel
Icon=sfera-panel
Terminal=false
Categories=Development;
StartupWMClass=Sfera-Panel
ENTRY
chmod 644 %{buildroot}/usr/share/applications/sfera-panel.desktop

%post
if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database /usr/share/applications >/dev/null 2>&1 || true; fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then gtk-update-icon-cache -q /usr/share/icons/hicolor >/dev/null 2>&1 || true; fi

%postun
if command -v update-desktop-database >/dev/null 2>&1; then update-desktop-database /usr/share/applications >/dev/null 2>&1 || true; fi
if command -v gtk-update-icon-cache >/dev/null 2>&1; then gtk-update-icon-cache -q /usr/share/icons/hicolor >/dev/null 2>&1 || true; fi

%files
%defattr(-,root,root,-)
/opt/sfera-panel
/usr/bin/sfera-panel
/usr/share/applications/sfera-panel.desktop
/usr/share/icons/hicolor/*/apps/sfera-panel.png

%changelog
* @DATE@ Sfera Project <noreply@users.noreply.github.com> - @VERSION@-alt1
- Release for ALT Linux p11
SPEC
sed -i -e "s/@VERSION@/$VERSION/g" -e "s/@ARCH@/$ARCH/g" -e "s/@DATE@/$BUILD_DATE/g" "$WORK/rpmbuild/SPECS/sfera-panel.spec"

rpmbuild --define "_topdir $WORK/rpmbuild" -bb "$WORK/rpmbuild/SPECS/sfera-panel.spec"
RPM="$OUT/Sfera-Setup-Linux-$VERSION.rpm"
find "$WORK/rpmbuild/RPMS" -type f -name '*.rpm' -exec cp -f {} "$RPM" \;
[ -f "$RPM" ] || { echo "rpmbuild не создал пакет"; exit 1; }
rm -rf "$WORK"
echo "Готово: $RPM ($(du -h "$RPM" | cut -f1))"

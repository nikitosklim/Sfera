# Сфера на ALT Linux p11

> **Простыми словами.** ALT Linux использует пакеты `.rpm`, а не `.deb`. Для ALT Linux p11 теперь собирается отдельный `.rpm`-пакет: он сам подтягивает SDL2, SDL2_ttf, clang и системные библиотеки, нужные компилятору Сферы.

## Установка из пакета

Скачайте на странице [«Загрузки»](/загрузки) файл вида
`Sfera-Setup-Linux-<версия>.rpm` и установите его:

```bash
sudo apt-get install ./Sfera-Setup-Linux-<версия>.rpm
```

Если `apt-get` не принимает локальный файл, установите через `rpm`
(зависимости из репозитория ALT должны быть уже подключены):

```bash
sudo rpm -Uvh Sfera-Setup-Linux-<версия>.rpm
```

После установки в меню приложений появится **«Панель Сферы»**, а в терминале — команда `sfera-panel`. Запустите панель, откройте вкладку **«Сфера»** и нажмите **«Установить Сферу»**.

Пакет ставит зависимости с именами ALT Linux p11:

```bash
libSDL2 libSDL2_ttf libSDL2-devel libSDL2_ttf-devel clang libffi8 libzstd libtinfo6 zlib libstdc++6 libgcc1 glibc-core
```

## Если ставите архив без пакета

Скачайте `Sfera-Panel-Linux-<версия>.tar.xz`, установите зависимости и запустите панель:

```bash
sudo apt-get update
sudo apt-get install libSDL2-devel libSDL2_ttf-devel clang libffi8 libzstd libtinfo6 zlib
tar -xJf Sfera-Panel-Linux-<версия>.tar.xz
cd Sfera-Panel-Linux
./Sfera-Panel.sh
```

В ALT Linux команда компилятора C может называться `clang-18`, а не `clang`. Это нормально: компилятор Сферы сам ищет `clang`, `clang-18`, `clang-19` и следующие версии. В панели кнопка **«Установить компоненты»** на ALT сама выбирает пакеты `clang`, `libSDL2-devel` и `libSDL2_ttf-devel`.

Для выбора папки кнопкой «…» в панели удобно поставить `zenity` или `kdialog`, но это необязательно: путь можно просто вписать в поле вручную.

## Проверка

Откройте новый терминал и выполните:

```bash
rpm -q sfera-panel
command -v sfera-panel
```

Или проверьте сам компилятор из архива: `bin/запустить --версия` должен вывести версию Сферы. Для графической программы понадобятся пакеты `libSDL2-devel` и `libSDL2_ttf-devel` — после их установки заработают `подключить графика` и все примеры с окнами.

## Почему раньше не получалось

В ALT Linux нет `.deb`-пакетов и менеджера `dpkg`, а пакеты называются иначе: `libSDL2`, `libSDL2_ttf` вместо `libsdl2-dev`, `libsdl2-ttf-dev`. Поэтому прежний `.deb`-файл не устанавливался, а панель пыталась поставить несуществующие в ALT имена пакетов. Теперь для ALT Linux p11 есть `.rpm`, а панель определяет ALT по файлу `/etc/altlinux-release` и использует правильные имена.

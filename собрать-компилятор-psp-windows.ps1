# Собирает запустить.exe, который умеет писать объектный файл процессора PSP.
# Запускать на Windows из папки исходников Сферы, после установить-windows.ps1:
#   Set-ExecutionPolicy -Scope Process Bypass -Force
#   .\собрать-компилятор-psp-windows.ps1
#
# Обычная сборка Windows по-прежнему знает только x86. Эта сборка включает
# возможность psp и требует, чтобы установленный LLVM 18 содержал таргет Mips.

$ErrorActionPreference = "Continue"
$Корень = $PSScriptRoot

function Остановить([string]$Сообщение) {
    Write-Host "ОШИБКА: $Сообщение" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path (Join-Path $Корень "Cargo.toml"))) {
    Остановить "Запустите скрипт из папки исходников Сферы, рядом с Cargo.toml."
}

$llvm = $env:LLVM_SYS_180_PREFIX
if (-not $llvm) {
    $llvm = Join-Path $env:LOCALAPPDATA "Сфера\LLVM"
}
$llvmConfig = Join-Path $llvm "bin\llvm-config.exe"
if (-not (Test-Path $llvmConfig)) {
    Остановить "Не найден $llvmConfig. Сначала запустите установить-windows.ps1."
}

$env:LLVM_SYS_180_PREFIX = $llvm
$таргеты = & $llvmConfig --targets-built
Write-Host "LLVM: $llvm"
Write-Host "Таргеты: $таргеты"
if ($таргеты -notmatch "Mips") {
    Остановить @"
В этом LLVM нет таргета Mips, поэтому процессор PSP собрать нельзя.
Пришлите эту строку целиком:
  $таргеты
Текущий пакет llvm-package-windows собирает только X86. Для PSP нужен LLVM 18,
в котором llvm-config --targets-built содержит Mips.
"@
}

Write-Host "Собираю компилятор с возможностью psp..." -ForegroundColor Cyan
Push-Location $Корень
& cargo build --release --bin запустить --features psp
$код = $LASTEXITCODE
Pop-Location
if ($код -ne 0) { Остановить "cargo build завершился с кодом $код" }

$готовый = Join-Path $Корень "target\release\запустить.exe"
if (-not (Test-Path $готовый)) { Остановить "После сборки нет $готовый" }

$куда = Join-Path $Корень "релиз"
New-Item -ItemType Directory -Force -Path $куда | Out-Null
$копия = Join-Path $куда "запустить-psp.exe"
Copy-Item $готовый $копия -Force
Write-Host "Готово: $копия" -ForegroundColor Green
Write-Host "Пришлите этот файл, его положим в пакет Юнити как Assets/СфераPSP/Инструменты/Windows/запустить.exe"

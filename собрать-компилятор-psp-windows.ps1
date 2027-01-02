# Собирает запустить.exe для Windows. Объект mips32, PowerPC, RISC-V, ARM
# и Hexagon пишет clang 18, поэтому статические библиотеки этих процессоров
# в LLVM не нужны.
# Запуск, даже если политика скриптов запрещает обычный вызов:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\собрать-компилятор-psp-windows.ps1

$ErrorActionPreference = "Continue"
$Root = $PSScriptRoot

function Stop-Sfera([string]$Message) {
    Write-Host "ОШИБКА: $Message" -ForegroundColor Red
    exit 1
}

if (-not (Test-Path (Join-Path $Root "Cargo.toml"))) {
    Stop-Sfera "Запустите скрипт из папки исходников Сферы, рядом с Cargo.toml."
}

$llvm = $env:LLVM_SYS_180_PREFIX
if (-not $llvm) { $llvm = Join-Path $env:LOCALAPPDATA "Сфера\LLVM" }
$llvmConfig = Join-Path $llvm "bin\llvm-config.exe"
if (-not (Test-Path $llvmConfig)) {
    Stop-Sfera "Не найден $llvmConfig. Сначала запустите установить-windows.ps1."
}
$env:LLVM_SYS_180_PREFIX = $llvm

function Test-ClangMips([string]$Clang) {
    $probe = "define void @sfera_probe() { ret void }`n"
    $out = Join-Path $env:TEMP "sfera-mips-probe.o"
    $ir = Join-Path $env:TEMP "sfera-mips-probe.ll"
    [IO.File]::WriteAllText($ir, $probe)
    if (Test-Path $out) { Remove-Item $out -Force }
    try {
        & $Clang -target mipsel-unknown-elf -march=mips32 -mabi=32 -c -x ir $ir -o $out 2>$null
    } catch {
        return $false
    }
    return ($LASTEXITCODE -eq 0 -and (Test-Path $out))
}

$clang = $null
$candidates = @()
if ($env:SFERA_CLANG) { $candidates += $env:SFERA_CLANG }
$candidates += (Join-Path $env:LOCALAPPDATA "Сфера\Clang-mips\bin\clang.exe")
$candidates += (Join-Path $env:LOCALAPPDATA "Сфера\Clang\bin\clang.exe")
$candidates += "clang"
foreach ($item in $candidates) {
    if ($item -eq "clang" -or (Test-Path $item)) {
        if (Test-ClangMips $item) { $clang = $item; break }
    }
}

if (-not $clang) {
    Write-Host "Ставлю официальный LLVM 18.1.8: его clang умеет процессор PSP." -ForegroundColor Cyan
    $archive = Join-Path $env:TEMP "clang-llvm-18.1.8-win64.tar.xz"
    $url = "https://github.com/llvm/llvm-project/releases/download/llvmorg-18.1.8/clang+llvm-18.1.8-x86_64-pc-windows-msvc.tar.xz"
    Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing
    $dest = Join-Path $env:LOCALAPPDATA "Сфера\Clang-mips"
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    tar -xf $archive -C $dest
    $found = Get-ChildItem -Path $dest -Recurse -Filter clang.exe | Select-Object -First 1
    if (-not $found) { Stop-Sfera "В архиве LLVM не найден clang.exe" }
    $bin = $found.Directory.FullName
    if ($bin -ne (Join-Path $dest "bin")) {
        # Архив распаковывается вложенной папкой. Поднимаем bin на ожидаемое место.
        $nested = $found.Directory.Parent.FullName
        Copy-Item -Path (Join-Path $nested "*") -Destination $dest -Recurse -Force
    }
    $clang = Join-Path $dest "bin\clang.exe"
    if (-not (Test-ClangMips $clang)) {
        Stop-Sfera "clang установлен, но не собрал пробный файл MIPS: $clang"
    }
}

Write-Host "Clang для PSP: $clang" -ForegroundColor Green
Write-Host "Собираю компилятор..." -ForegroundColor Cyan
Push-Location $Root
& cargo build --release --bin запустить
$code = $LASTEXITCODE
Pop-Location
if ($code -ne 0) { Stop-Sfera "cargo build завершился с кодом $code" }

$built = Join-Path $Root "target\release\запустить.exe"
if (-not (Test-Path $built)) { Stop-Sfera "После сборки нет $built" }
$release = Join-Path $Root "релиз"
New-Item -ItemType Directory -Force -Path $release | Out-Null
Copy-Item $built (Join-Path $release "запустить-psp.exe") -Force
Write-Host "Готово: $(Join-Path $release 'запустить-psp.exe')" -ForegroundColor Green
Write-Host "Скопируйте его в проект Юнити: Assets\СфераPSP\Инструменты\Windows\запустить.exe"

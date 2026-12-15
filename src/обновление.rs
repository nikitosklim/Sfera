//! Обновление компилятора из GitHub Releases: команда `сфера обновить` и сведения для панели.
//! Скачивается только компилятор (папки bin и lib), панель не трогается.

use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

const АДРЕС_РЕЛИЗОВ: &str = "https://api.github.com/repos/nikitosklim/Sfera/releases?per_page=30";
const ПРЕФИКС_МЕТКИ: &str = "compiler-v";

pub struct Релиз {
    pub версия: String,
    pub адрес_архива: String,
    pub адрес_сумм: String,
    pub имя_архива: String,
    pub изменения: String,
}

pub fn текущая_версия() -> &'static str {
    env!("CARGO_PKG_VERSION")
}

/// Метка платформы и расширение архива в релизе.
pub fn имя_архива() -> Result<String, String> {
    let (метка, расширение) = if cfg!(windows) {
        ("Windows", "zip")
    } else if cfg!(target_os = "macos") {
        (if cfg!(target_arch = "aarch64") { "macOS-ARM" } else { "macOS-Intel" }, "tar.gz")
    } else if cfg!(target_os = "linux") && cfg!(target_arch = "x86_64") {
        ("Linux", "tar.xz")
    } else {
        return Err("для этой системы готовых сборок компилятора нет".to_string());
    };
    Ok(format!("Sfera-Compiler-{}.{}", метка, расширение))
}

/// Описание релиза без разметки Markdown, для окна панели: заголовки словами, пункты с точкой.
pub fn простой_текст(описание: &str) -> String {
    let mut строки: Vec<String> = Vec::new();
    for с in описание.lines() {
        let с = с.trim_end();
        if с.starts_with("## ") { continue; }
        if let Some(з) = с.strip_prefix("### ") { строки.push(format!("{}:", з)); continue; }
        if let Some(п) = с.strip_prefix("- ") { строки.push(format!("• {}", п)); continue; }
        if с.is_empty() && строки.last().map(|п| п.is_empty()).unwrap_or(true) { continue; }
        строки.push(с.to_string());
    }
    строки.join("\n").trim().to_string()
}

pub fn номер(версия: &str) -> (u64, u64, u64) {
    let части: Vec<u64> = версия.split('.').map(|ч| ч.trim().parse().unwrap_or(0)).collect();
    (*части.first().unwrap_or(&0), *части.get(1).unwrap_or(&0), *части.get(2).unwrap_or(&0))
}

fn скачать_текст(адрес: &str) -> Result<String, String> {
    let вывод = Command::new("curl")
        .args(["-fsSL", "--max-time", "30", "--max-filesize", "5000000", "-H", "Accept: application/vnd.github+json", "-H", "User-Agent: sfera", адрес])
        .output()
        .map_err(|e| format!("не удалось запустить curl (установлен ли он?): {}", e))?;
    if !вывод.status.success() {
        return Err(format!("не удалось загрузить {}: {}", адрес, String::from_utf8_lossy(&вывод.stderr).trim()));
    }
    Ok(String::from_utf8_lossy(&вывод.stdout).to_string())
}

/// Самый новый релиз компилятора, в котором есть сборка для этой системы.
pub fn найти_новейший() -> Result<Option<Релиз>, String> {
    let адрес = std::env::var("SFERA_RELEASES_URL").unwrap_or_else(|_| АДРЕС_РЕЛИЗОВ.to_string());
    let текст = скачать_текст(&адрес)?;
    let json: serde_json::Value = serde_json::from_str(&текст).map_err(|e| format!("ответ GitHub не разобран: {}", e))?;
    let список = json.as_array().ok_or("ответ GitHub не похож на список релизов")?;
    let имя = имя_архива()?;
    let mut лучший: Option<Релиз> = None;
    for р in список {
        if р["draft"].as_bool().unwrap_or(false) || р["prerelease"].as_bool().unwrap_or(false) { continue; }
        let метка = р["tag_name"].as_str().unwrap_or("");
        let Some(версия) = метка.strip_prefix(ПРЕФИКС_МЕТКИ) else { continue };
        let файлы = р["assets"].as_array().cloned().unwrap_or_default();
        let адрес_файла = |нужное: &str| файлы.iter()
            .find(|ф| ф["name"].as_str() == Some(нужное))
            .and_then(|ф| ф["browser_download_url"].as_str())
            .map(String::from);
        let Some(адрес_архива) = адрес_файла(&имя) else { continue };
        let новее = match &лучший { Some(л) => номер(версия) > номер(&л.версия), None => true };
        if новее {
            // GitHub заменяет не-ASCII имена файлов релиза на "default.txt", поэтому
            // основной файл сумм теперь называется SHA256SUMS. Старые релизы ищем
            // по прежним именам — так обновление работает и с уже выпущенными версиями.
            let адрес_сумм = ["SHA256SUMS", "SHA256SUMS.txt", "sha256sums.txt", "суммы.txt", "default.txt"]
                .iter()
                .find_map(|имя_сумм| адрес_файла(имя_сумм))
                .unwrap_or_default();
            лучший = Some(Релиз {
                версия: версия.to_string(),
                адрес_архива,
                адрес_сумм,
                имя_архива: имя.clone(),
                изменения: р["body"].as_str().unwrap_or("").to_string(),
            });
        }
    }
    Ok(лучший)
}

/// Корень установки: папка, в которой лежат bin и lib/sfera.
fn корень_установки() -> Result<PathBuf, String> {
    let сама = std::env::current_exe().map_err(|e| format!("не удалось определить путь программы: {}", e))?;
    let сама = fs::canonicalize(&сама).unwrap_or(сама);
    let bin = сама.parent().ok_or("не удалось определить папку программы")?;
    let корень = bin.parent().ok_or("не удалось определить папку установки")?;
    // Установка из релиза: папка bin и рядом lib/sfera. Стандартной библиотеки может ещё не быть
    // (в Windows-пакетах до 0.4.8 её не клали): именно это обновление её и привозит.
    let есть_библиотека = корень.join("lib").join("sfera").is_dir();
    if bin.file_name().map(|н| н != "bin").unwrap_or(true) || !есть_библиотека {
        return Err(format!(
            "компилятор лежит в {}, это не установка из релиза (нужны папки bin и lib/sfera). Обновите его сборкой из исходников: git pull && cargo build --release",
            bin.display()
        ));
    }
    Ok(корень.to_path_buf())
}

fn копировать_папку(из: &Path, в: &Path) -> Result<(), String> {
    fs::create_dir_all(в).map_err(|e| format!("не удалось создать {}: {}", в.display(), e))?;
    for запись in fs::read_dir(из).map_err(|e| format!("не удалось прочитать {}: {}", из.display(), e))? {
        let запись = запись.map_err(|e| e.to_string())?;
        let цель = в.join(запись.file_name());
        if запись.path().is_dir() {
            копировать_папку(&запись.path(), &цель)?;
        } else {
            fs::copy(запись.path(), &цель).map_err(|e| format!("не удалось скопировать {}: {}", цель.display(), e))?;
        }
    }
    Ok(())
}

fn сумма_файла(путь: &Path) -> Result<String, String> {
    let байты = fs::read(путь).map_err(|e| format!("не удалось прочитать {}: {}", путь.display(), e))?;
    let хеш = Sha256::digest(&байты);
    Ok(хеш.iter().map(|б| format!("{:02x}", б)).collect())
}

/// Скачивает, проверяет сумму и ставит на место старого. Возвращает прежнюю версию.
pub fn установить(релиз: &Релиз) -> Result<(), String> {
    let корень = корень_установки()?;
    let рабочая = корень.join(".обновление");
    let _ = fs::remove_dir_all(&рабочая);
    fs::create_dir_all(&рабочая).map_err(|e| format!("не удалось создать {}: {}", рабочая.display(), e))?;
    let результат = установить_в(релиз, &корень, &рабочая);
    let _ = fs::remove_dir_all(&рабочая);
    результат
}

fn установить_в(релиз: &Релиз, корень: &Path, рабочая: &Path) -> Result<(), String> {
    let архив = рабочая.join(&релиз.имя_архива);
    println!("Скачиваю {}...", релиз.имя_архива);
    let вывод = Command::new("curl")
        .args(["-fsSL", "--max-time", "900", "-o"]).arg(&архив).arg(&релиз.адрес_архива)
        .output().map_err(|e| format!("не удалось запустить curl: {}", e))?;
    if !вывод.status.success() {
        return Err(format!("не удалось скачать архив: {}", String::from_utf8_lossy(&вывод.stderr).trim()));
    }
    if релиз.адрес_сумм.is_empty() {
        return Err("в релизе нет файла сумм, установка отменена".to_string());
    }
    let суммы = скачать_текст(&релиз.адрес_сумм)?;
    let ожидаемая = суммы.lines()
        .find(|с| с.split_whitespace().last().map(|н| н.trim_start_matches('*') == релиз.имя_архива).unwrap_or(false))
        .and_then(|с| с.split_whitespace().next())
        .ok_or("в файле сумм нет нужного архива, установка отменена")?
        .to_lowercase();
    if сумма_файла(&архив)? != ожидаемая {
        return Err("контрольная сумма не совпала: архив повреждён или подменён, установка отменена".to_string());
    }
    println!("Контрольная сумма совпала. Распаковываю...");
    let распаковано = рабочая.join("файлы");
    fs::create_dir_all(&распаковано).map_err(|e| e.to_string())?;
    распаковать_архив(&архив, &распаковано)?;
    let новая = fs::read_dir(&распаковано).map_err(|e| e.to_string())?
        .filter_map(|з| з.ok()).map(|з| з.path())
        .find(|п| п.join("bin").is_dir() && п.join("lib").is_dir())
        .ok_or("в архиве нет папок bin и lib")?;

    // Старые программы переименовываются в .old (так можно заменить даже работающий файл в Windows).
    let bin = корень.join("bin");
    if let Ok(записи) = fs::read_dir(&bin) {
        for з in записи.flatten() {
            if з.path().extension().map(|р| р == "old").unwrap_or(false) { let _ = fs::remove_file(з.path()); }
        }
    }
    let библиотека = корень.join("lib").join("sfera").join("стандартная_библиотека");
    // Прежняя версия сохраняется в «.предыдущая», чтобы можно было вернуться командой `сфера обновить --откатить`.
    let резерв = корень.join(".предыдущая");
    let _ = fs::remove_dir_all(&резерв);
    fs::create_dir_all(резерв.join("bin")).map_err(|e| format!("не удалось создать резервную копию: {}", e))?;
    if let Ok(записи) = fs::read_dir(&bin) {
        for з in записи.flatten() {
            if з.path().is_file() {
                fs::copy(з.path(), резерв.join("bin").join(з.file_name())).map_err(|e| format!("не удалось сохранить прежнюю версию: {}", e))?;
            }
        }
    }
    let _ = fs::write(резерв.join("версия.txt"), текущая_версия());
    let старая_библиотека = резерв.join("lib").join("sfera").join("стандартная_библиотека");
    fs::create_dir_all(старая_библиотека.parent().unwrap()).map_err(|e| format!("не удалось создать резервную копию: {}", e))?;

    let mut переименованные: Vec<(PathBuf, PathBuf)> = Vec::new();
    let результат = (|| -> Result<(), String> {
        for з in fs::read_dir(новая.join("bin")).map_err(|e| e.to_string())?.flatten() {
            let цель = bin.join(з.file_name());
            if цель.exists() {
                let резерв = bin.join(format!("{}.old", з.file_name().to_string_lossy()));
                fs::rename(&цель, &резерв).map_err(|e| format!("не удалось заменить {}: {}", цель.display(), e))?;
                переименованные.push((цель.clone(), резерв));
            }
            fs::copy(з.path(), &цель).map_err(|e| format!("не удалось записать {}: {}", цель.display(), e))?;
        }
        if библиотека.is_dir() {
            fs::rename(&библиотека, &старая_библиотека).map_err(|e| format!("не удалось заменить библиотеку: {}", e))?;
            переименованные.push((библиотека.clone(), старая_библиотека.clone()));
        }
        let новая_библиотека = новая.join("lib").join("sfera");
        копировать_папку(&новая_библиотека, &корень.join("lib").join("sfera"))?;
        Ok(())
    })();
    if let Err(е) = результат {
        // Откат: возвращаем всё, что успели переименовать.
        let _ = fs::remove_dir_all(&библиотека);
        for (цель, резерв) in переименованные.iter().rev() {
            let _ = fs::remove_file(цель);
            let _ = fs::rename(резерв, цель);
        }
        return Err(format!("{} (прежняя версия возвращена)", е));
    }
    if !cfg!(windows) { for (_, резерв) in &переименованные { if резерв.extension().map(|р| р == "old").unwrap_or(false) { let _ = fs::remove_file(резерв); } } }
    Ok(())
}

/// Распаковывает архив: сначала `tar`, при неудаче на Windows — PowerShell
/// Expand-Archive (tar там есть не во всех версиях, а PowerShell есть всегда).
fn распаковать_архив(архив: &Path, куда: &Path) -> Result<(), String> {
    let вывод = Command::new("tar").arg("-xf").arg(архив).arg("-C").arg(куда).output();
    let ошибка_tar = match вывод {
        Ok(в) if в.status.success() => return Ok(()),
        Ok(в) => format!("tar: {}", String::from_utf8_lossy(&в.stderr).trim()),
        Err(е) => format!("не удалось запустить tar: {}", е),
    };
    #[cfg(windows)]
    {
        // PowerShell Expand-Archive не понимает tar.xz, но .zip понимает.
        let вывод = Command::new("powershell")
            .args(["-NoProfile", "-Command", "Expand-Archive -LiteralPath"])
            .arg(архив)
            .args(["-DestinationPath"])
            .arg(куда)
            .args(["-Force"])
            .output();
        match вывод {
            Ok(в) if в.status.success() => return Ok(()),
            Ok(в) => return Err(format!(
                "не удалось распаковать архив ({}; powershell: {})",
                ошибка_tar,
                String::from_utf8_lossy(&в.stderr).trim()
            )),
            Err(е) => return Err(format!("не удалось распаковать архив ({}; powershell: {})", ошибка_tar, е)),
        }
    }
    #[cfg(not(windows))]
    {
        Err(format!("не удалось распаковать архив: {}", ошибка_tar))
    }
}

/// Версия, к которой можно вернуться (если после обновления осталась резервная копия).
pub fn версия_отката() -> Option<String> {
    let корень = корень_установки().ok()?;
    let текст = fs::read_to_string(корень.join(".предыдущая").join("версия.txt")).ok()?;
    let версия = текст.trim().to_string();
    if версия.is_empty() || !корень.join(".предыдущая").join("bin").is_dir() { None } else { Some(версия) }
}

/// Возвращает прежнюю версию компилятора из резервной копии. Возвращает версию, к которой вернулись.
pub fn откатить() -> Result<String, String> {
    let корень = корень_установки()?;
    let версия = версия_отката().ok_or("прежней версии нет: откатываться не к чему (резервная копия остаётся после обновления)")?;
    let резерв = корень.join(".предыдущая");
    let bin = корень.join("bin");
    for з in fs::read_dir(резерв.join("bin")).map_err(|e| e.to_string())?.flatten() {
        let цель = bin.join(з.file_name());
        if цель.exists() {
            let старый = bin.join(format!("{}.old", з.file_name().to_string_lossy()));
            let _ = fs::remove_file(&старый);
            fs::rename(&цель, &старый).map_err(|e| format!("не удалось заменить {}: {}", цель.display(), e))?;
        }
        fs::copy(з.path(), &цель).map_err(|e| format!("не удалось вернуть {}: {}", цель.display(), e))?;
    }
    let библиотека = корень.join("lib").join("sfera").join("стандартная_библиотека");
    let сохранённая = резерв.join("lib").join("sfera").join("стандартная_библиотека");
    if сохранённая.is_dir() {
        let _ = fs::remove_dir_all(&библиотека);
        fs::rename(&сохранённая, &библиотека).map_err(|e| format!("не удалось вернуть стандартную библиотеку: {}", e))?;
    }
    let _ = fs::remove_dir_all(&резерв);
    if !cfg!(windows) {
        if let Ok(записи) = fs::read_dir(&bin) {
            for з in записи.flatten() {
                if з.path().extension().map(|р| р == "old").unwrap_or(false) { let _ = fs::remove_file(з.path()); }
            }
        }
    }
    Ok(версия)
}

/// Журнал изменений: последние релизы компилятора с описанием.
pub fn журнал(сколько: usize) -> Result<String, String> {
    let адрес = std::env::var("SFERA_RELEASES_URL").unwrap_or_else(|_| АДРЕС_РЕЛИЗОВ.to_string());
    let текст = скачать_текст(&адрес)?;
    let json: serde_json::Value = serde_json::from_str(&текст).map_err(|e| format!("ответ GitHub не разобран: {}", e))?;
    let список = json.as_array().ok_or("ответ GitHub не похож на список релизов")?;
    let mut выпуски: Vec<((u64, u64, u64), String)> = Vec::new();
    for р in список {
        if р["draft"].as_bool().unwrap_or(false) { continue; }
        let Some(версия) = р["tag_name"].as_str().and_then(|м| м.strip_prefix(ПРЕФИКС_МЕТКИ)) else { continue };
        let дата: String = р["published_at"].as_str().unwrap_or("").chars().take(10).collect();
        let описание = простой_текст(р["body"].as_str().unwrap_or(""));
        let шапка = if дата.is_empty() { format!("Версия {}", версия) } else { format!("Версия {} ({})", версия, дата) };
        выпуски.push((номер(версия), format!("{}\n{}", шапка, описание)));
    }
    выпуски.sort_by(|а, б| б.0.cmp(&а.0));
    if выпуски.is_empty() { return Ok("Релизов компилятора пока нет.".to_string()); }
    Ok(выпуски.into_iter().take(сколько).map(|в| в.1).collect::<Vec<_>>().join("\n\n"))
}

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
            лучший = Some(Релиз {
                версия: версия.to_string(),
                адрес_архива,
                адрес_сумм: адрес_файла("суммы.txt").unwrap_or_default(),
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
    if bin.file_name().map(|н| н != "bin").unwrap_or(true) || !корень.join("lib").join("sfera").join("стандартная_библиотека").is_dir() {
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
    let вывод = Command::new("tar").arg("-xf").arg(&архив).arg("-C").arg(&распаковано)
        .output().map_err(|e| format!("не удалось запустить tar: {}", e))?;
    if !вывод.status.success() {
        return Err(format!("не удалось распаковать архив: {}", String::from_utf8_lossy(&вывод.stderr).trim()));
    }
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
    let старая_библиотека = корень.join("lib").join("sfera").join("стандартная_библиотека.старая");
    let _ = fs::remove_dir_all(&старая_библиотека);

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
        fs::rename(&библиотека, &старая_библиотека).map_err(|e| format!("не удалось заменить библиотеку: {}", e))?;
        переименованные.push((библиотека.clone(), старая_библиотека.clone()));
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

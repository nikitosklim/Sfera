//! Русский отладчик «Сферы».
//!
//!   сфера отладить программа.код      собрать с отладочной информацией и войти в отладчик
//!   отладчик программа.код
//!
//! Команды пишутся по-русски, как мы сказали бы вслух: «остановка на 12», «запуск», «шаг»,
//! «значение сумма», «где». Движком служит установленный gdb или lldb: он ведёт программу
//! по шагам, а этот интерфейс переводит наши команды ему и его ответы нам.
//! Значения можно смотреть у целых, дробных, «верно», текста и структур. Списки и словари пока не раскрываются.

use std::io::{BufRead, BufReader, Read, Write};
use std::path::PathBuf;
use std::process::{exit, Command, Stdio};
use std::sync::mpsc::{channel, Sender};
use std::thread;

static ТИХО: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static ЭХО: std::sync::Mutex<Vec<String>> = std::sync::Mutex::new(Vec::new());

const МЕТКА: &str = "СФЕРА_КОНЕЦ_ОТВЕТА";

#[derive(Clone, Copy, PartialEq)]
enum Движок {
    Гдб,
    Лддб,
}

fn соседняя_программа(имя: &str) -> PathBuf {
    let с_расширением = if cfg!(windows) { format!("{}.exe", имя) } else { имя.to_string() };
    if let Ok(сама) = std::env::current_exe() {
        if let Some(папка) = сама.parent() {
            let путь = папка.join(&с_расширением);
            if путь.exists() {
                return путь;
            }
        }
    }
    PathBuf::from(с_расширением)
}

fn есть_программа(имя: &str) -> bool {
    Command::new(имя).arg("--version").stdout(Stdio::null()).stderr(Stdio::null()).status().map(|с| с.success()).unwrap_or(false)
}

/// Есть ли у нас настоящий терминал: тогда программа пишет и читает прямо в него.
fn есть_терминал() -> bool {
    !cfg!(windows) && std::fs::OpenOptions::new().read(true).write(true).open("/dev/tty").is_ok()
}

fn ошибка(текст: &str) -> ! {
    eprintln!("Ошибка: {}", текст);
    exit(1);
}

const СПРАВКА: &str = "Команды отладчика (пишите по-русски, как удобно):
  остановка на 12            остановиться перед строкой 12
  остановка в сложить        остановиться в начале функции «сложить»
  остановки                  показать все остановки
  убрать остановки           убрать все (или «убрать 2» — только вторую)
  старт                      запустить и остановиться в начале «главная»
  запуск                     запустить программу
  дальше                     продолжить до следующей остановки
  шаг                        выполнить строку, не заходя в вызовы
  внутрь                     выполнить строку, зайдя в вызов
  наружу                     выйти из текущей функции
  где                        цепочка вызовов (кто кого вызвал)
  вверх, вниз                перейти на уровень выше или ниже по цепочке
  код                        показать строки около текущей
  переменные                 все переменные и параметры здесь
  значение сумма             показать значение (можно выражение: «значение а + б»)
  присвоить сумма = 5        изменить значение
  наблюдать сумма            остановиться, когда «сумма» изменится
  помощь                     эта справка
  выход                      закончить
Значения видны у целых, дробных, «верно», текста и структур. Списки и словари пока не раскрываются.";

/// Что отправить движку для русской команды. Пустой список — команда обработана сама.
enum Разбор {
    Отправить(Vec<String>),
    Выход,
    Справка,
    Непонятно,
}

fn запуск_лддб() -> String {
    if есть_терминал() { "process launch -i /dev/tty -o /dev/tty -e /dev/tty".to_string() } else { "process launch --no-stdio".to_string() }
}

fn число(с: &str) -> bool {
    !с.is_empty() && с.chars().all(|ч| ч.is_ascii_digit())
}

fn разобрать(строка: &str, движок: Движок, файл: &str) -> Разбор {
    let нижняя = строка.trim().to_lowercase();
    let слова: Vec<&str> = нижняя.split_whitespace().collect();
    if слова.is_empty() {
        return Разбор::Отправить(vec![]);
    }
    let гдб = движок == Движок::Гдб;
    let глагол = слова[0];
    let остаток_строки = строка.trim().splitn(2, char::is_whitespace).nth(1).unwrap_or("").trim().to_string();
    let лишние = ["на", "в", "во", "строке", "строка", "строку", "функции", "функцию", "остановку", "остановка", "точку", "перед", "все", "всё"];
    let аргументы: Vec<&str> = слова[1..].iter().copied().filter(|с| !лишние.contains(с)).collect();
    let команды = |г: &str, л: &str| -> Разбор { Разбор::Отправить(vec![(if гдб { г } else { л }).to_string()]) };
    match глагол {
        "помощь" | "команды" | "справка" | "?" => Разбор::Справка,
        "выход" | "конец" | "хватит" | "пока" | "выйти" if слова.len() == 1 => Разбор::Выход,
        "остановка" | "остановись" | "стоп" | "ставь" | "поставить" | "точка" => {
            let цель = аргументы.first().copied().unwrap_or("");
            if цель.is_empty() {
                return Разбор::Непонятно;
            }
            let место = if число(цель) { format!("{}:{}", файл, цель) } else { цель.to_string() };
            let _ = &остаток_строки;
            Разбор::Отправить(vec![if гдб { format!("break {}", место) } else { format!("breakpoint set --{} {}", if число(цель) { format!("file {} --line", файл) } else { "name".to_string() }, if число(цель) { цель.to_string() } else { цель.to_string() }) }])
        }
        "остановки" => команды("info breakpoints", "breakpoint list"),
        "убрать" | "убери" | "снять" | "сними" => {
            if слова.get(1).map_or(false, |с| *с == "остановки" || *с == "все" || *с == "всё") || слова.len() == 1 {
                команды("delete", "breakpoint delete -f")
            } else if let Some(н) = аргументы.iter().find(|с| число(с)) {
                Разбор::Отправить(vec![if гдб { format!("delete {}", н) } else { format!("breakpoint delete {}", н) }])
            } else {
                Разбор::Непонятно
            }
        }
        "старт" | "начни" | "начать" => Разбор::Отправить(if гдб {
            vec!["tbreak главная".to_string(), "run".to_string()]
        } else {
            vec!["breakpoint set --name главная --one-shot true".to_string(), запуск_лддб()]
        }),
        "запуск" | "запусти" | "пуск" | "поехали" | "запустить" => Разбор::Отправить(vec![if гдб { "run".to_string() } else { запуск_лддб() }]),
        "дальше" | "продолжить" | "продолжай" | "вперёд" | "вперед" => команды("continue", "continue"),
        "шаг" | "шагни" => команды("next", "thread step-over"),
        "внутрь" | "зайти" | "зайди" => команды("step", "thread step-in"),
        "наружу" | "выйди" | "вылезти" => команды("finish", "thread step-out"),
        "где" | "стек" | "путь" | "цепочка" => команды("backtrace", "thread backtrace"),
        "вверх" => команды("up", "up"),
        "вниз" => команды("down", "down"),
        "код" | "строки" | "исходник" => команды("list", "source list"),
        "переменные" | "локальные" => Разбор::Отправить(if гдб {
            vec!["info args".to_string(), "info locals".to_string()]
        } else {
            vec!["frame variable --depth 2".to_string()]
        }),
        "значение" | "покажи" | "печать" | "чему" | "что" => {
            let выражение: String = остаток_строки
                .replace("равно ", "")
                .trim_start_matches("такое ")
                .to_string();
            if выражение.is_empty() {
                return Разбор::Непонятно;
            }
            Разбор::Отправить(vec![if гдб { format!("print {}", выражение) } else { format!("expression -- {}", выражение) }])
        }
        "присвоить" | "пусть" | "измени" | "изменить" => {
            if остаток_строки.is_empty() || !остаток_строки.contains('=') {
                return Разбор::Непонятно;
            }
            Разбор::Отправить(vec![if гдб { format!("set var {}", остаток_строки) } else { format!("expression -- {}", остаток_строки) }])
        }
        "наблюдать" | "следи" | "наблюдай" => {
            if остаток_строки.is_empty() {
                return Разбор::Непонятно;
            }
            Разбор::Отправить(vec![if гдб { format!("watch {}", остаток_строки) } else { format!("watchpoint set variable {}", остаток_строки) }])
        }
        _ => Разбор::Непонятно,
    }
}

/// Переводит строку ответа движка на русский. None — строку не показываем.
fn перевести(строка: &str) -> Option<String> {
    let с = строка.trim_end_matches(&['\r', '\n'][..]);
    let с = с.strip_prefix("(gdb) ").or_else(|| с.strip_prefix("(lldb) ")).unwrap_or(с);
    if с.is_empty() {
        return Some(String::new());
    }
    if с.starts_with("[Thread debugging")
        || с.starts_with("Using host libthread_db")
        || с.starts_with("Starting program")
        || с.starts_with("warning: Error disabling address space randomization")
        || с.starts_with("Reading symbols")
        || с.starts_with("Current executable set to")
        || с.starts_with("(lldb) target create")
        || с.starts_with("Process ") && с.contains(" launched:")
        || с.starts_with("[New Thread") || с.starts_with("[Thread ") && с.contains("exited")
        || с.starts_with("Download failed")
        || с.starts_with("target create")
        || с.starts_with("Target ") && с.contains(" stopped.")
        || с.contains("dyld`") || с.contains("libdyld") || с.contains("libc.so") || с.contains("`_start") || с.contains("__libc_start")
        || с.starts_with("This GDB supports auto-downloading")
        || с.starts_with("Enable debuginfod")
        || с.starts_with("Debuginfod has been")
        || с.starts_with("Debuginfod ")
    {
        return None;
    }
    let mut с = с.to_string();
    // остановки
    if let Some(р) = с.strip_prefix("Breakpoint ") {
        if let Some((номер, дальше)) = р.split_once(" at ") {
            if let Some((_, место)) = дальше.split_once(": file ") {
                let место = место.replace(", line ", ", строка ").trim_end_matches('.').to_string();
                return Some(format!("Остановка {}: файл {}", номер, место));
            }
        }
        if let Some((номер, место)) = р.split_once(", ") {
            if номер.chars().all(|ч| ч.is_ascii_digit()) {
                return Some(format!("Остановились (остановка {}): {}", номер, место.replace(" at ", ", файл ")));
            }
        }
    }
    if let Some(р) = с.strip_prefix("Temporary breakpoint ") {
        if let Some((_, место)) = р.split_once(", ") {
            return Some(format!("Остановились в начале: {}", место.replace(" at ", ", файл ")));
        }
        return None;
    }
    if с.starts_with("Continuing.") {
        return Some("Продолжаем.".to_string());
    }
    if let Some(р) = с.strip_prefix("Run till exit from ") {
        return Some(format!("Выходим из функции: {}", р.replace(" at ", ", файл ")));
    }
    if с.starts_with("[Inferior ") && с.contains("exited normally") {
        return Some("Программа завершилась.".to_string());
    }
    if с.starts_with("[Inferior ") && с.contains("exited with code") {
        let код = с.rsplit("code ").next().unwrap_or("").trim_end_matches(']');
        return Some(format!("Программа завершилась с кодом {}.", код));
    }
    if с.starts_with("Process ") && с.contains(" exited with status = ") {
        let код = с.rsplit("= ").next().unwrap_or("").split_whitespace().next().unwrap_or("");
        return Some(if код == "0" { "Программа завершилась.".to_string() } else { format!("Программа завершилась с кодом {}.", код) });
    }
    if с.starts_with("Process ") && с.contains(" stopped") {
        return None;
    }
    if с.contains("stop reason = breakpoint") || с.contains("stop reason = step over") || с.contains("stop reason = step in") || с.contains("stop reason = step out") {
        let mut с = с.clone();
        for ключ in [", queue = '", ", name = '"] {
            if let Some(п) = с.find(ключ) {
                if let Some(к) = с[п + ключ.len()..].find('\'') {
                    с = format!("{}{}", &с[..п], &с[п + ключ.len() + к + 1..]);
                }
            }
        }
        return Some(с.replace("* thread", "  поток").replace("stop reason = ", "причина: ").replace("breakpoint", "остановка").replace("step over", "шаг").replace("step in", "внутрь").replace("step out", "наружу"));
    }
    if с.starts_with("The program is not being run") || с.contains("No process") || с.contains("invalid process") || с.contains("There is no process") || с.contains("is not being run") {
        return Some("Программа не запущена. Скажите «запуск» или «старт».".to_string());
    }
    if с.starts_with("No symbol \"") {
        let имя = с.split('"').nth(1).unwrap_or("");
        return Some(format!("Нет переменной «{}» в этом месте. Скажите «переменные», чтобы увидеть, какие есть.", имя));
    }
    if с.starts_with("No frame selected") || с.starts_with("No stack") {
        return Some("Программа не запущена: стека нет.".to_string());
    }
    if с.starts_with("No locals.") {
        return Some("Здесь нет переменных.".to_string());
    }
    if с.starts_with("No arguments.") {
        return Some("У функции нет параметров.".to_string());
    }
    if с.starts_with("No breakpoints or watchpoints") {
        return Some("Остановок нет.".to_string());
    }
    if с.starts_with("Value returned is ") {
        let знач = с.rsplit("= ").next().unwrap_or("");
        return Some(format!("Вернулось: {}", знач));
    }
    if с.contains(" breakpoint ") && с.contains(" in ") && с.contains(" at ") && с.chars().next().map_or(false, |ч| ч.is_ascii_digit()) {
        let номер = с.split_whitespace().next().unwrap_or("");
        let место = с.split(" in ").nth(1).unwrap_or("").replace(" at ", "  ");
        return Some(format!("  {}  остановка в {}", номер, место));
    }
    if с.starts_with("Num ") && с.contains("Disp") {
        return None;
    }
    if с.starts_with("Initial frame selected; you cannot go down") {
        return Some("Ниже спускаться некуда.".to_string());
    }
    if с.starts_with("Initial frame selected; you cannot go up") || с.starts_with("Initial frame") {
        return Some("Выше подниматься некуда.".to_string());
    }
    if с.starts_with("Hardware watchpoint ") {
        return Some(с.replace("Hardware watchpoint", "Наблюдение"));
    }
    if с.starts_with("Hardware watchpoint") || с.starts_with("Watchpoint ") {
        return Some(с.replace("Watchpoint", "Наблюдение"));
    }
    if с == "Old value = " || с.starts_with("Old value =") {
        return Some(с.replace("Old value =", "Было:"));
    }
    if с.starts_with("New value =") {
        return Some(с.replace("New value =", "Стало:"));
    }
    // «0x… in главная () at файл:7» после выхода из функции
    if с.starts_with("0x") && с.contains(" in ") {
        let после = с.split(" in ").nth(1).unwrap_or("");
        return Some(format!("Вернулись в {}", после.replace(" at ", ", файл ")));
    }
    // lldb
    if с.contains("Process must be launched") || с.contains("requires a process which is currently stopped") {
        return Some("Программа не запущена. Скажите «запуск» или «старт».".to_string());
    }
    if с.starts_with("Process ") && с.contains(" resuming") {
        return None;
    }
    if let Some(р) = с.strip_prefix("Return value: ") {
        let знач = р.rsplit(" = ").next().unwrap_or(р);
        return Some(format!("Вернулось: {}", знач));
    }
    if let Some(р) = с.strip_prefix("Breakpoint ") {
        if let Some((номер, дальше)) = р.split_once(": where = ") {
            let место = дальше.split(", address").next().unwrap_or(дальше);
            return Some(format!("Остановка {}: {}", номер, место.replace(" at ", ", файл ")));
        }
    }
    if let Some(р) = с.strip_prefix("-> ") {
        if let Some((номер, текст)) = р.split_once('\t') {
            if число(номер.trim()) {
                return Some(format!("{:>4} ▶ {}", номер.trim(), текст.trim_start_matches(' ')));
            }
        }
    }
    if let Some(р) = с.trim_start().strip_prefix("* frame #").or_else(|| с.trim_start().strip_prefix("frame #")) {
        return Some(format!("#{}", р.replace(" at ", ", файл ")));
    }
    if с.starts_with('(') && с.contains(") $") {
        if let Some((_, знач)) = с.split_once(" = ") {
            return Some(знач.replace("true", "да").replace("false", "нет"));
        }
    }
    // «#1  0x… in главная () at файл:9» → «#1  главная (), файл файл:9»
    if с.starts_with('#') {
        let mut т = с.clone();
        if let Some(п) = т.find(" 0x") {
            if let Some(к) = т[п..].find(" in ") {
                т = format!("{}{}", &т[..п], &т[п + к + 3..]);
            }
        }
        return Some(т.replace(" at ", ", файл "));
    }
    // «$1 = 5» → «5»
    if с.starts_with('$') {
        if let Some((_, знач)) = с.split_once(" = ") {
            с = знач.to_string();
        }
    }
    // «5\tтекст строки» → «   5 │ текст строки»
    if let Some((номер, текст)) = с.split_once('\t') {
        if число(номер.trim()) {
            return Some(format!("{:>4} │ {}", номер.trim(), текст));
        }
    }
    // типы и значения
    let с = с
        .replace("(long)", "(целое)")
        .replace("(int)", "(целое32)")
        .replace("(double)", "(дробное)")
        .replace("(float)", "(дробное32)")
        .replace("(bool)", "(верно)")
        .replace(" = true", " = да")
        .replace(" = false", " = нет");
    if с == "true" {
        return Some("да".to_string());
    }
    if с == "false" {
        return Some("нет".to_string());
    }
    Some(с)
}

fn читать_поток<Р: Read + Send + 'static>(поток: Р, готово: Sender<()>) {
    thread::spawn(move || {
        let mut чтец = BufReader::new(поток);
        let mut буфер = Vec::new();
        loop {
            буфер.clear();
            match чтец.read_until(b'\n', &mut буфер) {
                Ok(0) | Err(_) => break,
                Ok(_) => {
                    let строка = String::from_utf8_lossy(&буфер).to_string();
                    if строка.contains(МЕТКА) {
                        // эхо самой команды («platform shell echo …») меткой конца не считается
                        if !строка.contains("echo ") {
                            let _ = готово.send(());
                        }
                        continue;
                    }
                    let чистая = строка.trim_end_matches(&['\r', '\n'][..]).trim_start_matches("(null)").trim_start_matches("(lldb) ").trim_start().to_string();
                    if ЭХО.lock().map(|э| э.iter().any(|к| *к == чистая)).unwrap_or(false) {
                        continue;
                    }
                    if ТИХО.load(std::sync::atomic::Ordering::Relaxed) {
                        continue;
                    }
                    if let Some(р) = перевести(&чистая) {
                        if !(р.is_empty() && строка.trim().is_empty()) {
                            println!("{}", р);
                        }
                    }
                }
            }
        }
    });
}

fn собрать(файл: &str) -> String {
    let вывод = Command::new(соседняя_программа("запустить"))
        .arg(файл)
        .arg("-g")
        .arg("-c")
        .output()
        .unwrap_or_else(|е| ошибка(&format!("не удалось запустить компилятор «запустить»: {}", е)));
    let текст = format!("{}{}", String::from_utf8_lossy(&вывод.stdout), String::from_utf8_lossy(&вывод.stderr));
    if !вывод.status.success() {
        eprintln!("{}", текст.trim_end());
        ошибка("программа не собралась, отлаживать пока нечего");
    }
    for строка in текст.lines() {
        if let Some(р) = строка.strip_prefix("Готово: ") {
            return р.trim().to_string();
        }
    }
    ошибка("компилятор не сообщил, где лежит собранная программа")
}

fn main() {
    let аргументы: Vec<String> = std::env::args().skip(1).collect();
    if аргументы.is_empty() || аргументы[0] == "--помощь" || аргументы[0] == "-h" {
        println!("Использование: отладчик программа.код [аргументы программы]\nПосле входа скажите «помощь», чтобы увидеть команды.");
        return;
    }
    let файл_кода = &аргументы[0];
    if !std::path::Path::new(файл_кода).exists() {
        ошибка(&format!("файл «{}» не найден", файл_кода));
    }
    let исполняемый = собрать(файл_кода);
    let имя_файла = std::path::Path::new(файл_кода).file_name().map(|н| н.to_string_lossy().to_string()).unwrap_or_else(|| файл_кода.clone());

    let выбор = std::env::var("СФЕРА_ДВИЖОК").unwrap_or_default();
    let (движок, программа) = if выбор != "lldb" && есть_программа("gdb") {
        (Движок::Гдб, "gdb")
    } else if есть_программа("lldb") {
        (Движок::Лддб, "lldb")
    } else if есть_программа("lldb-18") {
        (Движок::Лддб, "lldb-18")
    } else {
        ошибка("нужен gdb или lldb: поставьте один из них (на macOS lldb идёт вместе с Xcode Command Line Tools, на Linux — пакет gdb)");
    };

    let mut команда = Command::new(программа);
    match движок {
        Движок::Гдб => {
            команда.args(["-q", "-nx", "--args"]).arg(&исполняемый).args(&аргументы[1..]);
        }
        Движок::Лддб => {
            команда.args(["--no-lldbinit", "--", &исполняемый]).args(&аргументы[1..]);
        }
    }
    let mut ребёнок = команда
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap_or_else(|е| ошибка(&format!("не удалось запустить {}: {}", программа, е)));
    let mut вход = ребёнок.stdin.take().unwrap();
    let (отправитель, получатель) = channel();
    читать_поток(ребёнок.stdout.take().unwrap(), отправитель.clone());
    читать_поток(ребёнок.stderr.take().unwrap(), отправитель);

    let метка = |в: &mut std::process::ChildStdin| {
        let _ = match движок {
            Движок::Гдб => writeln!(в, "echo {}\\n", МЕТКА),
            Движок::Лддб => writeln!(в, "platform shell echo {}", МЕТКА),
        };
        if let Ok(mut э) = ЭХО.lock() {
            э.push(format!("echo {}\\n", МЕТКА));
            э.push(format!("platform shell echo {}", МЕТКА));
        }
        let _ = в.flush();
    };
    let послать = |в: &mut std::process::ChildStdin, команда: &str| {
        if let Ok(mut э) = ЭХО.lock() {
            э.push(команда.to_string());
        }
        let _ = writeln!(в, "{}", команда);
        let _ = в.flush();
    };

    // Настройка движка: тихо, без вопросов; программа пишет прямо в наш терминал
    let mut настройка = vec![];
    match движок {
        Движок::Гдб => {
            настройка.push("set prompt".to_string());
            настройка.push("set confirm off".to_string());
            настройка.push("set pagination off".to_string());
            настройка.push("set width 0".to_string());
            настройка.push("set debuginfod enabled off".to_string());
            настройка.push("set host-charset UTF-8".to_string());
            настройка.push("set charset UTF-8".to_string());
            if есть_терминал() {
                настройка.push("set inferior-tty /dev/tty".to_string());
            }
        }
        Движок::Лддб => {
            настройка.push("settings set auto-confirm true".to_string());
            настройка.push("script lldb.debugger.SetAsync(False)".to_string());
            настройка.push("settings set prompt \" \"".to_string());
        }
    }
    for к in &настройка {
        послать(&mut вход, к);
    }
    метка(&mut вход);
    let _ = получатель.recv();

    println!("Отладчик «Сферы»: {} (движок: {}). Скажите «помощь», чтобы увидеть команды.", имя_файла, программа);
    let стандартный_вход = std::io::stdin();
    loop {
        print!("(сфера) ");
        let _ = std::io::stdout().flush();
        let mut строка = String::new();
        match стандартный_вход.lock().read_line(&mut строка) {
            Ok(0) | Err(_) => break,
            Ok(_) => {}
        }
        match разобрать(&строка, движок, &имя_файла) {
            Разбор::Выход => break,
            Разбор::Справка => println!("{}", СПРАВКА),
            Разбор::Непонятно => println!("Не понимаю «{}». Скажите «помощь».", строка.trim()),
            Разбор::Отправить(список) => {
                for к in список {
                    послать(&mut вход, &к);
                    метка(&mut вход);
                    if получатель.recv().is_err() {
                        println!("Отладчик завершился.");
                        return;
                    }
                }
            }
        }
    }
    ТИХО.store(true, std::sync::atomic::Ordering::Relaxed);
    послать(&mut вход, if движок == Движок::Гдб { "kill" } else { "process kill" });
    послать(&mut вход, "quit");
    drop(вход);
    let _ = ребёнок.wait();
}

/* pthread_win.c — НАЙДЕНО РЕАЛЬНОЙ ПРОВЕРКОЙ НА WINDOWS: codegen.rs
 * безусловно объявляет и вызывает pthread_create/pthread_join/
 * pthread_mutex_* и pthread_cond_* в обёртке main КАЖДОЙ собранной
 * программы — даже такой простой, как "привет.код", которая вообще не
 * использует потоки (см. комментарий в codegen.rs у инициализации
 * sfera_детерм_мьютекс/sfera_детерм_cond: "безусловно, как и у
 * argc/argv — дешёво, безвредно, даже если программа ни разу не
 * использует 'детерминировано'"). На Linux/macOS это работает само —
 * там pthread — часть системной libc. На чистом Windows (MSVC) такой
 * библиотеки нет вообще, отсюда "unresolved external symbol
 * pthread_mutex_init" при линковке через обычный clang/link.exe.
 *
 * Этот файл — маленькая, самодостаточная реализация ТОЛЬКО тех
 * pthread-функций, которые реально вызывает codegen.rs (см. список
 * add_function в src/codegen.rs), через настоящие примитивы Win32
 * (CreateThread, CRITICAL_SECTION, CONDITION_VARIABLE) — не сторонняя
 * библиотека (ни MinGW winpthreads, ни pthreads4w), чтобы не добавлять
 * внешнюю зависимость для установки на Windows.
 *
 * Совместимость размеров: codegen.rs резервирует 128 байт под
 * pthread_mutex_t и 128 байт под pthread_cond_t (см. комментарий
 * "запас ради переносимости" там же) — этого с большим запасом
 * достаточно для CRITICAL_SECTION (40 байт на x64) и CONDITION_VARIABLE
 * (8 байт на x64). "pthread_t" в codegen.rs — это ОДНО значение
 * размером с указатель (alloca байт_указатель, см.
 * "буфер_id_потока") — ровно под HANDLE.
 *
 * Собирается установить-windows.ps1 один раз в pthread_win.o и
 * подключается компилятором автоматически при финальной линковке
 * КАЖДОЙ программы на Сфере — см. main.rs, найти_pthread_win_объектник
 * и слинковать_исполняемый_файл.
 */

#include <winsock2.h>
#include <windows.h>
#include <shellapi.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>
#include <direct.h>

/* По issue #3 (Windows 10 LTSC, MSVC 14.29): codegen.rs вызывает snprintf
 * напрямую, а в UCRT это не отдельный символ, а inline-обёртка в
 * <stdio.h> — без этой библиотеки линковка падает с LNK2019. В
 * legacy_stdio_definitions.lib есть готовый символ snprintf. clang её по
 * умолчанию не подключает, поэтому просим линковщика через директиву
 * объектного файла. */
#ifdef _WIN32
#pragma comment(lib, "legacy_stdio_definitions")
#pragma comment(lib, "shell32")
#endif

/* Строки Сферы — UTF-8, printf выводит байты как есть, а консоль русской
 * Windows по умолчанию в CP866 — получалась "псевдографика". Переключаем
 * консоль на UTF-8 до main() и возвращаем прежние кодовые страницы при
 * выходе, чтобы не менять настройки консоли для других программ. */
static UINT sfera_старая_cp_вывода = 0;
static UINT sfera_старая_cp_ввода = 0;

static void sfera_вернуть_кодовые_страницы(void) {
    if (sfera_старая_cp_вывода) SetConsoleOutputCP(sfera_старая_cp_вывода);
    if (sfera_старая_cp_ввода) SetConsoleCP(sfera_старая_cp_ввода);
}

static void __attribute__((constructor)) sfera_консоль_utf8(void) {
    sfera_старая_cp_вывода = GetConsoleOutputCP();
    sfera_старая_cp_ввода = GetConsoleCP();
    SetConsoleOutputCP(CP_UTF8);
    SetConsoleCP(CP_UTF8);
    atexit(sfera_вернуть_кодовые_страницы);
}

static char* sfera_пустая_строка_utf8(void) {
    char* пустая = (char*)malloc(1);
    if (пустая) пустая[0] = '\0';
    return пустая;
}

char* sfera_получить_имя_исполняемого_файла_utf8(void) {
    int argc_w = 0;
    /* Командная строка Windows приходит в UTF-16: так кириллица в имени
     * программы не превращается в вопросительные знаки. */
    wchar_t** argv_w = CommandLineToArgvW(GetCommandLineW(), &argc_w);

    if (!argv_w || argc_w <= 0 || !argv_w[0]) {
        if (argv_w) LocalFree(argv_w);
        return sfera_пустая_строка_utf8();
    }

    int len = WideCharToMultiByte(CP_UTF8, 0, argv_w[0], -1, NULL, 0, NULL, NULL);
    char* utf8 = (char*)malloc(len > 0 ? (size_t)len : 1);
    if (!utf8) {
        LocalFree(argv_w);
        return sfera_пустая_строка_utf8();
    }
    if (len > 0) {
        WideCharToMultiByte(CP_UTF8, 0, argv_w[0], -1, utf8, len, NULL, NULL);
    } else {
        utf8[0] = '\0';
    }

    LocalFree(argv_w);
    return utf8;
}

/* Заполняет argc и argv строками в UTF-8. Память живёт до конца процесса. */
void sfera_сохранить_аргументы_utf8(int* argc_out, char*** argv_out) {
    int argc_w = 0;
    wchar_t** argv_w = CommandLineToArgvW(GetCommandLineW(), &argc_w);
    if (!argv_w || argc_w < 0) {
        if (argv_w) LocalFree(argv_w);
        if (argc_out) *argc_out = 0;
        if (argv_out) *argv_out = NULL;
        return;
    }
    char** argv_utf8 = (char**)malloc(((size_t)argc_w + 1) * sizeof(char*));
    if (!argv_utf8) {
        LocalFree(argv_w);
        if (argc_out) *argc_out = 0;
        if (argv_out) *argv_out = NULL;
        return;
    }
    for (int i = 0; i < argc_w; i++) {
        int len = WideCharToMultiByte(CP_UTF8, 0, argv_w[i], -1, NULL, 0, NULL, NULL);
        char* utf8 = (char*)malloc(len > 0 ? (size_t)len : 1);
        if (!utf8) {
            utf8 = (char*)malloc(1);
            if (utf8) utf8[0] = '\0';
        } else if (len > 0) {
            WideCharToMultiByte(CP_UTF8, 0, argv_w[i], -1, utf8, len, NULL, NULL);
        } else {
            utf8[0] = '\0';
        }
        argv_utf8[i] = utf8;
    }
    argv_utf8[argc_w] = NULL;
    LocalFree(argv_w);
    if (argc_out) *argc_out = argc_w;
    if (argv_out) *argv_out = argv_utf8;
}

typedef void *(*sfera_функция_потока)(void *);

struct sfera_старт_потока {
    sfera_функция_потока функция;
    void *аргумент;
};

/* CreateThread ожидает "DWORD (WINAPI*)(LPVOID)", а codegen.rs
 * генерирует функции потока как "i8* (i8*)" (как и весь остальной FFI
 * в проекте — единая модель "непрозрачного указателя"). Эта маленькая
 * функция-переходник — единственное место, где приходится примирить
 * два разных соглашения о возвращаемом значении: результат настоящей
 * функции потока осознанно отбрасывается (как и раньше, на
 * Linux/macOS — pthread_join тоже вызывается с retval = NULL, язык
 * сейчас не пробрасывает результат потока наружу). */
static DWORD WINAPI sfera_переходник_потока(LPVOID параметр) {
    struct sfera_старт_потока *старт = (struct sfera_старт_потока *)параметр;
    sfera_функция_потока функция = старт->функция;
    void *аргумент = старт->аргумент;
    free(старт);
    функция(аргумент);
    return 0;
}

int pthread_create(void **thread, void *attr, sfera_функция_потока start_routine, void *arg) {
    (void)attr;
    struct sfera_старт_потока *старт = (struct sfera_старт_потока *)malloc(sizeof(*старт));
    if (!старт) {
        return 1;
    }
    старт->функция = start_routine;
    старт->аргумент = arg;
    HANDLE поток = CreateThread(NULL, 0, sfera_переходник_потока, старт, 0, NULL);
    if (поток == NULL) {
        free(старт);
        return 1;
    }
    *thread = (void *)поток;
    return 0;
}

int pthread_join(void *thread, void **retval) {
    (void)retval;
    HANDLE поток = (HANDLE)thread;
    WaitForSingleObject(поток, INFINITE);
    CloseHandle(поток);
    return 0;
}

int pthread_mutex_init(void *m, void *attr) {
    (void)attr;
    InitializeCriticalSection((CRITICAL_SECTION *)m);
    return 0;
}

int pthread_mutex_lock(void *m) {
    EnterCriticalSection((CRITICAL_SECTION *)m);
    return 0;
}

int pthread_mutex_unlock(void *m) {
    LeaveCriticalSection((CRITICAL_SECTION *)m);
    return 0;
}

int pthread_mutex_destroy(void *m) {
    DeleteCriticalSection((CRITICAL_SECTION *)m);
    return 0;
}

int pthread_cond_init(void *c, void *attr) {
    (void)attr;
    InitializeConditionVariable((CONDITION_VARIABLE *)c);
    return 0;
}

int pthread_cond_signal(void *c) {
    WakeConditionVariable((CONDITION_VARIABLE *)c);
    return 0;
}

int pthread_cond_broadcast(void *c) {
    WakeAllConditionVariable((CONDITION_VARIABLE *)c);
    return 0;
}

int pthread_cond_wait(void *c, void *m) {
    SleepConditionVariableCS((CONDITION_VARIABLE *)c, (CRITICAL_SECTION *)m, INFINITE);
    return 0;
}

/* Настоящие Win32 condition variables не требуют явного освобождения
 * ресурсов (в отличие от CRITICAL_SECTION) — безопасный no-op, но
 * функция всё равно должна существовать, раз codegen.rs её вызывает
 * (канал<T>.освободить()). */
/* clock_gettime: codegen.rs вызывает её для монотонного времени и для
 * случайной соли (хеш, игровой токен). В Windows (UCRT) такой функции нет —
 * без неё линковка падала с "undefined symbol: clock_gettime".
 * Часы: 0 — реальное время (CLOCK_REALTIME), остальные — монотонное
 * (CLOCK_MONOTONIC == 1). Структура timespec — два 64-битных числа:
 * секунды и наносекунды, как ждёт codegen.rs (16 байт). */
int clock_gettime(int часы, void *результат) {
    long long *поля = (long long *)результат;
    if (часы == 0) {
        FILETIME ft;
        unsigned long long т;
        GetSystemTimePreciseAsFileTime(&ft);
        т = ((unsigned long long)ft.dwHighDateTime << 32) | ft.dwLowDateTime;
        т -= 116444736000000000ULL; /* от 1601 к 1970 году, в долях по 100 нс */
        поля[0] = (long long)(т / 10000000ULL);
        поля[1] = (long long)((т % 10000000ULL) * 100ULL);
    } else {
        LARGE_INTEGER частота, счёт;
        QueryPerformanceFrequency(&частота);
        QueryPerformanceCounter(&счёт);
        поля[0] = счёт.QuadPart / частота.QuadPart;
        поля[1] = (long long)(((счёт.QuadPart % частота.QuadPart) * 1000000000LL) / частота.QuadPart);
    }
    return 0;
}

int pthread_cond_destroy(void *c) {
    (void)c;
    return 0;
}

/* ====================== Сокеты (Winsock) ======================
 *
 * сайт/сеть.код написан на POSIX-сокетах. На Windows те же функции живут
 * в ws2_32, но: (1) перед первым вызовом нужен WSAStartup; (2) SOCKET там
 * — 64-битный беззнаковый дескриптор, а закрывается он closesocket, не
 * close; (3) send/recv принимают и возвращают int, а не ssize_t. Чтобы
 * Сфера-код оставался одним на все платформы, сеть.код объявляет внешние
 * функции с ДВУМЯ именами ("как "send", "sfera_win_send"") — на Windows
 * компилятор берёт второе, то есть функции ниже. Дескрипторы в Сфере —
 * целое32: на практике хэндлы сокетов Windows небольшие, а
 * INVALID_SOCKET (~0) превращается в -1, как и ожидает код.
 */

static void __attribute__((constructor)) sfera_инициализация_сокетов(void) {
    WSADATA данные;
    WSAStartup(MAKEWORD(2, 2), &данные);
}

#define SFERA_СОКЕТ(x) ((SOCKET)(INT_PTR)(x))

int sfera_win_socket(int домен, int тип, int протокол) {
    return (int)socket(домен, тип, протокол);
}

int sfera_win_connect(int s, const char *адрес, int размер) {
    return connect(SFERA_СОКЕТ(s), (const struct sockaddr *)адрес, размер);
}

int sfera_win_bind(int s, const char *адрес, int размер) {
    return bind(SFERA_СОКЕТ(s), (const struct sockaddr *)адрес, размер);
}

int sfera_win_listen(int s, int очередь) {
    return listen(SFERA_СОКЕТ(s), очередь);
}

int sfera_win_accept(int s, char *адрес_клиента, char *размер_адреса) {
    return (int)accept(SFERA_СОКЕТ(s), (struct sockaddr *)адрес_клиента, (int *)размер_адреса);
}

long long sfera_win_send(int s, const char *буфер, long long размер, int флаги) {
    if (размер > 0x7fffffff) размер = 0x7fffffff;
    return send(SFERA_СОКЕТ(s), буфер, (int)размер, флаги);
}

long long sfera_win_recv(int s, char *буфер, long long размер, int флаги) {
    if (размер > 0x7fffffff) размер = 0x7fffffff;
    return recv(SFERA_СОКЕТ(s), буфер, (int)размер, флаги);
}

long long sfera_win_sendto(int s, const char *буфер, long long размер, int флаги, const char *адрес, int размер_адреса) {
    if (размер > 0x7fffffff) размер = 0x7fffffff;
    return sendto(SFERA_СОКЕТ(s), буфер, (int)размер, флаги, (const struct sockaddr *)адрес, размер_адреса);
}

long long sfera_win_recvfrom(int s, char *буфер, long long размер, int флаги, char *адрес, char *размер_адреса) {
    if (размер > 0x7fffffff) размер = 0x7fffffff;
    return recvfrom(SFERA_СОКЕТ(s), буфер, (int)размер, флаги, (struct sockaddr *)адрес, (int *)размер_адреса);
}

/* Запись опроса в Сфере — 8 байт (сокет 4, события 2, результат 2), а WSAPOLLFD в Windows
 * шире (сокет 8 байт), поэтому переносим записи по одной туда и обратно. Не больше 16 записей. */
int sfera_win_poll(char *записи, long long число, int миллисекунды) {
    WSAPOLLFD окна[16];
    int п;
    if (число < 0 || число > 16) return -1;
    for (п = 0; п < число; п++) {
        int сокет = *(int *)(записи + п * 8);
        окна[п].fd = (SOCKET)(INT_PTR)сокет;
        окна[п].events = *(short *)(записи + п * 8 + 4);
        окна[п].revents = 0;
    }
    int итог = WSAPoll(окна, (ULONG)число, миллисекунды);
    for (п = 0; п < число; п++) {
        *(short *)(записи + п * 8 + 6) = окна[п].revents;
    }
    return итог;
}

int sfera_win_close(int s) {
    return closesocket(SFERA_СОКЕТ(s));
}

/* Константы SOL_SOCKET/SO_REUSEADDR у Windows другие, и смысл SO_REUSEADDR
 * другой (разрешает занять порт чужого процесса). Windows и так позволяет
 * заново занять порт после остановки сервера — поэтому это no-op. */
int sfera_win_setsockopt(int s, int уровень, int опция, const char *значение, int размер) {
    (void)s; (void)уровень; (void)опция; (void)значение; (void)размер;
    return 0;
}

int sfera_win_htons(int значение) {
    return (int)htons((u_short)значение);
}


/* ------------------------------------------------------------------------
 * Файловые функции с путями в UTF-8 (кириллица в путях).
 *
 * Обычные fopen/rename/remove/mkdir в Windows принимают только ANSI-кодировку, и
 * кириллический путь в UTF-8 они не открывают. Компилятор при нативной сборке под
 * Windows переименовывает встроенные вызовы fopen и rename в sfera_win_fopen и
 * sfera_win_rename (см. Кодогенератор::применить_имена_windows), а стандартная
 * библиотека файлы.код ссылается на sfera_win_remove и sfera_win_mkdir. Путь
 * переводится из UTF-8 в UTF-16; если он не является корректным UTF-8 — берётся
 * обычная ANSI-функция (поведение как раньше).
 * ---------------------------------------------------------------------- */

#define SFERA_WIN_ПУТЬ 4096

static int sfera_win_в_wide(const char *с, wchar_t *вых, int ёмкость) {
    return MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, с, -1, вых, ёмкость);
}

FILE *sfera_win_fopen(const char *путь, const char *режим) {
    wchar_t wп[SFERA_WIN_ПУТЬ];
    wchar_t wр[16];
    if (sfera_win_в_wide(путь, wп, SFERA_WIN_ПУТЬ) == 0 || sfera_win_в_wide(режим, wр, 16) == 0) {
        return fopen(путь, режим);
    }
    return _wfopen(wп, wр);
}

/* Как rename() в POSIX: если новый файл уже существует, он заменяется. */
int sfera_win_rename(const char *старый, const char *новый) {
    wchar_t wс[SFERA_WIN_ПУТЬ];
    wchar_t wн[SFERA_WIN_ПУТЬ];
    if (sfera_win_в_wide(старый, wс, SFERA_WIN_ПУТЬ) == 0 || sfera_win_в_wide(новый, wн, SFERA_WIN_ПУТЬ) == 0) {
        return rename(старый, новый);
    }
    return MoveFileExW(wс, wн, MOVEFILE_REPLACE_EXISTING) ? 0 : -1;
}

/* Как remove() в POSIX: удаляет и файл, и пустую папку (в Windows для папок нужен _wrmdir). */
int sfera_win_remove(const char *путь) {
    wchar_t wп[SFERA_WIN_ПУТЬ];
    if (sfera_win_в_wide(путь, wп, SFERA_WIN_ПУТЬ) == 0) {
        DWORD атрибуты = GetFileAttributesA(путь);
        if (атрибуты != INVALID_FILE_ATTRIBUTES && (атрибуты & FILE_ATTRIBUTE_DIRECTORY)) {
            return _rmdir(путь);
        }
        return remove(путь);
    }
    DWORD атрибуты_w = GetFileAttributesW(wп);
    if (атрибуты_w != INVALID_FILE_ATTRIBUTES && (атрибуты_w & FILE_ATTRIBUTE_DIRECTORY)) {
        return _wrmdir(wп);
    }
    return _wremove(wп);
}

/* Второй аргумент (права доступа) в Windows не нужен — принимается ради одинаковой сигнатуры с POSIX mkdir. */
int sfera_win_mkdir(const char *путь, int права) {
    wchar_t wп[SFERA_WIN_ПУТЬ];
    (void)права;
    if (sfera_win_в_wide(путь, wп, SFERA_WIN_ПУТЬ) == 0) {
        return _mkdir(путь);
    }
    return _wmkdir(wп);
}

/* ------------------------------------------------------------------------
 * UTF-8 команды и прямой запуск программ (без cmd.exe).
 *
 * system() и _wsystem() передают командную строку в cmd.exe. Обычный
 * system(const char*) на Windows сначала переводит UTF-8 байты в ANSI
 * (CP_ACP) — кириллица в пути и аргументах превращается в кракозябры.
 * _wsystem принимает уже UTF-16, поэтому используем его, предварительно
 * переключив кодовую страницу консоли на UTF-8. Для программ, которым
 * оболочка не нужна, есть отдельный прямой запуск через CreateProcessW.
 * ---------------------------------------------------------------------- */

static wchar_t *sfera_win_utf8_в_wide_выделить(const char *текст) {
    size_t длина;
    size_t ёмкость;
    wchar_t *широкий;
    if (!текст) return NULL;
    длина = strlen(текст);
    ёмкость = длина + 1;
    широкий = (wchar_t *)malloc(ёмкость * sizeof(wchar_t));
    if (!широкий) return NULL;
    if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, текст, -1, широкий, (int)ёмкость) == 0) {
        if (MultiByteToWideChar(CP_ACP, 0, текст, -1, широкий, (int)ёмкость) == 0) {
            free(широкий);
            return NULL;
        }
    }
    return широкий;
}

int sfera_win_system_utf8(const char *команда) {
    wchar_t *широкая = sfera_win_utf8_в_wide_выделить(команда);
    wchar_t *с_кодовой_страницей;
    size_t длина;
    int итог;
    if (!широкая) return -1;
    длина = wcslen(широкая);
    с_кодовой_страницей = (wchar_t *)malloc((длина + 32) * sizeof(wchar_t));
    if (!с_кодовой_страницей) {
        free(широкая);
        return -1;
    }
    _snwprintf(с_кодовой_страницей, длина + 32, L"chcp 65001>nul & %ls", широкая);
    с_кодовой_страницей[длина + 31] = L'\0';
    итог = _wsystem(с_кодовой_страницей);
    free(с_кодовой_страницей);
    free(широкая);
    return итог;
}

typedef struct SferaWinDir {
    HANDLE handle;
    WIN32_FIND_DATAW данные;
    int первый;
    char имя_utf8[4096];
} SferaWinDir;

void *sfera_win_opendir_utf8(const char *путь) {
    wchar_t широкий[SFERA_WIN_ПУТЬ];
    wchar_t маска[SFERA_WIN_ПУТЬ + 4];
    SferaWinDir *состояние;
    HANDLE поиск;
    size_t длина;
    if (!путь || sfera_win_в_wide(путь, широкий, SFERA_WIN_ПУТЬ) == 0) return NULL;
    длина = wcslen(широкий);
    while (длина > 1 && (широкий[длина - 1] == L'\\' || широкий[длина - 1] == L'/')) {
        широкий[длина - 1] = L'\0';
        длина = длина - 1;
    }
    if (_snwprintf(маска, SFERA_WIN_ПУТЬ + 3, L"%ls\\*", широкий) < 0) return NULL;
    маска[SFERA_WIN_ПУТЬ + 3] = L'\0';
    состояние = (SferaWinDir *)malloc(sizeof(SferaWinDir));
    if (!состояние) return NULL;
    поиск = FindFirstFileW(маска, &состояние->данные);
    if (поиск == INVALID_HANDLE_VALUE) {
        free(состояние);
        return NULL;
    }
    состояние->handle = поиск;
    состояние->первый = 1;
    состояние->имя_utf8[0] = '\0';
    return (void *)состояние;
}

char *sfera_win_readdir_utf8(void *указатель) {
    SferaWinDir *состояние = (SferaWinDir *)указатель;
    if (!состояние) return NULL;
    for (;;) {
        if (состояние->первый) {
            состояние->первый = 0;
        } else if (!FindNextFileW(состояние->handle, &состояние->данные)) {
            return NULL;
        }
        if (WideCharToMultiByte(CP_UTF8, 0, состояние->данные.cFileName, -1,
                                состояние->имя_utf8, (int)sizeof(состояние->имя_utf8), NULL, NULL) == 0) {
            continue;
        }
        return состояние->имя_utf8;
    }
}

int sfera_win_closedir_utf8(void *указатель) {
    SferaWinDir *состояние = (SferaWinDir *)указатель;
    if (!состояние) return -1;
    if (состояние->handle != INVALID_HANDLE_VALUE) FindClose(состояние->handle);
    free(состояние);
    return 0;
}

static int sfera_win_дописать_w(wchar_t **буфер, size_t *длина, size_t *ёмкость,
                                const wchar_t *часть, size_t количество) {
    size_t нужная = *длина + количество + 1;
    if (нужная > *ёмкость) {
        size_t новая = *ёмкость ? *ёмкость : 64;
        wchar_t *больший;
        while (новая < нужная) новая = новая * 2;
        больший = (wchar_t *)realloc(*буфер, новая * sizeof(wchar_t));
        if (!больший) return 0;
        *буфер = больший;
        *ёмкость = новая;
    }
    if (количество) memcpy(*буфер + *длина, часть, количество * sizeof(wchar_t));
    *длина = *длина + количество;
    (*буфер)[*длина] = L'\0';
    return 1;
}

static int sfera_win_дописать_аргумент(wchar_t **буфер, size_t *длина, size_t *ёмкость,
                                       const wchar_t *аргумент) {
    int нужны_кавычки = !аргумент[0];
    const wchar_t *п;
    size_t слэшей = 0;
    size_t i;
    for (п = аргумент; *п; ++п) {
        if (*п == L' ' || *п == L'\t' || *п == L'"' || *п == L'\n' || *п == L'\v') {
            нужны_кавычки = 1;
            break;
        }
    }
    if (!нужны_кавычки) {
        return sfera_win_дописать_w(буфер, длина, ёмкость, аргумент, wcslen(аргумент));
    }
    if (!sfera_win_дописать_w(буфер, длина, ёмкость, L"\"", 1)) return 0;
    for (п = аргумент; ; ++п) {
        if (*п == L'\\') {
            слэшей = слэшей + 1;
            continue;
        }
        if (*п == L'"') {
            for (i = 0; i < слэшей * 2 + 1; ++i) {
                if (!sfera_win_дописать_w(буфер, длина, ёмкость, L"\\", 1)) return 0;
            }
            if (!sfera_win_дописать_w(буфер, длина, ёмкость, L"\"", 1)) return 0;
            слэшей = 0;
            continue;
        }
        if (*п == L'\0') {
            for (i = 0; i < слэшей * 2; ++i) {
                if (!sfera_win_дописать_w(буфер, длина, ёмкость, L"\\", 1)) return 0;
            }
            break;
        }
        for (i = 0; i < слэшей; ++i) {
            if (!sfera_win_дописать_w(буфер, длина, ёмкость, L"\\", 1)) return 0;
        }
        слэшей = 0;
        if (!sfera_win_дописать_w(буфер, длина, ёмкость, п, 1)) return 0;
    }
    return sfera_win_дописать_w(буфер, длина, ёмкость, L"\"", 1);
}

int sfera_win_run_program_utf8(char **argv) {
    wchar_t *программа;
    wchar_t *командная_строка = NULL;
    size_t длина = 0;
    size_t ёмкость = 0;
    STARTUPINFOW старт;
    PROCESS_INFORMATION процесс;
    DWORD код = 0;
    int i;
    if (!argv || !argv[0]) return -1;
    программа = sfera_win_utf8_в_wide_выделить(argv[0]);
    if (!программа) return -1;
    if (!sfera_win_дописать_w(&командная_строка, &длина, &ёмкость, программа, wcslen(программа))) {
        free(программа);
        return -1;
    }
    for (i = 1; argv[i]; ++i) {
        wchar_t *аргумент = sfera_win_utf8_в_wide_выделить(argv[i]);
        if (!аргумент) {
            free(командная_строка);
            free(программа);
            return -1;
        }
        if (!sfera_win_дописать_w(&командная_строка, &длина, &ёмкость, L" ", 1) ||
            !sfera_win_дописать_аргумент(&командная_строка, &длина, &ёмкость, аргумент)) {
            free(аргумент);
            free(командная_строка);
            free(программа);
            return -1;
        }
        free(аргумент);
    }
    memset(&старт, 0, sizeof(старт));
    memset(&процесс, 0, sizeof(процесс));
    старт.cb = sizeof(старт);
    if (!CreateProcessW(программа, командная_строка, NULL, NULL, TRUE, 0, NULL, NULL, &старт, &процесс)) {
        free(командная_строка);
        free(программа);
        return -1;
    }
    WaitForSingleObject(процесс.hProcess, INFINITE);
    GetExitCodeProcess(процесс.hProcess, &код);
    CloseHandle(процесс.hThread);
    CloseHandle(процесс.hProcess);
    free(командная_строка);
    free(программа);
    return (int)код;
}

// ИгровойКлиент.cs — подключение Unity к игровому серверу на Сфере.
// Положите файл в Assets/, повесьте компонент на любой объект сцены и укажите адрес сервера.
// ⚠️ Честно: эту версию мы писали без Unity под рукой и в редакторе не запускали;
// запросы к самому серверу проверены curl-ом (examples/игры_сервер/проверка.sh).
// Пароль идёт открытым текстом, поэтому для настоящей игры ставьте сервер за HTTPS.
//
// Пример из своего скрипта:
//   var к = FindObjectOfType<ИгровойКлиент>();
//   StartCoroutine(к.Вход("Аня", "секрет123", ок => { ... }));
//   StartCoroutine(к.Рекорд("основная", 1200, лучший => { ... }));
using System;
using System.Collections;
using UnityEngine;
using UnityEngine.Networking;

public class ИгровойКлиент : MonoBehaviour
{
    [Tooltip("Например: http://89.111.170.234:9000")]
    public string Адрес = "http://127.0.0.1:9000";

    public string Токен { get; private set; } = "";

    [Serializable] class Ответ { public bool успешно; public string сообщение; public string токен; public string данные; public int лучший; public bool новое; }
    [Serializable] public class Строка { public string имя; public int очки; }
    [Serializable] class Лидеры { public bool успешно; public Строка[] лучшие; }
    [Serializable] class Список { public bool успешно; public string[] список; }

    IEnumerator Отправить(UnityWebRequest запрос, Action<string> готово)
    {
        yield return запрос.SendWebRequest();
        // Сервер отвечает JSON и при ошибках (коды 400, 401, 404), поэтому тело читаем всегда.
        готово(запрос.downloadHandler != null ? запрос.downloadHandler.text : "");
        запрос.Dispose();
    }

    IEnumerator Отправить(string путь, WWWForm форма, Action<string> готово)
    {
        yield return Отправить(UnityWebRequest.Post(Адрес + путь, форма), готово);
    }

    IEnumerator Получить(string путь, Action<string> готово)
    {
        yield return Отправить(UnityWebRequest.Get(Адрес + путь), готово);
    }

    static string Ф(string значение) => UnityWebRequest.EscapeURL(значение);

    public IEnumerator Регистрация(string имя, string пароль, Action<bool, string> готово)
    {
        var ф = new WWWForm(); ф.AddField("имя", имя); ф.AddField("пароль", пароль);
        yield return Отправить("/игра/регистрация", ф, т => ВойтиПоОтвету(т, готово));
    }

    public IEnumerator Вход(string имя, string пароль, Action<bool, string> готово)
    {
        var ф = new WWWForm(); ф.AddField("имя", имя); ф.AddField("пароль", пароль);
        yield return Отправить("/игра/вход", ф, т => ВойтиПоОтвету(т, готово));
    }

    void ВойтиПоОтвету(string текст, Action<bool, string> готово)
    {
        var о = Разобрать<Ответ>(текст);
        if (о != null && о.успешно) Токен = о.токен;
        готово(о != null && о.успешно, о?.сообщение ?? "нет ответа от сервера");
    }

    public IEnumerator Сохранить(string слот, string данные, Action<bool> готово)
    {
        var ф = new WWWForm(); ф.AddField("токен", Токен); ф.AddField("слот", слот); ф.AddField("данные", данные);
        yield return Отправить("/игра/сохранить", ф, т => готово(Разобрать<Ответ>(т)?.успешно == true));
    }

    public IEnumerator Загрузить(string слот, Action<bool, string> готово)
    {
        yield return Получить($"/игра/загрузить?токен={Ф(Токен)}&слот={Ф(слот)}", т =>
        {
            var о = Разобрать<Ответ>(т);
            готово(о?.успешно == true, о?.данные);
        });
    }

    public IEnumerator Рекорд(string таблица, int очки, Action<int> готово)
    {
        var ф = new WWWForm(); ф.AddField("токен", Токен); ф.AddField("таблица", таблица); ф.AddField("очки", очки);
        yield return Отправить("/игра/рекорд", ф, т => готово(Разобрать<Ответ>(т)?.лучший ?? -1));
    }

    public IEnumerator ТаблицаЛидеров(string таблица, int сколько, Action<Строка[]> готово)
    {
        yield return Получить($"/игра/лидеры?таблица={Ф(таблица)}&сколько={сколько}", т =>
            готово(Разобрать<Лидеры>(т)?.лучшие ?? new Строка[0]));
    }

    public IEnumerator Достижение(string название, Action<bool> новое)
    {
        var ф = new WWWForm(); ф.AddField("токен", Токен); ф.AddField("название", название);
        yield return Отправить("/игра/достижение", ф, т => новое(Разобрать<Ответ>(т)?.новое == true));
    }

    public IEnumerator Достижения(Action<string[]> готово)
    {
        yield return Получить($"/игра/достижения?токен={Ф(Токен)}", т =>
            готово(Разобрать<Список>(т)?.список ?? new string[0]));
    }

    static T Разобрать<T>(string json) where T : class
    {
        try { return JsonUtility.FromJson<T>(json); } catch { return null; }
    }
}

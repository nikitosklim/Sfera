// КликерИгра.cs — простая онлайн-игра: вход, кнопка «Клик!», таблица лучших и общая комната.
// Повесьте на пустой объект сцены. Рядом должны лежать ИгровойКлиент.cs, КомнатыКлиент.cs
// (из examples/игры_сервер) и компонент ИгровойКлиент на том же объекте.
using System;
using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Networking;

[RequireComponent(typeof(ИгровойКлиент))]
public class КликерИгра : MonoBehaviour
{
    // Куда подключаться (меняется в Инспекторе).
    public string АдресКомнат = "127.0.0.1";
    public int ПортКомнат = 9001;
    public string Комната = "кликеры";

    // Ответы наших адресов. Имена полей совпадают с ЗОС, который шлёт сервер.
    [Serializable] class ОтветКлика { public bool успешно; public string сообщение; public int всего; }
    [Serializable] class СтрокаЛучших { public string имя; public int всего; }
    [Serializable] class ОтветЛучших { public bool успешно; public СтрокаЛучших[] лучшие; }

    ИгровойКлиент клиент;
    КомнатыСеть сеть;

    string имя = "Аня";
    string пароль = "секрет123";
    bool вошли;
    string статус = "Введите имя и пароль";
    int всего;
    float следующееОбновление;
    string[] таблица = new string[0];
    readonly List<string> лента = new List<string>();

    void Awake()
    {
        клиент = GetComponent<ИгровойКлиент>();
    }

    // ---------- вход ----------

    void ПослеВхода(bool ок, string сообщение)
    {
        статус = ок ? "Вы вошли как " + имя : "Не вошли: " + сообщение;
        if (!ок) return;
        вошли = true;
        StartCoroutine(ЗагрузитьТаблицу());
        ПодключитьКомнату();
    }

    // ---------- наш клик: свой адрес /кликер/клик ----------

    IEnumerator Кликнуть()
    {
        var форма = new WWWForm();
        форма.AddField("токен", клиент.Токен);
        using (var запрос = UnityWebRequest.Post(клиент.Адрес + "/кликер/клик", форма))
        {
            yield return запрос.SendWebRequest();
            var ответ = JsonUtility.FromJson<ОтветКлика>(запрос.downloadHandler.text);
            if (ответ != null && ответ.успешно)
            {
                всего = ответ.всего;
                if (сеть != null && сеть.Подключён) _ = сеть.СказатьВсем("клик|" + всего);
            }
            else
            {
                статус = ответ != null ? ответ.сообщение : "нет ответа от сервера";
            }
        }
    }

    IEnumerator ЗагрузитьТаблицу()
    {
        using (var запрос = UnityWebRequest.Get(клиент.Адрес + "/кликер/лучшие"))
        {
            yield return запрос.SendWebRequest();
            var ответ = JsonUtility.FromJson<ОтветЛучших>(запрос.downloadHandler.text);
            if (ответ == null || !ответ.успешно) yield break;
            var строки = new List<string>();
            foreach (var с in ответ.лучшие) строки.Add(с.имя + ": " + с.всего);
            таблица = строки.ToArray();
        }
    }

    // ---------- комната ----------

    async void ПодключитьКомнату()
    {
        сеть = new КомнатыСеть();
        сеть.ОтПолучено += (кто, данные) => Лента(кто + " → " + данные);
        сеть.Вошёл += кто => Лента("пришёл " + кто);
        сеть.Вышел += кто => Лента("ушёл " + кто);
        сеть.Ошибка += текст => Лента("ошибка комнаты: " + текст);
        try
        {
            await сеть.Подключиться(АдресКомнат, ПортКомнат);
            await сеть.Войти(Комната, клиент.Токен);
        }
        catch (Exception e)
        {
            Лента("не удалось подключить комнату: " + e.Message);
        }
    }

    void Лента(string строка)
    {
        лента.Add(строка);
        if (лента.Count > 8) лента.RemoveAt(0);
    }

    // ---------- каждый кадр ----------

    void Update()
    {
        if (сеть != null) сеть.Обработать();
        if (вошли && Time.time >= следующееОбновление)
        {
            следующееОбновление = Time.time + 3f;
            StartCoroutine(ЗагрузитьТаблицу());
        }
    }

    void OnDestroy()
    {
        if (сеть != null) сеть.Dispose();
    }

    // ---------- экран ----------

    void OnGUI()
    {
        GUI.skin.label.fontSize = 28;
        GUI.skin.button.fontSize = 28;
        GUI.skin.textField.fontSize = 28;
        GUILayout.BeginArea(new Rect(20, 20, Screen.width - 40, Screen.height - 40));
        GUILayout.Label(статус);
        if (!вошли)
        {
            имя = GUILayout.TextField(имя);
            пароль = GUILayout.PasswordField(пароль, '*');
            if (GUILayout.Button("Войти")) StartCoroutine(клиент.Вход(имя, пароль, ПослеВхода));
            if (GUILayout.Button("Создать аккаунт")) StartCoroutine(клиент.Регистрация(имя, пароль, ПослеВхода));
        }
        else
        {
            GUILayout.Label("Ваши клики: " + всего);
            if (GUILayout.Button("Клик!", GUILayout.Height(120))) StartCoroutine(Кликнуть());
            GUILayout.Label("Лучшие:");
            foreach (var строка in таблица) GUILayout.Label(строка);
            GUILayout.Label("Комната «" + Комната + "»:");
            foreach (var строка in лента) GUILayout.Label(строка);
        }
        GUILayout.EndArea();
    }
}

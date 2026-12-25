// КомнатыТест.cs — самая простая проверка связи с сервером комнат: повесьте на пустой объект сцены
// (рядом с КомнатыКлиент.cs), соберите на телефон — и всё видно прямо на экране.
// Что делает: заходит в комнату под случайным именем, 5 раз в секунду шлёт свою позицию (куб ездит по
// кругу), рисует остальных игроков кубиками и пишет на экране журнал: кто вошёл, кто вышел, какие
// сообщения пришли. Запустите на двух устройствах (или редактор + телефон) — на каждом появится куб второго.
// ⚠️ Честно: в самом Юнити не запускалось; нужны КомнатыКлиент.cs и сервер комнат (мультиплеер_пример).
using System;
using System.Collections.Generic;
using System.Globalization;
using UnityEngine;

public class КомнатыТест : MonoBehaviour
{
    public string Адрес = "127.0.0.1";
    public int Порт = 9001;
    public string Комната = "проба";

    КомнатыСеть сеть;
    string имя; // задаётся в Start: Юнити запрещает Random.Range в инициализаторе поля
    readonly List<string> журнал = new List<string>();
    readonly Dictionary<string, Transform> чужие = new Dictionary<string, Transform>();
    Transform мой;
    float следующая;
    string состояние = "подключаемся…";
    bool вошли; // свою позицию шлём только после входа в комнату, иначе сервер ответит «сначала войдите в комнату»

    void Журнал(string с)
    {
        журнал.Add(с);
        if (журнал.Count > 12) журнал.RemoveAt(0);
        Debug.Log("[КомнатыТест] " + с);
    }

    Transform Кубик(Color цвет)
    {
        var к = GameObject.CreatePrimitive(PrimitiveType.Cube).transform;
        к.GetComponent<Renderer>().material.color = цвет;
        return к;
    }

    async void Start()
    {
        имя = "игрок" + UnityEngine.Random.Range(100, 999);
        мой = Кубик(Color.green);
        сеть = new КомнатыСеть();
        сеть.ВКомнате += кто => Журнал("в комнате: " + (кто.Length == 0 ? "никого" : string.Join(", ", кто)));
        сеть.Вошёл += и => Журнал("вошёл " + и);
        сеть.Вышел += и => { Журнал("вышел " + и); if (чужие.TryGetValue(и, out var к)) { Destroy(к.gameObject); чужие.Remove(и); } };
        сеть.Ошибка += т => Журнал("ошибка: " + т);
        сеть.Отключён += () => { состояние = "отключились"; Журнал("соединение закрыто"); };
        сеть.ОтПолучено += (кто, данные) =>
        {
            // данные: "x;z"
            var ч = данные.Split(';');
            if (ч.Length != 2) return;
            float x = float.Parse(ч[0], CultureInfo.InvariantCulture), z = float.Parse(ч[1], CultureInfo.InvariantCulture);
            if (!чужие.TryGetValue(кто, out var к)) { к = Кубик(Color.red); чужие[кто] = к; }
            к.position = new Vector3(x, 0, z);
        };
        try
        {
            await сеть.Подключиться(Адрес, Порт);
            состояние = "подключены, имя " + имя;
            await сеть.Войти(Комната, имя);
            вошли = true;
        }
        catch (Exception e) { состояние = "не удалось подключиться"; Журнал(e.Message); }
    }

    void Update()
    {
        if (сеть == null) return;
        сеть.Обработать();
        float t = Time.time;
        мой.position = new Vector3(Mathf.Cos(t) * 3, 0, Mathf.Sin(t) * 3);
        if (вошли && сеть.Подключён && Time.time >= следующая)
        {
            следующая = Time.time + 0.2f;
            _ = сеть.СказатьВсем(мой.position.x.ToString("F2", CultureInfo.InvariantCulture) + ";" + мой.position.z.ToString("F2", CultureInfo.InvariantCulture));
        }
    }

    void OnGUI()
    {
        GUI.skin.label.fontSize = 28;
        GUI.Label(new Rect(20, 20, Screen.width - 40, 40), "Комнаты: " + состояние);
        for (int и = 0; и < журнал.Count; и++) GUI.Label(new Rect(20, 70 + и * 36, Screen.width - 40, 36), журнал[и]);
    }

    void OnDestroy() { if (сеть != null) сеть.Dispose(); }
}

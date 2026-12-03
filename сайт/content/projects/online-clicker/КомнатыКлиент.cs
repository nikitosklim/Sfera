// КомнатыКлиент.cs — клиент комнат (мультиплеер на вебсокете) для сервера мультиплеер.код.
// В файле два класса:
//   КомнатыСеть    — вся работа с сетью, без Юнити (проверена настоящим сервером, см. КомнатыПроверка.cs);
//   КомнатыКлиент  — тонкий компонент Юнити: вызывает события на главном потоке.
// Подходит для медленных игр: карточные, пошаговые, чат, лобби. Для шутера берите АренаКлиент (УДП).
//
// Из своего скрипта:
//   var к = FindObjectOfType<КомнатыКлиент>();
//   к.Сеть.ОтПолучено += (кто, данные) => Debug.Log(кто + ": " + данные);
//   к.Сеть.Войти("комната1", токен);       // токен из /игра/вход (без аккаунтов — своё имя)
//   к.Сеть.СказатьВсем("x=10,y=20");
//
// ⚠️ Честно: вебсокет в Юнити через System.Net.WebSockets работает на компьютере и телефоне, но НЕ в
// сборке для браузера (WebGL) — там нужен плагин. Компонент в самом Юнити не запускался;
// КомнатыСеть проверена программой КомнатыПроверка.cs. Без шифрования (ws://): для интернета
// ставьте сервер за прокси с wss://.
using System;
using System.Collections.Concurrent;
using System.Net.WebSockets;
using System.Text;
using System.Threading;
using System.Threading.Tasks;

public class КомнатыСеть : IDisposable
{
    readonly ClientWebSocket сокет = new ClientWebSocket();
    readonly CancellationTokenSource отмена = new CancellationTokenSource();
    readonly ConcurrentQueue<string> входящие = new ConcurrentQueue<string>();
    readonly SemaphoreSlim отправка = new SemaphoreSlim(1, 1);

    public bool Подключён => сокет.State == WebSocketState.Open;
    public string МоёИмя { get; private set; } = "";

    // События вызываются из Обработать() — на том потоке, который его вызвал (в Юнити — главный).
    public event Action<string> Вошёл;                 // имя
    public event Action<string> Вышел;                 // имя
    public event Action<string[]> ВКомнате;            // кто уже в комнате (без вас)
    public event Action<string, string> ОтПолучено;    // имя, данные
    public event Action<string> Ошибка;                // текст ошибки сервера
    public event Action Отключён;

    public async Task Подключиться(string адрес, int порт)
    {
        await сокет.ConnectAsync(new Uri("ws://" + адрес + ":" + порт + "/"), отмена.Token);
        _ = Task.Run(Читать);
    }

    async Task Читать()
    {
        var буфер = new byte[8192];
        var сообщение = new StringBuilder();
        try
        {
            while (сокет.State == WebSocketState.Open)
            {
                var р = await сокет.ReceiveAsync(new ArraySegment<byte>(буфер), отмена.Token);
                if (р.MessageType == WebSocketMessageType.Close) break;
                сообщение.Append(Encoding.UTF8.GetString(буфер, 0, р.Count));
                if (р.EndOfMessage) { входящие.Enqueue(сообщение.ToString()); сообщение.Clear(); }
            }
        }
        catch (Exception) { }
        входящие.Enqueue("\u0001отключён");
    }

    async Task Послать(string текст)
    {
        var б = Encoding.UTF8.GetBytes(текст);
        await отправка.WaitAsync();
        try { await сокет.SendAsync(new ArraySegment<byte>(б), WebSocketMessageType.Text, true, отмена.Token); }
        finally { отправка.Release(); }
    }

    public Task Войти(string комната, string токенИлиИмя) => Послать("войти|" + комната + "|" + токенИлиИмя);
    public Task СказатьВсем(string данные) => Послать("всем|" + данные);
    public Task Выйти() => Послать("выйти");

    // Вызывайте каждый кадр: разбирает всё, что пришло, и вызывает события.
    public void Обработать()
    {
        while (входящие.TryDequeue(out var с))
        {
            if (с == "\u0001отключён") { Отключён?.Invoke(); continue; }
            int а = с.IndexOf('|');
            string команда = а < 0 ? с : с.Substring(0, а);
            string остаток = а < 0 ? "" : с.Substring(а + 1);
            switch (команда)
            {
                case "вы": МоёИмя = остаток; break;
                case "в_комнате": ВКомнате?.Invoke(остаток.Length == 0 ? new string[0] : остаток.Split(',')); break;
                case "вошёл": Вошёл?.Invoke(остаток); break;
                case "вышел": Вышел?.Invoke(остаток); break;
                case "от":
                    int б = остаток.IndexOf('|');
                    if (б >= 0) ОтПолучено?.Invoke(остаток.Substring(0, б), остаток.Substring(б + 1));
                    break;
                case "ошибка": Ошибка?.Invoke(остаток); break;
            }
        }
    }

    public void Dispose()
    {
        отмена.Cancel();
        try { сокет.Dispose(); } catch { }
    }
}

#if UNITY_5_3_OR_NEWER
public class КомнатыКлиент : UnityEngine.MonoBehaviour
{
    [UnityEngine.Tooltip("Например: 89.111.170.234 или 127.0.0.1")]
    public string Адрес = "127.0.0.1";
    public int Порт = 9001;

    public КомнатыСеть Сеть { get; private set; }

    async void OnEnable()
    {
        Сеть = new КомнатыСеть();
        try { await Сеть.Подключиться(Адрес, Порт); }
        catch (Exception e) { UnityEngine.Debug.LogWarning("КомнатыКлиент: не удалось подключиться: " + e.Message); }
    }

    void Update() { if (Сеть != null) Сеть.Обработать(); }

    void OnDisable() { if (Сеть != null) { Сеть.Dispose(); Сеть = null; } }
}
#endif

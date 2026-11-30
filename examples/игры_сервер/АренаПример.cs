// АренаПример.cs — самый простой пример: кубики на арене. Повесьте на тот же объект, что и АренаКлиент.
// Управление: WASD или стрелки — идти, мышь — целиться, левая кнопка — стрелять.
// Камера: сверху (ортографическая), арена 40 × 40 метров. Чужие игроки — красные кубики, вы — зелёный.
// ⚠️ Использует прежнюю систему ввода (Input.GetAxisRaw); если в проекте включена только новая
// «Input System», замените строки с Input на свои. В самом Юнити не запускалось.
using System.Collections.Generic;
using UnityEngine;

[RequireComponent(typeof(АренаКлиент))]
public class АренаПример : MonoBehaviour
{
    АренаКлиент клиент;
    readonly Dictionary<int, Transform> кубики = new Dictionary<int, Transform>();
    Transform мой;

    void Start()
    {
        клиент = GetComponent<АренаКлиент>();
        var камера = Camera.main;
        if (камера != null)
        {
            камера.orthographic = true;
            камера.orthographicSize = 22;
            камера.transform.position = new Vector3(20, 40, -20);
            камера.transform.rotation = Quaternion.Euler(90, 0, 0);
        }
    }

    Transform Кубик(Color цвет)
    {
        var к = GameObject.CreatePrimitive(PrimitiveType.Cube).transform;
        к.localScale = new Vector3(0.8f, 0.8f, 0.8f);
        к.GetComponent<Renderer>().material.color = цвет;
        return к;
    }

    void Update()
    {
        if (!клиент.Играет) return;

        // Ввод. Ось Y арены направлена вниз, поэтому «вверх» на клавиатуре — это минус.
        клиент.Двигаться(new Vector2(Input.GetAxisRaw("Horizontal"), -Input.GetAxisRaw("Vertical")));
        клиент.Стрелять(Input.GetMouseButton(0));
        Vector2 я = клиент.МояПозиция;
        var мышьВМире = Camera.main.ScreenToWorldPoint(Input.mousePosition);
        клиент.Целиться(Mathf.Atan2(-(мышьВМире.z - (-я.y)), мышьВМире.x - я.x));

        // Рисование: арена (x, y вниз) → мир (x, 0, -y).
        var видны = new HashSet<int>();
        foreach (var и in клиент.Игроки)
        {
            if (и.Слот == клиент.МойСлот) continue;
            видны.Add(и.Слот);
            if (!кубики.TryGetValue(и.Слот, out var к)) { к = Кубик(Color.red); кубики[и.Слот] = к; }
            к.gameObject.SetActive(и.Жив);
            к.position = new Vector3(и.X, 0, -и.Y);
        }
        foreach (var слот in new List<int>(кубики.Keys))
            if (!видны.Contains(слот)) { Destroy(кубики[слот].gameObject); кубики.Remove(слот); }

        if (мой == null) мой = Кубик(Color.green);
        мой.gameObject.SetActive(клиент.Сеть.МоёЖив);
        мой.position = new Vector3(я.x, 0, -я.y);
    }
}

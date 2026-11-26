/* Простенький форум: список тем по разделам, тема с ответами, новая тема. Данные берутся с сервера (/форум/…). */
(function () {
  'use strict';
  var корень = document.getElementById('форум');
  if (!корень) return;
  var тело = document.getElementById('форум-тело');
  var навигация = document.getElementById('форум-разделы');
  var строкаСообщения = document.getElementById('форум-сообщение');
  var разделы = [
    ['все', 'Все темы'],
    ['вопросы', 'Вопросы'],
    ['проекты', 'Показать проект'],
    ['идеи', 'Идеи для языка'],
    ['конкурс', 'Конкурс']
  ];
  var названия = {};
  разделы.forEach(function (р) { названия[р[0]] = р[1]; });

  function э(т, к, текст) { var е = document.createElement(т); if (к) е.className = к; if (текст != null) е.textContent = текст; return е; }
  function дата(с) { var н = parseInt(с, 10); return isNaN(н) ? '' : new Date(н * 1000).toLocaleString('ru-RU', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }); }
  function восстановить(т) { return String(т).replace(/\\n/g, '\n'); }
  function сообщить(т, плохо) { строкаСообщения.textContent = т || ''; строкаСообщения.className = 'акк-сообщение' + (т && плохо ? ' ошибка' : ''); }
  function получить(п) { return fetch(п, { headers: { 'X-Sfera': '1' } }).then(function (о) { return о.json().catch(function () { return { ok: false }; }); }); }
  function отправить(п, поля) {
    return fetch(п, { method: 'POST', headers: { 'X-Sfera': '1', 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(поля).toString() })
      .then(function (о) { return о.json().catch(function () { return { ok: false, ошибка: 'Сервер ответил не так, как ожидалось' }; }); });
  }
  function параметры() { return new URLSearchParams(location.search); }
  function перейти(п) { history.pushState(null, '', п); показать(); }

  function ссылка(текст, адрес, класс) {
    var а = э('a', класс, текст); а.href = адрес;
    а.onclick = function (с) { if (с.metaKey || с.ctrlKey || с.shiftKey) return; с.preventDefault(); перейти(адрес); };
    return а;
  }

  function рисоватьРазделы(текущий) {
    навигация.textContent = '';
    разделы.forEach(function (р) {
      var а = ссылка(р[1], р[0] === 'все' ? '/форум' : '/форум?раздел=' + encodeURIComponent(р[0]), 'форум-раздел' + (р[0] === текущий ? ' выбран' : ''));
      навигация.appendChild(а);
    });
  }

  /* ---- список тем ---- */
  function показатьСписок(раздел) {
    рисоватьРазделы(раздел || 'все');
    тело.textContent = '';
    тело.appendChild(э('p', 'muted', 'Загружаем темы…'));
    получить('/форум/темы' + (раздел && раздел !== 'все' ? '?раздел=' + encodeURIComponent(раздел) : '')).then(function (д) {
      тело.textContent = '';
      if (!д || !д.ok) { тело.appendChild(э('p', null, 'Не удалось загрузить темы. Попробуйте обновить страницу.')); return; }
      var шапка = э('div', 'форум-шапка');
      var новая = э('button', 'button', 'Новая тема'); новая.type = 'button';
      новая.onclick = function () {
        if (!д.вошёл) { location.href = '/аккаунт'; return; }
        показатьФорму(раздел && раздел !== 'все' ? раздел : 'вопросы');
      };
      шапка.appendChild(новая);
      if (!д.вошёл) шапка.appendChild(э('span', 'muted', ' Чтобы писать, нужно войти в аккаунт.'));
      тело.appendChild(шапка);
      var темы = д.темы.slice().sort(function (а, б) { return parseInt(б.последнее, 10) - parseInt(а.последнее, 10); });
      if (!темы.length) { тело.appendChild(э('p', 'muted', 'Здесь пока тихо. Начните первую тему.')); return; }
      var список = э('ul', 'форум-темы');
      темы.forEach(function (т) {
        var ли = э('li', 'форум-тема');
        var левая = э('div');
        левая.appendChild(ссылка(т.заголовок, '/форум?тема=' + encodeURIComponent(т.номер), 'форум-заголовок'));
        var мелко = э('div', 'muted форум-мелко', (названия[т.раздел] || т.раздел) + ' · ' + т.автор + ' · ' + дата(т.время) + (т.закрыта === '1' ? ' · закрыта' : ''));
        левая.appendChild(мелко);
        ли.appendChild(левая);
        ли.appendChild(э('div', 'muted форум-ответы', т.ответов + ' ' + слово(т.ответов)));
        список.appendChild(ли);
      });
      тело.appendChild(список);
    });
  }
  function слово(н) {
    var м10 = н % 10, м100 = н % 100;
    if (м10 === 1 && м100 !== 11) return 'ответ';
    if (м10 >= 2 && м10 <= 4 && (м100 < 10 || м100 >= 20)) return 'ответа';
    return 'ответов';
  }

  /* ---- новая тема ---- */
  function показатьФорму(раздел) {
    рисоватьРазделы(раздел);
    тело.textContent = '';
    var форма = э('form', 'форум-форма');
    форма.appendChild(э('h2', null, 'Новая тема'));
    var выбор = э('select'); выбор.setAttribute('aria-label', 'Раздел');
    разделы.slice(1).forEach(function (р) { var о = э('option', null, р[1]); о.value = р[0]; if (р[0] === раздел) о.selected = true; выбор.appendChild(о); });
    var загол = э('input'); загол.type = 'text'; загол.maxLength = 120; загол.placeholder = 'Заголовок'; загол.setAttribute('aria-label', 'Заголовок'); загол.required = true;
    var текст = э('textarea'); текст.rows = 8; текст.maxLength = 3000; текст.placeholder = 'Опишите вопрос или идею'; текст.setAttribute('aria-label', 'Текст'); текст.required = true;
    var кнопки = э('div', 'форум-кнопки');
    var отп = э('button', 'button', 'Опубликовать'); отп.type = 'submit';
    var отм = ссылка('Отмена', раздел ? '/форум?раздел=' + encodeURIComponent(раздел) : '/форум', 'button secondary');
    кнопки.appendChild(отп); кнопки.appendChild(отм);
    [выбор, загол, текст, кнопки].forEach(function (е) { форма.appendChild(е); });
    форма.onsubmit = function (с) {
      с.preventDefault(); отп.disabled = true; сообщить('');
      отправить('/форум/новая', { раздел: выбор.value, заголовок: загол.value, текст: текст.value }).then(function (о) {
        отп.disabled = false;
        if (о.ok) перейти('/форум?тема=' + encodeURIComponent(о.номер)); else сообщить(о.ошибка || 'Не получилось опубликовать', true);
      });
    };
    тело.appendChild(форма);
    загол.focus();
  }

  /* ---- тема ---- */
  function показатьТему(номер) {
    рисоватьРазделы('');
    тело.textContent = '';
    получить('/форум/тема?номер=' + encodeURIComponent(номер)).then(function (д) {
      тело.textContent = '';
      if (!д || !д.ok) { тело.appendChild(э('p', null, 'Такой темы нет. Возможно, её удалили.')); тело.appendChild(ссылка('К списку тем', '/форум')); return; }
      var мод = д.роль === 'модератор' || д.роль === 'админ';
      var т = д.тема;
      тело.appendChild(ссылка('← К списку тем', т.раздел ? '/форум?раздел=' + encodeURIComponent(т.раздел) : '/форум', 'форум-назад'));
      тело.appendChild(э('h2', 'форум-тема-название', т.заголовок));
      тело.appendChild(э('p', 'muted форум-мелко', (названия[т.раздел] || т.раздел) + (т.закрыта === '1' ? ' · тема закрыта' : '')));
      if (мод || д.вошёл === т.автор) {
        var управление = э('p', 'форум-управление');
        if (мод) {
          var зак = э('button', 'button small secondary', т.закрыта === '1' ? 'Открыть тему' : 'Закрыть тему'); зак.type = 'button';
          зак.onclick = function () { отправить('/форум/закрыть', { тема: т.номер, закрыта: т.закрыта === '1' ? '0' : '1' }).then(function (о) { if (о.ok) показатьТему(номер); else сообщить(о.ошибка, true); }); };
          управление.appendChild(зак);
        }
        var уд = э('button', 'button small опасно', 'Удалить тему'); уд.type = 'button';
        уд.onclick = function () {
          if (!confirm('Удалить тему и все ответы? Это нельзя отменить.')) return;
          отправить('/форум/удалить', { тема: т.номер }).then(function (о) { if (о.ok) перейти('/форум'); else сообщить(о.ошибка, true); });
        };
        управление.appendChild(уд);
        тело.appendChild(управление);
      }
      d_сообщения(д, мод, номер);
      if (т.закрыта === '1') { тело.appendChild(э('p', 'muted', 'Тема закрыта: новые ответы не принимаются.')); return; }
      if (!д.вошёл) { var п = э('p'); п.appendChild(document.createTextNode('Чтобы ответить, ')); var в = э('a', null, 'войдите в аккаунт'); в.href = '/аккаунт'; п.appendChild(в); п.appendChild(document.createTextNode('.')); тело.appendChild(п); return; }
      var форма = э('form', 'форум-форма');
      var текст = э('textarea'); текст.rows = 5; текст.maxLength = 3000; текст.placeholder = 'Ваш ответ'; текст.setAttribute('aria-label', 'Ваш ответ'); текст.required = true;
      var отп = э('button', 'button', 'Ответить'); отп.type = 'submit';
      форма.appendChild(текст); форма.appendChild(отп);
      форма.onsubmit = function (с) {
        с.preventDefault(); отп.disabled = true; сообщить('');
        отправить('/форум/ответ', { тема: т.номер, текст: текст.value }).then(function (о) {
          отп.disabled = false;
          if (о.ok) показатьТему(номер); else сообщить(о.ошибка || 'Не получилось отправить', true);
        });
      };
      тело.appendChild(форма);
    });
  }
  function d_сообщения(д, мод, номерТемы) {
    д.сообщения.forEach(function (м, и) {
      var б = э('article', 'форум-сообщение' + (и === 0 ? ' первое' : ''));
      var ш = э('div', 'форум-сообщение-шапка');
      ш.appendChild(э('b', null, м.автор));
      ш.appendChild(э('span', 'muted', ' · ' + дата(м.время)));
      if (и > 0 && (мод || д.вошёл === м.автор)) {
        var у = э('button', 'форум-удалить', 'Удалить'); у.type = 'button';
        у.onclick = function () {
          if (!confirm('Удалить это сообщение?')) return;
          отправить('/форум/удалить', { сообщение: м.номер }).then(function (о) { if (о.ok) показатьТему(номерТемы); else сообщить(о.ошибка, true); });
        };
        ш.appendChild(у);
      }
      б.appendChild(ш);
      б.appendChild(э('div', 'форум-текст', восстановить(м.текст)));
      тело.appendChild(б);
    });
  }

  function показать() {
    сообщить('');
    var п = параметры();
    if (п.get('тема')) { показатьТему(п.get('тема')); return; }
    показатьСписок(п.get('раздел') || 'все');
  }
  window.addEventListener('popstate', показать);
  показать();
})();

/* Форум в виде чата: слева темы, справа переписка. Данные берутся с сервера (/форум/…). */
(function () {
  'use strict';
  var окно = document.getElementById('форум-окно');
  if (!окно) return;
  var список = document.getElementById('форум-список');
  var чат = document.getElementById('форум-чат');
  var выбор = document.getElementById('форум-раздел');
  var кнопкаНовая = document.getElementById('форум-новая');
  var строкаСообщения = document.getElementById('форум-сообщение');
  var разделы = [['все', 'Все темы'], ['вопросы', 'Вопросы'], ['проекты', 'Показать проект'], ['идеи', 'Идеи для языка'], ['конкурс', 'Конкурс']];
  var названия = {};
  разделы.forEach(function (р) { названия[р[0]] = р[1]; });
  var состояние = { раздел: 'все', тема: '', форма: false, вошёл: '', роль: '', темы: [], версия: '' };

  function э(т, к, текст) { var е = document.createElement(т); if (к) е.className = к; if (текст != null) е.textContent = текст; return е; }
  function время(с) { var н = parseInt(с, 10); return isNaN(н) ? '' : new Date(н * 1000).toLocaleString('ru-RU', { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }); }
  function коротко(с) {
    var н = parseInt(с, 10); if (isNaN(н)) return '';
    var д = new Date(н * 1000), сейчас = new Date();
    if (д.toDateString() === сейчас.toDateString()) return д.toLocaleTimeString('ru-RU', { hour: '2-digit', minute: '2-digit' });
    return д.toLocaleDateString('ru-RU', { day: 'numeric', month: 'short' });
  }
  function восстановить(т) { return String(т).replace(/\\n/g, '\n'); }
  function сообщить(т, плохо) { строкаСообщения.textContent = т || ''; строкаСообщения.className = 'акк-сообщение' + (т && плохо ? ' ошибка' : ''); }
  function получить(п) { return fetch(п, { headers: { 'X-Sfera': '1' } }).then(function (о) { return о.json().catch(function () { return { ok: false }; }); }).catch(function () { return { ok: false }; }); }
  function отправить(п, поля) {
    return fetch(п, { method: 'POST', headers: { 'X-Sfera': '1', 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(поля).toString() })
      .then(function (о) { return о.json().catch(function () { return { ok: false, ошибка: 'Сервер ответил не так, как ожидалось' }; }); })
      .catch(function () { return { ok: false, ошибка: 'Нет связи с сервером' }; });
  }
  var цвета = ['#6f8cff', '#38bdf8', '#34d399', '#f59e0b', '#f472b6', '#a78bfa', '#fb7185'];
  function цветИмени(и) { var с = 0; for (var k = 0; k < и.length; k++) с = (с * 31 + и.charCodeAt(k)) % 997; return цвета[с % цвета.length]; }
  function значок(имя) { var з = э('span', 'форум-значок', (имя || '?').charAt(0).toUpperCase()); з.style.background = цветИмени(имя || ''); return з; }

  function адрес() {
    if (состояние.тема) return '/форум?тема=' + encodeURIComponent(состояние.тема);
    return состояние.раздел !== 'все' ? '/форум?раздел=' + encodeURIComponent(состояние.раздел) : '/форум';
  }
  function идти(изменения, заменить) {
    for (var к in изменения) состояние[к] = изменения[к];
    if (заменить) history.replaceState(null, '', адрес()); else history.pushState(null, '', адрес());
    отобразить(true);
  }
  function считать() {
    var п = new URLSearchParams(location.search);
    состояние.тема = п.get('тема') || '';
    состояние.раздел = п.get('раздел') || 'все';
    if (!названия[состояние.раздел]) состояние.раздел = 'все';
    состояние.форма = false;
  }

  /* ---- левая панель ---- */
  function рисоватьСписок() {
    выбор.value = состояние.раздел;
    список.textContent = '';
    var темы = состояние.темы.filter(function (т) { return состояние.раздел === 'все' || т.раздел === состояние.раздел; })
      .sort(function (а, б) { return parseInt(б.последнее, 10) - parseInt(а.последнее, 10); });
    if (!темы.length) { список.appendChild(э('li', 'muted форум-пусто', 'Здесь пока тихо. Начните первую тему.')); return; }
    темы.forEach(function (т) {
      var ли = э('li');
      var а = э('a', 'форум-строка' + (т.номер === состояние.тема ? ' выбрана' : ''));
      а.href = '/форум?тема=' + encodeURIComponent(т.номер);
      а.onclick = function (с) { if (с.metaKey || с.ctrlKey || с.shiftKey) return; с.preventDefault(); идти({ тема: т.номер, форма: false }); };
      а.appendChild(значок(т.автор));
      var текст = э('span', 'форум-строка-текст');
      текст.appendChild(э('span', 'форум-строка-название', (т.закрыта === '1' ? '🔒 ' : '') + т.заголовок));
      текст.appendChild(э('span', 'muted форум-строка-мелко', (названия[т.раздел] || т.раздел) + ' · ' + т.ответов + ' ' + слово(т.ответов)));
      а.appendChild(текст);
      а.appendChild(э('span', 'muted форум-строка-время', коротко(т.последнее)));
      ли.appendChild(а);
      список.appendChild(ли);
    });
  }
  function слово(н) {
    var м10 = н % 10, м100 = н % 100;
    if (м10 === 1 && м100 !== 11) return 'ответ';
    if (м10 >= 2 && м10 <= 4 && (м100 < 10 || м100 >= 20)) return 'ответа';
    return 'ответов';
  }
  function загрузитьСписок() {
    return получить('/форум/темы').then(function (д) {
      if (!д || !д.ok) return;
      состояние.темы = д.темы; состояние.вошёл = д.вошёл; состояние.роль = д.роль;
      рисоватьСписок();
    });
  }

  /* ---- правая панель ---- */
  function назад() {
    var а = э('a', 'форум-назад', '← Темы'); а.href = '/форум';
    а.onclick = function (с) { с.preventDefault(); идти({ тема: '', форма: false }); };
    return а;
  }
  function показатьПусто() {
    окно.classList.remove('открыт-чат');
    чат.textContent = '';
    var п = э('div', 'форум-пусто-чат');
    п.appendChild(э('p', null, 'Выберите тему слева или начните новую.'));
    чат.appendChild(п);
  }
  function показатьФорму() {
    окно.classList.add('открыт-чат');
    чат.textContent = '';
    if (!состояние.вошёл) {
      var п = э('div', 'форум-пусто-чат'); п.appendChild(назад());
      var р = э('p'); р.appendChild(document.createTextNode('Чтобы начать тему, ')); var в = э('a', null, 'войдите в аккаунт'); в.href = '/аккаунт'; р.appendChild(в); р.appendChild(document.createTextNode('.'));
      п.appendChild(р); чат.appendChild(п); return;
    }
    var форма = э('form', 'форум-форма');
    форма.appendChild(назад());
    форма.appendChild(э('h2', null, 'Новая тема'));
    var в2 = э('select'); в2.setAttribute('aria-label', 'Раздел');
    разделы.slice(1).forEach(function (р) { var о = э('option', null, р[1]); о.value = р[0]; if (р[0] === состояние.раздел) о.selected = true; в2.appendChild(о); });
    var загол = э('input'); загол.type = 'text'; загол.maxLength = 120; загол.placeholder = 'Заголовок'; загол.setAttribute('aria-label', 'Заголовок'); загол.required = true;
    var текст = э('textarea'); текст.rows = 8; текст.maxLength = 3000; текст.placeholder = 'Опишите вопрос или идею'; текст.setAttribute('aria-label', 'Текст'); текст.required = true;
    var отп = э('button', 'button', 'Опубликовать'); отп.type = 'submit';
    [в2, загол, текст, отп].forEach(function (е) { форма.appendChild(е); });
    форма.onsubmit = function (с) {
      с.preventDefault(); отп.disabled = true; сообщить('');
      отправить('/форум/новая', { раздел: в2.value, заголовок: загол.value, текст: текст.value }).then(function (о) {
        отп.disabled = false;
        if (о.ok) { загрузитьСписок().then(function () { идти({ тема: о.номер, форма: false }); }); } else сообщить(о.ошибка || 'Не получилось опубликовать', true);
      });
    };
    чат.appendChild(форма);
    загол.focus();
  }

  var областьСообщений = null;
  function показатьТему(номер, тихо) {
    окно.classList.add('открыт-чат');
    получить('/форум/тема?номер=' + encodeURIComponent(номер)).then(function (д) {
      if (состояние.тема !== номер) return;
      if (!д || !д.ok) {
        if (тихо) return;
        чат.textContent = '';
        var п = э('div', 'форум-пусто-чат'); п.appendChild(назад()); п.appendChild(э('p', null, 'Такой темы нет. Возможно, её удалили.'));
        чат.appendChild(п); return;
      }
      состояние.вошёл = д.вошёл; состояние.роль = д.роль;
      var версия = JSON.stringify([д.тема.закрыта, д.сообщения.map(function (м) { return м.номер; })]);
      if (тихо && версия === состояние.версия) return;
      состояние.версия = версия;
      рисоватьТему(д, тихо);
    });
  }

  function рисоватьТему(д, тихо) {
    var т = д.тема;
    var мод = д.роль === 'модератор' || д.роль === 'админ';
    var прежняя = областьСообщений;
    var внизу = !прежняя || (прежняя.scrollHeight - прежняя.scrollTop - прежняя.clientHeight < 60);
    var черновик = чат.querySelector('textarea') ? чат.querySelector('textarea').value : '';
    чат.textContent = '';

    var шапка = э('header', 'форум-чат-шапка');
    шапка.appendChild(назад());
    var заг = э('div', 'форум-чат-название');
    заг.appendChild(э('h2', null, (т.закрыта === '1' ? '🔒 ' : '') + т.заголовок));
    заг.appendChild(э('span', 'muted', (названия[т.раздел] || т.раздел) + ' · начал(а) ' + т.автор));
    шапка.appendChild(заг);
    var действия = э('div', 'форум-чат-действия');
    if (мод) {
      var зак = э('button', 'форум-ссылка-кнопка', т.закрыта === '1' ? 'Открыть' : 'Закрыть'); зак.type = 'button';
      зак.onclick = function () { отправить('/форум/закрыть', { тема: т.номер, закрыта: т.закрыта === '1' ? '0' : '1' }).then(function (о) { if (о.ok) { загрузитьСписок(); показатьТему(т.номер); } else сообщить(о.ошибка, true); }); };
      действия.appendChild(зак);
    }
    if (мод || д.вошёл === т.автор) {
      var уд = э('button', 'форум-ссылка-кнопка опасно', 'Удалить тему'); уд.type = 'button';
      уд.onclick = function () {
        if (!confirm('Удалить тему и все ответы? Это нельзя отменить.')) return;
        отправить('/форум/удалить', { тема: т.номер }).then(function (о) { if (о.ok) { состояние.тема = ''; загрузитьСписок(); идти({ тема: '', форма: false }); } else сообщить(о.ошибка, true); });
      };
      действия.appendChild(уд);
    }
    шапка.appendChild(действия);
    чат.appendChild(шапка);

    var лента = э('div', 'форум-лента');
    д.сообщения.forEach(function (м, и) {
      var с = э('div', 'форум-сообщение');
      с.appendChild(значок(м.автор));
      var тел = э('div', 'форум-сообщение-тело');
      var ш = э('div', 'форум-сообщение-шапка');
      var имя = э('b', null, м.автор); имя.style.color = цветИмени(м.автор);
      ш.appendChild(имя);
      ш.appendChild(э('span', 'muted', время(м.время)));
      if (и > 0 && (мод || д.вошёл === м.автор)) {
        var у = э('button', 'форум-удалить', 'удалить'); у.type = 'button';
        у.onclick = function () {
          if (!confirm('Удалить это сообщение?')) return;
          отправить('/форум/удалить', { сообщение: м.номер }).then(function (о) { if (о.ok) показатьТему(т.номер); else сообщить(о.ошибка, true); });
        };
        ш.appendChild(у);
      }
      тел.appendChild(ш);
      тел.appendChild(э('div', 'форум-текст', восстановить(м.текст)));
      с.appendChild(тел);
      лента.appendChild(с);
    });
    чат.appendChild(лента);
    областьСообщений = лента;

    var низ = э('div', 'форум-ввод');
    if (т.закрыта === '1') {
      низ.appendChild(э('p', 'muted', 'Тема закрыта: новые ответы не принимаются.'));
    } else if (!д.вошёл) {
      var р = э('p', 'muted'); р.appendChild(document.createTextNode('Чтобы ответить, ')); var в = э('a', null, 'войдите в аккаунт'); в.href = '/аккаунт'; р.appendChild(в); р.appendChild(document.createTextNode('.'));
      низ.appendChild(р);
    } else {
      var форма = э('form', 'форум-ответ');
      var поле = э('textarea'); поле.rows = 1; поле.maxLength = 3000; поле.placeholder = 'Написать ответ…'; поле.setAttribute('aria-label', 'Ваш ответ'); поле.value = черновик;
      var отп = э('button', 'button', 'Отправить'); отп.type = 'submit';
      форма.appendChild(поле); форма.appendChild(отп);
      function высота() { поле.style.height = 'auto'; поле.style.height = Math.min(поле.scrollHeight, 160) + 'px'; }
      поле.addEventListener('input', высота);
      поле.addEventListener('keydown', function (с) { if (с.key === 'Enter' && !с.shiftKey && !с.isComposing) { с.preventDefault(); форма.requestSubmit(); } });
      форма.onsubmit = function (с) {
        с.preventDefault();
        if (!поле.value.trim()) return;
        отп.disabled = true; сообщить('');
        отправить('/форум/ответ', { тема: т.номер, текст: поле.value }).then(function (о) {
          отп.disabled = false;
          if (о.ok) { поле.value = ''; состояние.версия = ''; загрузитьСписок(); показатьТему(т.номер); } else сообщить(о.ошибка || 'Не получилось отправить', true);
        });
      };
      низ.appendChild(форма);
      высота();
      if (!тихо) setTimeout(function () { поле.focus({ preventScroll: true }); }, 0);
    }
    чат.appendChild(низ);
    if (внизу) лента.scrollTop = лента.scrollHeight; else if (прежняя) лента.scrollTop = прежняя.scrollTop;
  }

  function отобразить(полностью) {
    сообщить('');
    рисоватьСписок();
    if (состояние.форма) { областьСообщений = null; показатьФорму(); return; }
    if (состояние.тема) { if (полностью) { областьСообщений = null; состояние.версия = ''; } показатьТему(состояние.тема, !полностью); return; }
    областьСообщений = null;
    показатьПусто();
  }

  разделы.forEach(function (р) { var о = э('option', null, р[1]); о.value = р[0]; выбор.appendChild(о); });
  выбор.onchange = function () { идти({ раздел: выбор.value, тема: '', форма: false }); };
  кнопкаНовая.onclick = function () {
    if (!состояние.вошёл) { location.href = '/аккаунт'; return; }
    состояние.тема = ''; состояние.форма = true;
    history.pushState(null, '', '/форум?новая=1');
    отобразить(true);
  };
  window.addEventListener('popstate', function () { считать(); if (new URLSearchParams(location.search).get('новая')) состояние.форма = true; отобразить(true); });
  setInterval(function () {
    if (document.hidden) return;
    загрузитьСписок();
    if (состояние.тема && !состояние.форма) показатьТему(состояние.тема, true);
  }, 8000);

  считать();
  загрузитьСписок().then(function () {
    if (new URLSearchParams(location.search).get('новая')) состояние.форма = true;
    отобразить(true);
  });
})();

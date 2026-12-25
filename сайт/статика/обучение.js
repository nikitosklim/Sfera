// Страница «Обучение»: «Подробнее» в курсах и «Показать все» в группах уроков.
// Без скрипта всё раскрыто (правила в <noscript> в layout.html).
(function () {
  'use strict';
  Array.prototype.forEach.call(document.querySelectorAll('.плейлист-кнопка'), function (к) {
    var курс = к.closest('.курс');
    if (!курс) return;
    var подпись = к.textContent;
    var пункт = к.parentNode;
    var список = пункт.parentNode;
    var первыйДоп = список.querySelector('.доп');
    к.addEventListener('click', function () {
      var раскрыт = курс.classList.toggle('раскрыт');
      if (раскрыт) список.appendChild(пункт); else список.insertBefore(пункт, первыйДоп);
      к.setAttribute('aria-expanded', раскрыт ? 'true' : 'false');
      к.textContent = раскрыт ? 'Свернуть' : подпись;
    });
  });
  Array.prototype.forEach.call(document.querySelectorAll('.показать-все'), function (к) {
    var группа = к.closest('.группа-уроков');
    if (!группа) return;
    var подпись = к.textContent;
    к.addEventListener('click', function () {
      var раскрыта = группа.classList.toggle('раскрыта');
      к.textContent = раскрыта ? 'Свернуть' : подпись;
    });
  });
  // Витрина проектов: два ряда, «Ещё» открывает следующие два ряда.
  Array.prototype.forEach.call(document.querySelectorAll('.витрина-проекты'), function (в) {
    var сетка = в.querySelector('.витрина-сетка');
    var к = в.querySelector('.витрина-ещё');
    if (!сетка || !к) return;
    var карточки = Array.prototype.slice.call(сетка.children);
    var рядов = 2;
    function колонок() {
      var т = getComputedStyle(сетка).gridTemplateColumns;
      return Math.max(1, т.split(' ').filter(Boolean).length);
    }
    function обновить() {
      var видно = колонок() * рядов;
      карточки.forEach(function (к2, i) { к2.classList.toggle('скрыта', i >= видно); });
      к.hidden = видно >= карточки.length;
    }
    к.addEventListener('click', function () { рядов += 2; обновить(); });
    window.addEventListener('resize', обновить);
    обновить();
  });
})();

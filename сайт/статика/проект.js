// Страница проекта: дерево файлов, копирование, скачивание файла и всего проекта одним zip.
(function () {
  'use strict';
  var обозреватель = document.querySelector('.проект-обозреватель');
  if (!обозреватель) return;
  var ссылки = Array.prototype.slice.call(обозреватель.querySelectorAll('.файл-ссылка'));
  var панели = Array.prototype.slice.call(обозреватель.querySelectorAll('.файл-панель'));

  function текстПанели(п) {
    var код = п.querySelector('pre');
    return код ? код.textContent.replace(/\n$/, '') : '';
  }
  function показать(номер) {
    панели.forEach(function (п) { п.hidden = п.getAttribute('data-файл') !== номер; });
    ссылки.forEach(function (с) { с.classList.toggle('выбран', с.getAttribute('data-файл') === номер); });
  }
  ссылки.forEach(function (с) {
    с.addEventListener('click', function () {
      показать(с.getAttribute('data-файл'));
      try { history.replaceState(null, '', '#файл-' + с.getAttribute('data-файл')); } catch (e) {}
      var окно = обозреватель.querySelector('.файлы-панели');
      if (окно && window.innerWidth < 860) окно.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
  });
  var старт = /^#файл-(\d+)$/.exec(location.hash);
  показать(старт ? старт[1] : '0');
  if (старт) обозреватель.scrollIntoView();

  function скопировать(текст) {
    if (navigator.clipboard && window.isSecureContext) return navigator.clipboard.writeText(текст);
    return new Promise(function (ok, err) {
      var поле = document.createElement('textarea');
      поле.value = текст;
      поле.setAttribute('readonly', '');
      поле.style.cssText = 'position:fixed;left:-9999px;top:0';
      document.body.appendChild(поле);
      поле.select();
      try { document.execCommand('copy') ? ok() : err(); } catch (e) { err(e); }
      document.body.removeChild(поле);
    });
  }
  function сохранить(имя, данные, тип) {
    var blob = данные instanceof Blob ? данные : new Blob([данные], { type: тип || 'text/plain;charset=utf-8' });
    var а = document.createElement('a');
    а.href = URL.createObjectURL(blob);
    а.download = имя;
    document.body.appendChild(а);
    а.click();
    document.body.removeChild(а);
    setTimeout(function () { URL.revokeObjectURL(а.href); }, 2000);
  }

  панели.forEach(function (п) {
    var копировать = п.querySelector('.файл-копировать');
    var скачать = п.querySelector('.файл-скачать');
    var путь = п.getAttribute('data-путь') || 'файл.txt';
    if (копировать) {
      var подпись = копировать.textContent;
      копировать.addEventListener('click', function () {
        скопировать(текстПанели(п)).then(function () { копировать.textContent = 'Скопировано'; },
          function () { копировать.textContent = 'Не вышло: выделите код вручную'; })
          .then(function () { setTimeout(function () { копировать.textContent = подпись; }, 1800); });
      });
    }
    if (скачать) {
      скачать.addEventListener('click', function () {
        сохранить(путь.split('/').pop(), текстПанели(п) + '\n');
      });
    }
  });

  // ---- zip без сжатия («store»): имена в UTF-8, чтобы русские папки и файлы открывались правильно
  var таблицаCRC = null;
  function crc32(байты) {
    if (!таблицаCRC) {
      таблицаCRC = new Uint32Array(256);
      for (var n = 0; n < 256; n++) {
        var c = n;
        for (var k = 0; k < 8; k++) c = (c & 1) ? (0xEDB88320 ^ (c >>> 1)) : (c >>> 1);
        таблицаCRC[n] = c >>> 0;
      }
    }
    var к = 0xFFFFFFFF;
    for (var i = 0; i < байты.length; i++) к = таблицаCRC[(к ^ байты[i]) & 0xFF] ^ (к >>> 8);
    return (к ^ 0xFFFFFFFF) >>> 0;
  }
  function собратьZip(файлы) {
    var кодер = new TextEncoder();
    var части = [];
    var центр = [];
    var смещение = 0;
    function u16(v) { return [v & 255, (v >>> 8) & 255]; }
    function u32(v) { return [v & 255, (v >>> 8) & 255, (v >>> 16) & 255, (v >>> 24) & 255]; }
    var сейчас = new Date();
    var время = (сейчас.getHours() << 11) | (сейчас.getMinutes() << 5) | (сейчас.getSeconds() >> 1);
    var дата = ((сейчас.getFullYear() - 1980) << 9) | ((сейчас.getMonth() + 1) << 5) | сейчас.getDate();
    файлы.forEach(function (ф) {
      var имя = кодер.encode(ф.путь);
      var данные = кодер.encode(ф.текст);
      var сумма = crc32(данные);
      var заголовок = new Uint8Array([].concat(
        u32(0x04034b50), u16(20), u16(0x0800), u16(0), u16(время), u16(дата),
        u32(сумма), u32(данные.length), u32(данные.length), u16(имя.length), u16(0)));
      части.push(заголовок, имя, данные);
      центр.push(new Uint8Array([].concat(
        u32(0x02014b50), u16(20), u16(20), u16(0x0800), u16(0), u16(время), u16(дата),
        u32(сумма), u32(данные.length), u32(данные.length), u16(имя.length), u16(0), u16(0), u16(0), u16(0), u32(0), u32(смещение))), имя);
      смещение += заголовок.length + имя.length + данные.length;
    });
    var размерЦентра = 0;
    центр.forEach(function (ч) { размерЦентра += ч.length; });
    var конец = new Uint8Array([].concat(
      u32(0x06054b50), u16(0), u16(0), u16(файлы.length), u16(файлы.length), u32(размерЦентра), u32(смещение), u16(0)));
    return new Blob(части.concat(центр, [конец]), { type: 'application/zip' });
  }
  var кнопкаZip = document.querySelector('.проект-zip');
  if (кнопкаZip) {
    кнопкаZip.addEventListener('click', function () {
      var имяПроекта = кнопкаZip.getAttribute('data-проект') || 'проект';
      var файлы = панели.map(function (п) {
        return { путь: имяПроекта + '/' + (п.getAttribute('data-путь') || 'файл.txt'), текст: текстПанели(п) + '\n' };
      });
      сохранить(имяПроекта + '.zip', собратьZip(файлы));
    });
  }
})();

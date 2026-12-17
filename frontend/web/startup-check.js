// Runs before the app starts: Flutter's rendering engine needs WebGL. Without it (or if
// the app fails to start in time), shows a notice instead of a blank page.
// A separate file (not an inline <script>): the Content-Security-Policy only allows
// scripts served by the server itself.
(function () {
  'use strict';

  var START_TIMEOUT_MS = 25000;
  var pt = !/^en\b/i.test(navigator.language || '');
  // Page language (WCAG 3.1.1): screen readers use it for pronunciation.
  document.documentElement.lang = pt ? 'pt' : 'en';
  var TEXT = pt
    ? {
        title: 'Este browser não consegue mostrar o Meu Cloud',
        noWebgl:
          'O Meu Cloud precisa de aceleração gráfica (WebGL) e este browser não a tem ' +
          'disponível. Isto acontece em computadores mais antigos ou com a aceleração ' +
          'desligada.',
        slow: 'O Meu Cloud não arrancou. O browser pode não suportar a aceleração gráfica de ' +
          'que a app precisa (WebGL).',
        tips: [
          'Experimenta o Google Chrome, o Microsoft Edge ou o Firefox (funcionam mesmo sem ' +
            'placa gráfica compatível).',
          'Confirma que a aceleração por hardware está ligada nas definições do browser.',
          'No telemóvel, usa a app Meu Cloud.',
        ],
        retry: 'Tentar outra vez',
      }
    : {
        title: "This browser can't show Meu Cloud",
        noWebgl:
          'Meu Cloud needs graphics acceleration (WebGL) and this browser does not have it ' +
          'available. This happens on older computers or with acceleration turned off.',
        slow: "Meu Cloud didn't start. The browser may not support the graphics acceleration " +
          'the app needs (WebGL).',
        tips: [
          'Try Google Chrome, Microsoft Edge or Firefox (they work even without a ' +
            'compatible graphics card).',
          "Make sure hardware acceleration is turned on in the browser's settings.",
          'On a phone, use the Meu Cloud app.',
        ],
        retry: 'Try again',
      };

  function hasWebGL() {
    try {
      var canvas = document.createElement('canvas');
      return Boolean(canvas.getContext('webgl2') || canvas.getContext('webgl'));
    } catch (e) {
      return false;
    }
  }

  function started() {
    return Boolean(document.querySelector('flutter-view, flt-glass-pane'));
  }

  var shown = false;
  function showWarning(reason) {
    if (shown) return null;
    shown = true;
    var box = document.createElement('div');
    box.id = 'startup-warning';
    box.setAttribute('role', 'alert');
    box.style.cssText =
      'position:fixed;inset:0;display:flex;align-items:center;justify-content:center;' +
      'background:#121318;color:#e3e2e9;font:16px/1.5 system-ui,-apple-system,Segoe UI,' +
      'Roboto,sans-serif;padding:24px;z-index:2147483647';
    var card = document.createElement('div');
    card.style.cssText = 'max-width:520px';
    var h = document.createElement('h1');
    h.textContent = TEXT.title;
    h.style.cssText = 'font-size:22px;font-weight:500;margin:0 0 12px';
    var p = document.createElement('p');
    p.textContent = reason;
    var ul = document.createElement('ul');
    ul.style.cssText = 'padding-left:20px';
    TEXT.tips.forEach(function (tip) {
      var li = document.createElement('li');
      li.textContent = tip;
      ul.appendChild(li);
    });
    var button = document.createElement('button');
    button.textContent = TEXT.retry;
    button.style.cssText =
      'margin-top:8px;padding:10px 24px;border:0;border-radius:20px;background:#bac3ff;' +
      'color:#1f2a60;font:inherit;cursor:pointer';
    button.addEventListener('click', function () {
      location.reload();
    });
    card.appendChild(h);
    card.appendChild(p);
    card.appendChild(ul);
    card.appendChild(button);
    box.appendChild(card);
    document.body.appendChild(box);
    return box;
  }

  function run() {
    if (!hasWebGL()) {
      showWarning(TEXT.noWebgl);
      return; // don't even load the app: it would only show a blank page
    }
    // WebGL is available (or the browser claims so): start the app and check it shows up in time.
    var script = document.createElement('script');
    script.src = 'flutter_bootstrap.js';
    script.async = true;
    document.body.appendChild(script);
    setTimeout(function () {
      if (started()) return;
      var box = showWarning(TEXT.slow);
      if (!box) return;
      // On a slow connection the app may still finish loading: then the notice is removed.
      var timer = setInterval(function () {
        if (!started()) return;
        clearInterval(timer);
        if (box.parentNode) box.parentNode.removeChild(box);
      }, 1000);
    }, START_TIMEOUT_MS);
  }

  if (document.body) run();
  else document.addEventListener('DOMContentLoaded', run);
})();

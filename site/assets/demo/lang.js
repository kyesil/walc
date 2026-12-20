// Turkish and English: the English text is in the page, the Turkish in data-tr and data-tr-<attribute>.
// A plain script that runs before the modules; they read <html lang> and the "langchange" event.
(function () {
  var html = document.documentElement;
  var texts = [].slice.call(document.querySelectorAll('[data-tr]')).map(function (e) { return [e, e.innerHTML, e.dataset.tr]; });
  var attrs = [];
  ['alt', 'aria-label', 'content'].forEach(function (a) {
    document.querySelectorAll('[data-tr-' + a + ']').forEach(function (e) { attrs.push([e, a, e.getAttribute(a), e.getAttribute('data-tr-' + a)]); });
  });
  var pics = [].slice.call(document.querySelectorAll('picture source, picture img')).map(function (e) {
    var a = e.tagName === 'IMG' ? 'src' : 'srcset';
    return [e, a, e.getAttribute(a)];
  });
  function set(lang, first) {
    var tr = lang === 'tr';
    html.lang = lang;
    if (first && !tr) return;
    texts.forEach(function (x) { x[0].innerHTML = tr ? x[2] : x[1]; });
    attrs.forEach(function (x) { x[0].setAttribute(x[1], tr ? x[3] : x[2]); });
    pics.forEach(function (x) { x[0].setAttribute(x[1], tr ? x[2].replace('-en-', '-tr-') : x[2]); });
    if (!first) document.dispatchEvent(new CustomEvent('langchange'));
  }
  set(html.lang === 'tr' ? 'tr' : 'en', true);
  html.classList.remove('i18n-wait');
  // the nav marks the section on screen
  var links = [].slice.call(document.querySelectorAll('.nav__links a[href^="#"]'));
  if ('IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (seen) {
      seen.forEach(function (s) {
        links.forEach(function (a) { if (a.hash === '#' + s.target.id) { if (s.isIntersecting) a.setAttribute('aria-current', 'true'); else a.removeAttribute('aria-current'); } });
      });
    }, { rootMargin: '-45% 0px -54% 0px' });
    links.forEach(function (a) { var s = document.getElementById(a.hash.slice(1)); if (s) io.observe(s); });
  }
  document.querySelectorAll('[data-lang-to]').forEach(function (b) {
    b.addEventListener('click', function () {
      var to = html.lang === 'tr' ? 'en' : 'tr';
      try { localStorage.setItem('walc-lang', to); } catch (e) { /* private mode */ }
      set(to);
    });
  });
})();

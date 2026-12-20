// The nav marks the section on screen; the TR/EN link remembers the visitor's choice.
(function () {
  var links = [].slice.call(document.querySelectorAll('.nav__links a[href^="#"]'));
  if ('IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (seen) {
      seen.forEach(function (s) {
        links.forEach(function (a) { if (a.hash === '#' + s.target.id) { if (s.isIntersecting) a.setAttribute('aria-current', 'true'); else a.removeAttribute('aria-current'); } });
      });
    }, { rootMargin: '-45% 0px -54% 0px' });
    links.forEach(function (a) { var s = document.getElementById(a.hash.slice(1)); if (s) io.observe(s); });
  }
  document.querySelectorAll('[data-lang-to]').forEach(function (a) {
    a.addEventListener('click', function () {
      try { localStorage.setItem('walc-lang', a.dataset.langTo); } catch (e) { /* private mode */ }
    });
  });
})();

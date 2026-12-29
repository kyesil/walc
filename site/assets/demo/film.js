// The film's chapter list: a chapter plays the film from its time; the list marks the chapter on screen.
(function () {
  var film = document.querySelector('.film__video');
  if (!film) return;
  var chapters = [].slice.call(document.querySelectorAll('.film__ch'));
  chapters.forEach(function (b) {
    b.addEventListener('click', function () {
      film.currentTime = Number(b.dataset.at);
      film.play().catch(function () { /* the controls stay usable */ });
      var r = film.getBoundingClientRect();
      if (r.top < 0 || r.bottom > innerHeight) {
        film.scrollIntoView({ block: 'center', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' });
      }
    });
  });
  film.addEventListener('timeupdate', function () {
    var now = null;
    if (!film.ended && !(film.paused && !film.currentTime)) chapters.forEach(function (b) { if (Number(b.dataset.at) <= film.currentTime + 0.05) now = b; });
    chapters.forEach(function (b) { if (b === now) b.setAttribute('aria-current', 'true'); else b.removeAttribute('aria-current'); });
  });
  var start = document.querySelector('.film__play');
  start.hidden = false;
  start.addEventListener('click', function () { film.focus({ preventScroll: true }); film.play().catch(function () { /* the controls stay usable */ }); });
  film.addEventListener('play', function () { start.hidden = true; });
  film.addEventListener('emptied', function () { start.hidden = false; });
  film.addEventListener('ended', function () { film.load(); }); // back to the poster
})();

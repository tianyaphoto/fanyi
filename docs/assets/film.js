// 首页宣传片：静音自动播放；点「打开声音」从头带声音播；划出屏幕就暂停
(function () {
  var v = document.getElementById('film'), b = document.getElementById('film-sound');
  if (!v) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { v.removeAttribute('autoplay'); v.pause(); }
  b.addEventListener('click', function () { v.muted = false; v.currentTime = 0; v.play(); });
  v.addEventListener('volumechange', function () { b.hidden = !v.muted; });
  new IntersectionObserver(function (es) {
    es.forEach(function (e) { if (!e.isIntersecting) v.pause(); else if (v.muted && v.autoplay) v.play().catch(function () {}); });
  }, { threshold: 0.25 }).observe(v);
})();

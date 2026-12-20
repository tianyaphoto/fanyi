// 主页交互：标签切换、子功能换画面、宣传片播放
(function () {
  // 标签：[role=tablist] 里的按钮用 aria-controls 指向面板；左右方向键切换
  document.querySelectorAll('[role="tablist"]').forEach(function (list) {
    var tabs = Array.prototype.slice.call(list.querySelectorAll('[role="tab"]'));
    function select(tab) {
      tabs.forEach(function (t) {
        var on = t === tab;
        t.setAttribute('aria-selected', on);
        t.tabIndex = on ? 0 : -1;
        document.getElementById(t.getAttribute('aria-controls')).hidden = !on;
      });
    }
    tabs.forEach(function (t, i) {
      t.addEventListener('click', function () { select(t); });
      t.addEventListener('keydown', function (e) {
        var d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
        if (!d) return;
        var next = tabs[(i + d + tabs.length) % tabs.length];
        select(next); next.focus(); e.preventDefault();
      });
    });
  });

  // 子功能：点一项，展开说明，右边换成对应画面
  document.querySelectorAll('.panel').forEach(function (panel) {
    var img = panel.querySelector('.stage img'), cap = panel.querySelector('.stage figcaption');
    var feats = panel.querySelectorAll('.feat');
    feats.forEach(function (f) {
      f.addEventListener('click', function () {
        feats.forEach(function (o) { o.setAttribute('aria-pressed', o === f); });
        img.src = f.dataset.img;
        img.alt = cap.textContent = f.querySelector('b').firstChild.textContent.trim();
      });
    });
  });

  // 空闲时预先拉好其余画面，点子功能时不闪旧图
  (window.requestIdleCallback || setTimeout)(function () {
    document.querySelectorAll('.feat').forEach(function (f) { new Image().src = f.dataset.img; });
  });

  // 宣传片：静音自动播放；点「打开声音」从头带声音播；划出屏幕就暂停
  var v = document.getElementById('film'), b = document.getElementById('film-sound');
  if (!v) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { v.removeAttribute('autoplay'); v.pause(); }
  b.addEventListener('click', function () { v.muted = false; v.currentTime = 0; v.play(); });
  v.addEventListener('volumechange', function () { b.hidden = !v.muted; });
  new IntersectionObserver(function (es) {
    es.forEach(function (e) { if (!e.isIntersecting) v.pause(); else if (v.muted && v.autoplay) v.play().catch(function () {}); });
  }, { threshold: 0.25 }).observe(v);
})();

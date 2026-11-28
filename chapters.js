// The home page's chapter bar: highlights the chapter you're reading, shows a Download button once the
// bar is stuck under the top of the screen, and points that button at the same DMG as the hero's.
(function () {
  "use strict";
  var bar = document.querySelector(".chapter-bar");
  if (!bar) return;
  var list = bar.querySelector(".chapter-links");
  var links = Array.prototype.slice.call(list.querySelectorAll("a"));
  var targets = links.map(function (a) { return document.getElementById(a.hash.slice(1)); });
  var dl = bar.querySelector("[data-chapter-dl]"), hero = document.querySelector("[data-dl-primary]");
  if (dl && hero) {
    // releases.js may refresh the hero's link after load, so copy it again on use.
    var sync = function () { dl.href = hero.href; };
    sync();
    dl.addEventListener("pointerdown", sync);
    dl.addEventListener("focus", sync);
  }

  var current = -2, queued = false;
  function update() {
    queued = false;
    bar.classList.toggle("stuck", bar.getBoundingClientRect().top <= 0.5);
    var line = bar.offsetHeight + 24, cur = -1;
    targets.forEach(function (t, i) { if (t && t.getBoundingClientRect().top <= line) cur = i; });
    // At the very bottom the last chapter may never reach the line; count it as read.
    if (window.innerHeight + window.scrollY >= document.documentElement.scrollHeight - 2) cur = targets.length - 1;
    if (cur === current) return;
    current = cur;
    links.forEach(function (a, i) {
      if (i === cur) a.setAttribute("aria-current", "true"); else a.removeAttribute("aria-current");
    });
    // Keep the active chip visible when the chips scroll sideways (phones), without moving the page.
    var a = links[cur];
    if (a && list.scrollWidth > list.clientWidth) {
      var left = a.offsetLeft - list.offsetLeft - 16;
      list.scrollTo({ left: Math.max(0, left), behavior: "smooth" });
    }
  }
  function queue() { if (!queued) { queued = true; requestAnimationFrame(update); } }
  addEventListener("scroll", queue, { passive: true });
  addEventListener("resize", queue);
  update();
})();

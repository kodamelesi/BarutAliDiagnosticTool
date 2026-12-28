/* Diagnostic report: theme, menu and graph tooltip. The report is readable without the script too. */
(function () {
  "use strict";
  var KEY = "barutali-diag-report-theme", root = document.documentElement;
  var system = matchMedia("(prefers-color-scheme:dark)"), theme = null;
  // the report is written in English or Turkish (html lang attribute)
  var lang = root.lang || "en", T = lang === "tr" ?
    { error: "hata", slow: "yavaş veya tekrarlayan kayıt", freeze: "donma" } :
    { error: "error", slow: "slow or repeated entry", freeze: "freeze" };

  // dosya olarak acilan sayfada kayit alani kapali olabilir
  try { theme = localStorage.getItem(KEY); } catch (e) { }

  function applyTheme() {
    if (theme) root.setAttribute("data-theme", theme);
    root.classList.toggle("dark", theme ? theme === "dark" : system.matches);
  }
  applyTheme(); // sayfa cizilmeden, renk atlamasin
  system.addEventListener("change", applyTheme);

  function all(selector) {
    return Array.prototype.slice.call(document.querySelectorAll(selector));
  }

  function initTheme() {
    document.getElementById("theme").addEventListener("click", function () {
      theme = root.classList.contains("dark") ? "light" : "dark";
      try { localStorage.setItem(KEY, theme); } catch (e) { }
      applyTheme();
    });
  }

  /* Gorunen bolum menude secili durur */
  function initMenu() {
    var links = all("nav a"), heads = all("h2"), hold = 0;

    function select(n) {
      links.forEach(function (a, i) {
        if (!a.classList.toggle("on", i === n)) return;
        var p = a.parentNode;
        if (a.offsetLeft < p.scrollLeft || a.offsetLeft + a.offsetWidth > p.scrollLeft + p.clientWidth)
          p.scrollLeft = a.offsetLeft - 20;
      });
    }
    function spy() {
      if (Date.now() < hold) return;
      var n = 0;
      heads.forEach(function (h, i) { if (h.getBoundingClientRect().top < 130) n = i; });
      if (scrollY > 0 && innerHeight + scrollY >= root.scrollHeight - 4) n = heads.length - 1;
      select(n);
    }
    links.forEach(function (a, i) {
      a.addEventListener("click", function () { hold = Date.now() + 1200; select(i); });
    });
    addEventListener("scroll", spy, { passive: true });
    spy();
  }

  /* Fare grafikteyken o anin degeri; cizgi butun grafiklerde ayni ana gelir.
     Olculer BarutAliDiag.Report'taki Chart ile aynidir. */
  function initCharts() {
    var NS = "http://www.w3.org/2000/svg";
    var WIDTH = 1100, LEFT = 60, RIGHT = 1088, TOP = 28, BOTTOM = 176;
    var charts = [], tip = document.createElement("div");
    tip.id = "tip";
    tip.hidden = true;
    document.body.appendChild(tip);

    function add(svg, name, cls) {
      var e = document.createElementNS(NS, name);
      e.setAttribute("class", cls);
      e.style.display = "none";
      svg.appendChild(e);
      return e;
    }
    function hide() {
      tip.hidden = true;
      charts.forEach(function (c) { c.line.style.display = c.dot.style.display = "none"; });
    }
    function two(n) { return (n < 10 ? "0" : "") + n; }
    function isIssue(c, i) { return /[we]/.test(c.flags[i] || ""); }

    function move(c, e) {
      var r = c.svg.getBoundingClientRect(), k = r.width / WIDTH, n = c.values.length;
      var step = (RIGHT - LEFT) / (n - 1), x = (e.clientX - r.left) / k, i, j;
      if (x < LEFT - step && x < LEFT - 10) { hide(); return; }
      i = Math.max(0, Math.min(n - 1, Math.round((x - LEFT) / step)));
      // ornekler sik; yakindaki noktayi yakala
      if (!isIssue(c, i))
        for (j = 1; j <= Math.max(step * k < 12 ? 1 : 0, Math.floor(8 / (step * k))); j++) {
          if (isIssue(c, i - j)) { i -= j; break; }
          if (isIssue(c, i + j)) { i += j; break; }
        }
      var cx = LEFT + i * step;
      charts.forEach(function (q) {
        var on = q.values.length === n;
        q.line.style.display = q.dot.style.display = on ? "" : "none";
        if (!on) return;
        q.line.setAttribute("x1", cx);
        q.line.setAttribute("x2", cx);
        q.dot.setAttribute("cx", cx);
        q.dot.setAttribute("cy", q.ys[i]);
      });

      var t = c.times[i] % 86400, flags = c.flags[i] || "", notes = [], b = document.createElement("b");
      tip.textContent = two(Math.floor(t / 3600)) + ":" + two(Math.floor(t / 60) % 60) + ":" + two(t % 60) + " ";
      b.textContent = c.values[i].toLocaleString(lang,
        { minimumFractionDigits: c.unit ? 1 : 0, maximumFractionDigits: 1 }) + (c.unit ? " " + c.unit : "");
      tip.appendChild(b);
      if (flags.indexOf("e") >= 0) notes.push(T.error);
      if (flags.indexOf("w") >= 0) notes.push(T.slow);
      if (flags.indexOf("f") >= 0) notes.push(T.freeze);
      if (notes.length) {
        j = document.createElement("i");
        j.textContent = notes.join(", ");
        tip.appendChild(j);
      }
      tip.hidden = false;
      var w = tip.offsetWidth, y = r.top + c.ys[i] * k - tip.offsetHeight - 12;
      if (y < r.top + 2) y = r.top + c.ys[i] * k + 12;
      x = Math.max(4, Math.min(innerWidth - w - 20, r.left + cx * k - w / 2));
      tip.style.transform = "translate(" + Math.round(x) + "px," + Math.round(y) + "px)";
    }

    all("svg.ch").forEach(function (svg) {
      var line = svg.querySelector("polyline"), t = 0, c = {
        svg: svg, unit: svg.dataset.u, flags: {},
        times: svg.dataset.t.split(" ").map(function (s) { return t += +s; }),
        values: svg.dataset.v.split(" ").map(Number),
        ys: line.getAttribute("points").trim().split(" ").map(function (p) { return +p.split(",")[1]; })
      };
      svg.dataset.f.split(" ").forEach(function (f) {
        if (f) { f = f.split(":"); c.flags[f[0]] = f[1]; }
      });
      c.line = add(svg, "line", "hl");
      c.line.setAttribute("y1", TOP);
      c.line.setAttribute("y2", BOTTOM);
      c.dot = add(svg, "circle", "hd");
      c.dot.setAttribute("r", 5);
      c.dot.setAttribute("fill", line.getAttribute("stroke"));
      charts.push(c);
      svg.addEventListener("pointermove", function (e) { move(c, e); });
      svg.addEventListener("pointerdown", function (e) { move(c, e); });
      svg.addEventListener("pointerleave", hide);
    });
    addEventListener("scroll", hide, { passive: true });
  }

  document.addEventListener("DOMContentLoaded", function () {
    initTheme();
    initMenu();
    initCharts();
  });
})();

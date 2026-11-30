// themeBoot.js — runs before the first paint (a classic script in <head>, ahead of the style sheet): puts the look of the
// last time on <html>, so an opening page does not show the default theme while the settings are still being read.
// modules/a11y.js keeps that copy (localStorage: the one store that answers at once) whenever it applies the settings.
(function () {
  try {
    var look = JSON.parse(localStorage.getItem('aish:look') || 'null');
    if (!look || !look.attrs) return;
    var root = document.documentElement, plain = /^[a-z0-9-]{1,32}$/;
    ['data-theme', 'data-design', 'data-scheme', 'data-line', 'data-font', 'data-fontstyle', 'data-icon-style', 'data-motion'].forEach(function (name) {
      var value = look.attrs[name];
      if (typeof value === 'string' && plain.test(value)) root.setAttribute(name, value);
    });
    if (/^\d(\.\d{1,4})?$/.test(look.scale)) root.style.setProperty('--text-scale', look.scale);
  } catch (e) { /* no copy: the page starts with the defaults, as before */ }
})();

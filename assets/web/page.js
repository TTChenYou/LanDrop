/**
 * Language and day or night mode. Loaded in the head, so that the page is
 * never painted in the wrong colors first.
 */
window.LanDropPage = (function () {
  "use strict";

  var LANGUAGE_KEY = "landrop.web.language.v1";
  var THEME_KEY = "landrop.web.theme.v1";
  var MESSAGES = window.LANDROP_MESSAGES;
  var LANGUAGE_NAMES = {
    "zh-Hans": "简体中文",
    "zh-Hant": "繁體中文",
    "ja": "日本語",
    "en": "English",
    "ko": "한국어"
  };

  var root = document.documentElement;
  var systemDark = window.matchMedia("(prefers-color-scheme: dark)");
  var listeners = [];
  var language;

  // Storage may be blocked. The page then simply forgets these choices.
  function read(key) {
    try { return localStorage.getItem(key); } catch (_) { return null; }
  }
  function write(key, value) {
    try {
      if (value === null) localStorage.removeItem(key);
      else localStorage.setItem(key, value);
    } catch (_) { /* see above */ }
  }

  // -- Language ----------------------------------------------------------------

  function supported(tag) {
    var parts = tag.toLowerCase().split(/[-_]/);
    if (parts[0] === "zh") {
      if (parts.indexOf("hans") > 0) return "zh-Hans";
      var traditional = ["hant", "tw", "hk", "mo"].some(function (part) {
        return parts.indexOf(part) > 0;
      });
      return traditional ? "zh-Hant" : "zh-Hans";
    }
    return MESSAGES[parts[0]] ? parts[0] : null;
  }

  function preferredLanguage() {
    var stored = read(LANGUAGE_KEY);
    if (MESSAGES[stored]) return stored;
    var wanted = navigator.languages || [navigator.language || ""];
    for (var index = 0; index < wanted.length; index++) {
      var match = supported(wanted[index]);
      if (match) return match;
    }
    return "en";
  }

  /** Texts that depend on a number hold one entry for each plural form. */
  function translate(key, values) {
    var message = MESSAGES[language][key];
    if (typeof message === "object") {
      var form = new Intl.PluralRules(language).select(values.count);
      message = message[form] || message.other;
    }
    return message.replace(/\{(\w+)\}/g, function (_, name) {
      return values[name];
    });
  }

  function translateDocument() {
    root.lang = language;
    document.title = translate("appName");
    document.querySelectorAll("[data-text]").forEach(function (element) {
      element.textContent = translate(element.dataset.text);
    });
    document.querySelectorAll("[data-label]").forEach(function (element) {
      element.setAttribute("aria-label", translate(element.dataset.label));
    });
    document.querySelectorAll("[data-placeholder]").forEach(function (element) {
      element.placeholder = translate(element.dataset.placeholder);
    });
  }

  // -- Day and night -----------------------------------------------------------

  function isDark() {
    var stored = read(THEME_KEY);
    return stored ? stored === "dark" : systemDark.matches;
  }

  function applyTheme() {
    var dark = isDark();
    root.dataset.theme = dark ? "dark" : "light";
    var color = document.querySelector("meta[name=theme-color]");
    if (color) color.content = dark ? "#0b1122" : "#f2f5fb";
    var button = document.getElementById("theme");
    if (button) {
      var label = translate(dark ? "switchToLight" : "switchToDark");
      button.setAttribute("aria-label", label);
      button.title = label;
    }
  }

  /** Going back to what the system uses also follows the system again. */
  function toggleTheme() {
    var dark = !isDark();
    write(THEME_KEY, dark === systemDark.matches ? null : dark ? "dark" : "light");
    applyTheme();
  }

  // -- Start -------------------------------------------------------------------

  language = preferredLanguage();
  root.lang = language;
  applyTheme();
  if (systemDark.addEventListener) {
    systemDark.addEventListener("change", applyTheme);
  }

  /** Called once the elements exist. */
  function start() {
    var select = document.getElementById("language");
    Object.keys(LANGUAGE_NAMES).forEach(function (code) {
      var option = new Option(LANGUAGE_NAMES[code], code);
      option.lang = code;
      select.add(option);
    });
    select.value = language;
    select.onchange = function () {
      language = select.value;
      write(LANGUAGE_KEY, language);
      translateDocument();
      applyTheme();
      listeners.forEach(function (listener) { listener(); });
    };
    document.getElementById("theme").onclick = toggleTheme;
    translateDocument();
    applyTheme();
  }

  return {
    start: start,
    text: translate,
    onLanguageChange: function (listener) { listeners.push(listener); }
  };
})();

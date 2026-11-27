/* Unified UI state helpers (pure). UMD: window.TouitsuState + CommonJS.
 * Persistence wiring (localStorage) lives in app.js; the reducers and
 * normalization here are pure so they can be unit-tested in node. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuState = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var MAX_RECENTS = 12;
  var TAG_MODES = ["any", "all"];
  var MATCH_MODES = ["full", "prefix", "suffix"];
  var THEME_MODES = ["light", "dark", "system"];

  function defaults() {
    return {
      selectedTags: [],
      tagMode: "any",
      matchMode: "full",
      group: "",
      recents: [],
      advancedOpen: false,
      theme: "light",
      themeMode: "system",
      resultView: "cluster",
      masonryMode: "row",
      useDeinflect: true,
    };
  }

  function asArray(v) {
    return Array.isArray(v) ? v.filter(function (x) { return typeof x === "string"; }) : [];
  }

  function uniq(arr) {
    var out = [];
    arr.forEach(function (x) { if (out.indexOf(x) < 0) out.push(x); });
    return out;
  }

  /* Merge persisted raw state over defaults, validating types/enums so a
   * corrupt or outdated localStorage payload can never break the UI. */
  function normalizeState(raw, base) {
    base = base || defaults();
    raw = raw && typeof raw === "object" ? raw : {};
    var tagMode = TAG_MODES.indexOf(raw.tagMode) >= 0 ? raw.tagMode : base.tagMode;
    var matchMode = MATCH_MODES.indexOf(raw.matchMode) >= 0 ? raw.matchMode : base.matchMode;
    var themeMode = THEME_MODES.indexOf(raw.themeMode) >= 0
      ? raw.themeMode
      : (raw.theme === "dark" ? "dark" : raw.theme === "light" ? "light" : base.themeMode);
    return {
      selectedTags: uniq(asArray(raw.selectedTags)),
      tagMode: tagMode,
      matchMode: matchMode,
      group: typeof raw.group === "string" ? raw.group : base.group,
      recents: uniq(asArray(raw.recents)).slice(0, MAX_RECENTS),
      advancedOpen: typeof raw.advancedOpen === "boolean" ? raw.advancedOpen : base.advancedOpen,
      theme: raw.theme === "dark" ? "dark" : "light",
      themeMode: themeMode,
      resultView: ["list", "cluster", "graph"].indexOf(raw.resultView) >= 0 ? raw.resultView : base.resultView,
      masonryMode: raw.masonryMode === "column" ? "column" : "row",
      useDeinflect: typeof raw.useDeinflect === "boolean" ? raw.useDeinflect : true,
    };
  }

  /* Push a query to the front of recents, deduped and capped. */
  function pushRecent(recents, q) {
    q = (q || "").trim();
    if (!q) return recents.slice();
    return uniq([q].concat(recents)).slice(0, MAX_RECENTS);
  }

  /* Normalize a text selection for lookup: collapse whitespace, trim,
   * reject empty or over-long selections. Returns string or null. */
  function cleanSelection(text) {
    var t = (text || "").replace(/\s+/g, " ").trim();
    if (!t || t.length > 40) return null;
    return t;
  }

  return {
    MAX_RECENTS: MAX_RECENTS,
    defaults: defaults,
    normalizeState: normalizeState,
    pushRecent: pushRecent,
    cleanSelection: cleanSelection,
  };
});

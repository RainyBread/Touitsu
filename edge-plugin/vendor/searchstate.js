/* Unified UI state helpers (pure). UMD: window.TouitsuState + CommonJS.
 * Persistence wiring (localStorage) lives in app.js; the reducers and
 * normalization here are pure so they can be unit-tested in node. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuState = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var MAX_RECENTS = 12;
  var TAG_SELECT_MODES = ["single", "multi"];
  var MATCH_MODES = ["full", "prefix", "suffix", "content"];
  var THEME_MODES = ["light", "dark", "system"];
  var PITCH_MODES = ["lemma", "inflected"];

  function defaults() {
    return {
      uiVersion: 2,
      selectedTags: [],
      tagSelectMode: "multi",
      matchMode: "full",
      group: "",
      dictFilter: "",
      recents: [],
      advancedOpen: null,
      advancedTouched: false,
      consoleCollapsed: false,
      autoSearch: false,
      inlineSuggest: false,
      // Reading/pitch on selection is the product's most distinctive
      // interaction. New users should see it without hunting through
      // settings; it degrades to a lookup bubble when UniDic is absent.
      selectionReading: true,
      pitchMode: "inflected",
      suggestExpanded: true,
      sideIndexCollapsed: false,
      recommendRotation: 0,
      recommendDay: "",
      recommendFamiliar: "",
      ankiAudio: false,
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
    var tagSelectMode = TAG_SELECT_MODES.indexOf(raw.tagSelectMode) >= 0
      ? raw.tagSelectMode
      : "multi";
    var matchMode = MATCH_MODES.indexOf(raw.matchMode) >= 0 ? raw.matchMode : base.matchMode;
    var themeMode = THEME_MODES.indexOf(raw.themeMode) >= 0
      ? raw.themeMode
      : (raw.theme === "dark" ? "dark" : raw.theme === "light" ? "light" : base.themeMode);
    // v1 stored advancedOpen:false as the factory default, not a user choice.
    // Only v2+ states with advancedTouched=true carry an explicit choice.
    var advancedTouched = raw.uiVersion >= 2 && raw.advancedTouched === true;
    var advancedOpen = advancedTouched && typeof raw.advancedOpen === "boolean"
      ? raw.advancedOpen
      : null;
    var selectedTags = uniq(asArray(raw.selectedTags));
    if (tagSelectMode === "single") selectedTags = selectedTags.slice(0, 1);
    return {
      uiVersion: 2,
      selectedTags: selectedTags,
      tagSelectMode: tagSelectMode,
      matchMode: matchMode,
      group: typeof raw.group === "string" ? raw.group : base.group,
      dictFilter: typeof raw.dictFilter === "string" ? raw.dictFilter : "",
      recents: uniq(asArray(raw.recents)).slice(0, MAX_RECENTS),
      advancedOpen: advancedOpen,
      advancedTouched: advancedTouched,
      consoleCollapsed: raw.consoleCollapsed === true,
      autoSearch: raw.autoSearch === true,
      inlineSuggest: raw.inlineSuggest === true,
      selectionReading: typeof raw.selectionReading === "boolean"
        ? raw.selectionReading : base.selectionReading,
      pitchMode: PITCH_MODES.indexOf(raw.pitchMode) >= 0
        ? raw.pitchMode : "inflected",
      suggestExpanded: raw.suggestExpanded !== false,
      sideIndexCollapsed: raw.sideIndexCollapsed === true,
      recommendRotation: Number.isInteger(raw.recommendRotation) && raw.recommendRotation >= 0
        ? raw.recommendRotation : 0,
      recommendDay: typeof raw.recommendDay === "string" &&
        /^\d{4}-\d{2}-\d{2}$/.test(raw.recommendDay) ? raw.recommendDay : "",
      recommendFamiliar: typeof raw.recommendFamiliar === "string"
        ? raw.recommendFamiliar.slice(0, 500) : "",
      ankiAudio: raw.ankiAudio === true,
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
   * reject only empty text. The pitch capsule applies its own 50-word
   * display limit; long selections must still trigger lookup. */
  function cleanSelection(text) {
    var t = (text || "").replace(/\s+/g, " ").trim();
    if (!t) return null;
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

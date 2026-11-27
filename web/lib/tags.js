/* Tag display + selection helpers (pure). UMD: window.TouitsuTags + CommonJS.
 * Display: the UI resolves every internal tag through displayTag(); raw
 * internal ids never reach the screen.
 * Selection: ordered-array reducers for efficient multi-select (toggle,
 * ctrl/cmd, shift-range, select-all/clear/invert). */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuTags = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  var UNKNOWN = "unknown";
  var FALLBACK = { label: "未分类", color: "#5C6673", bg: "#EEF0F3", order: 999 };

  function displayTag(internal, registry) {
    registry = registry || {};
    var e = registry[internal] || registry[UNKNOWN] || FALLBACK;
    return {
      label: e.label || FALLBACK.label,
      color: e.color || FALLBACK.color,
      bg: e.bg || FALLBACK.bg,
      order: e.order == null ? 999 : e.order,
    };
  }

  function sortedTags(registry) {
    return Object.keys(registry || {})
      .filter(function (k) { return k !== UNKNOWN; })
      .sort(function (a, b) {
        return displayTag(a, registry).order - displayTag(b, registry).order;
      });
  }

  /* ---- selection reducers (selected is an ordered array of tag ids) ---- */

  function toggleTag(selected, tag) {
    var i = selected.indexOf(tag);
    if (i >= 0) {
      return selected.slice(0, i).concat(selected.slice(i + 1));
    }
    return selected.concat([tag]);
  }

  function selectAll(allTags) {
    return allTags.slice();
  }

  function clearSelection() {
    return [];
  }

  function invertSelection(allTags, selected) {
    return allTags.filter(function (t) { return selected.indexOf(t) < 0; });
  }

  function rangeBetween(allTags, anchor, target) {
    var a = allTags.indexOf(anchor);
    var b = allTags.indexOf(target);
    if (a < 0 || b < 0) return [target];
    var lo = Math.min(a, b), hi = Math.max(a, b);
    return allTags.slice(lo, hi + 1);
  }

  function union(selected, extra) {
    var out = selected.slice();
    extra.forEach(function (t) { if (out.indexOf(t) < 0) out.push(t); });
    return out;
  }

  /* Main click reducer.
   * mods: { ctrl: bool (ctrl/cmd), shift: bool }, anchor: last clicked tag.
   * - shift + anchor: range select (ctrl => union, else replace).
   * - otherwise: toggle the tag (plain click toggles, keeping others).
   * Returns { selected, anchor }. */
  function applyClick(allTags, selected, tag, mods, anchor) {
    mods = mods || {};
    if (mods.shift && anchor != null && allTags.indexOf(anchor) >= 0) {
      var range = rangeBetween(allTags, anchor, tag);
      var next = mods.ctrl ? union(selected, range) : range;
      return { selected: next, anchor: anchor };
    }
    return { selected: toggleTag(selected, tag), anchor: tag };
  }

  /* Mode-aware click:
   * - single: radio-like, exactly one tag remains selected (cleared via the
   *   toolbar's 清空 button, not by clicking the active chip).
   * - multi: existing toggle/Ctrl/Shift behavior. */
  function applyClickMode(allTags, selected, tag, mode, mods, anchor) {
    if (mode === "single") return { selected: [tag], anchor: tag };
    return applyClick(allTags, selected, tag, mods, anchor);
  }

  return {
    UNKNOWN: UNKNOWN,
    displayTag: displayTag,
    sortedTags: sortedTags,
    toggleTag: toggleTag,
    selectAll: selectAll,
    clearSelection: clearSelection,
    invertSelection: invertSelection,
    rangeBetween: rangeBetween,
    applyClick: applyClick,
    applyClickMode: applyClickMode,
  };
});
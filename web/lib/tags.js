/* Tag display helpers (pure). UMD: browser window.TouitsuTags + CommonJS.
 * The UI resolves every internal tag through displayTag(); raw internal
 * ids never reach the screen. */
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

  return { displayTag: displayTag, sortedTags: sortedTags, UNKNOWN: UNKNOWN };
});
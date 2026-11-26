/* Library (dictionary shelf) pure helpers. UMD: window.TouitsuLibrary + CommonJS.
 * Groups dictionaries into category shelves by primary tag, filters by name.
 * Each dictionary appears in exactly one shelf (single-entry principle). */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuLibrary = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  var UNGROUPED = "__ungrouped__";

  function tagOrder(tag, registry) {
    var e = (registry || {})[tag];
    return e && e.order != null ? e.order : 999;
  }

  /* Primary tag = the dictionary's tag with the smallest registry order. */
  function primaryTag(dict, registry) {
    var tags = dict.tags || [];
    if (!tags.length) return UNGROUPED;
    return tags.slice().sort(function (a, b) {
      return tagOrder(a, registry) - tagOrder(b, registry);
    })[0];
  }

  /* Build ordered shelves. Only shelves with dictionaries are returned,
   * plus an "ungrouped" shelf when needed. Empty shelves can be requested
   * via includeEmpty (for the library manager to show drop targets). */
  function groupDictionaries(dicts, registry, includeEmpty) {
    var byTag = {};
    (dicts || []).forEach(function (d) {
      var t = primaryTag(d, registry);
      (byTag[t] = byTag[t] || []).push(d);
    });
    var tags = Object.keys(byTag);
    if (includeEmpty) {
      Object.keys(registry || {}).forEach(function (t) {
        if (t !== "unknown" && tags.indexOf(t) < 0) tags.push(t);
      });
    }
    tags.sort(function (a, b) {
      if (a === UNGROUPED) return 1;
      if (b === UNGROUPED) return -1;
      return tagOrder(a, registry) - tagOrder(b, registry);
    });
    return tags.map(function (t) {
      var entry = (registry || {})[t] || {};
      return {
        tag: t,
        label: t === UNGROUPED ? "未分组" : (entry.label || "未分类"),
        color: entry.color || "#5C6673",
        bg: entry.bg || "#EEF0F3",
        dicts: (byTag[t] || []).slice().sort(function (a, b) {
          return (a.priority || 0) - (b.priority || 0);
        }),
      };
    });
  }

  function filterDicts(dicts, query) {
    var q = (query || "").trim().toLowerCase();
    if (!q) return (dicts || []).slice();
    return (dicts || []).filter(function (d) {
      return (d.name || "").toLowerCase().indexOf(q) >= 0;
    });
  }

  return {
    UNGROUPED: UNGROUPED,
    primaryTag: primaryTag,
    groupDictionaries: groupDictionaries,
    filterDicts: filterDicts,
  };
});
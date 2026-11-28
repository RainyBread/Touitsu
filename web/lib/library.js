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

  /* Group-name text <-> array. Accept ASCII/fullwidth comma and the Japanese
   * enumeration comma that the detail panel historically used for display;
   * this prevents "A、B" being saved as one merged group. */
  function parseGroups(text) {
    var out = [];
    String(text == null ? "" : text).split(/[,，、]/).forEach(function (part) {
      var s = part.trim();
      if (s && out.indexOf(s) < 0) out.push(s);
    });
    return out;
  }

  function formatGroups(groups) {
    return (groups || []).join("、");
  }

  /* Neighbors within the same primary-tag shelf, sorted by priority. */
  function shelfNeighbors(dicts, registry, id) {
    var target = null;
    (dicts || []).forEach(function (d) { if (d.id === id) target = d; });
    if (!target) return { tag: null, index: -1, left: null, right: null, items: [] };
    var tag = primaryTag(target, registry);
    var items = (dicts || []).filter(function (d) {
      return primaryTag(d, registry) === tag;
    }).sort(function (a, b) {
      return (a.priority || 0) - (b.priority || 0);
    });
    var i = items.indexOf(target);
    return {
      tag: tag,
      index: i,
      left: i > 0 ? items[i - 1] : null,
      right: i >= 0 && i < items.length - 1 ? items[i + 1] : null,
      items: items,
    };
  }

  /* Move dragged id to immediately before target id (drag reorder). */
  function moveBefore(ids, dragged, target) {
    if (dragged === target) return ids.slice();
    var arr = ids.filter(function (x) { return x !== dragged; });
    var i = arr.indexOf(target);
    if (i < 0) return ids.slice();
    arr.splice(i, 0, dragged);
    return arr;
  }

  /* Drop on the right half of a card means "after", not "before"; using
   * moveBefore for both directions made dragging onto a right neighbor a
   * no-op. */
  function moveAfter(ids, dragged, target) {
    if (dragged === target) return ids.slice();
    var arr = ids.filter(function (x) { return x !== dragged; });
    var i = arr.indexOf(target);
    if (i < 0) return ids.slice();
    arr.splice(i + 1, 0, dragged);
    return arr;
  }

  /* Group lookup results into related-dictionary clusters by shared key. */
  function clusterResults(results) {
    var byKey = {};
    var order = [];
    (results || []).forEach(function (r) {
      if (!byKey[r.key]) {
        byKey[r.key] = [];
        order.push(r.key);
      }
      byKey[r.key].push(r);
    });
    return order.map(function (k) {
      return { key: k, items: byKey[k], shared: byKey[k].length > 1 };
    });
  }

  return {
    UNGROUPED: UNGROUPED,
    primaryTag: primaryTag,
    groupDictionaries: groupDictionaries,
    filterDicts: filterDicts,
    parseGroups: parseGroups,
    formatGroups: formatGroups,
    shelfNeighbors: shelfNeighbors,
    moveBefore: moveBefore,
    moveAfter: moveAfter,
    clusterResults: clusterResults,
  };
});
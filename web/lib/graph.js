/* Deterministic radial layout for the star-map exploration prototype.
 * UMD: window.TouitsuGraph + CommonJS. Pure: same input -> same coords.
 * center = query; ring1 = categories; ring2 = dictionaries; +N aggregation.
 * Read-only: no force simulation, no free drag. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuGraph = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function tagOrder(tag, registry) {
    var e = (registry || {})[tag];
    return e && e.order != null ? e.order : 999;
  }
  function primaryTag(r, registry) {
    var tags = r.tags || [];
    if (!tags.length) return "unknown";
    return tags.slice().sort(function (a, b) {
      return tagOrder(a, registry) - tagOrder(b, registry);
    })[0];
  }

  function defaultMeasure(text) {
    var w = 0;
    Array.from(text || "").forEach(function (ch) {
      w += ch.charCodeAt(0) > 0x2e7f ? 12 : 6; // CJK wider than latin
    });
    return w;
  }

  function radialLayout(results, registry, opts) {
    opts = opts || {};
    var measure = opts.measureWidth || defaultMeasure;
    var R1 = opts.r1 || 130, baseR2 = opts.r2 || 250;
    var cap = opts.cap || 6, gap = opts.gap || 16;
    var query = opts.query || "";

    var byTag = {}, order = [];
    (results || []).forEach(function (r) {
      var t = primaryTag(r, registry);
      if (!byTag[t]) { byTag[t] = []; order.push(t); }
      byTag[t].push(r);
    });
    order.sort(function (a, b) { return tagOrder(a, registry) - tagOrder(b, registry); });

    var N = order.length || 1;
    var sector = (360 / N) * Math.PI / 180;
    var usable = sector * 0.85;

    // Pass 1: expand ring2 radius so endpoint labels (word keys) never overlap.
    var meta = order.map(function (t) {
      var items = byTag[t];
      var M = items.length;
      var shown = Math.min(M, cap);
      var slots = shown + (M > cap ? 1 : 0);
      var sumW = 0;
      for (var j = 0; j < shown; j++) sumW += measure(items[j].key);
      sumW += gap * Math.max(slots - 1, 0);
      var needR = usable > 0 ? sumW / usable : baseR2;
      return { t: t, items: items, M: M, shown: shown, slots: slots, needR: needR };
    });
    var R2 = baseR2;
    meta.forEach(function (c) { if (c.needR > R2) R2 = c.needR; });
    var margin = 80;
    var size = Math.ceil(2 * (R2 + margin));
    var width = size, height = size;
    var cx = width / 2, cy = height / 2;

    // Pass 2: place nodes at the resolved radius (deterministic).
    var categories = [], edges = [];
    meta.forEach(function (c, i) {
      var t = c.t;
      var ang = (-90 + (i * 360) / N) * Math.PI / 180;
      var entry = (registry || {})[t] || {};
      var cat = {
        tag: t,
        label: t === "unknown" ? "未分类" : (entry.label || "未分类"),
        color: entry.color || "#5C6673",
        x: cx + R1 * Math.cos(ang),
        y: cy + R1 * Math.sin(ang),
        dicts: [], aggregate: null,
      };
      edges.push({ from: "center", to: "cat:" + t });
      var step = c.slots > 1 ? usable / (c.slots - 1) : 0;
      for (var j = 0; j < c.shown; j++) {
        var a2 = ang + (j - (c.slots - 1) / 2) * step;
        var r = c.items[j];
        cat.dicts.push({
          dict_id: r.dict_id, name: r.dict_name, key: r.key, html: r.html,
          snippet: r.snippet || "",
          labelW: measure(r.key),
          x: cx + R2 * Math.cos(a2), y: cy + R2 * Math.sin(a2),
        });
        edges.push({ from: "cat:" + t, to: "dict:" + r.dict_id + ":" + j });
      }
      if (c.M > cap) {
        var a3 = ang + (c.shown - (c.slots - 1) / 2) * step;
        cat.aggregate = { count: c.M - cap, tag: t, x: cx + R2 * Math.cos(a3), y: cy + R2 * Math.sin(a3) };
      }
      categories.push(cat);
    });

    return {
      width: width, height: height, cx: cx, cy: cy, r2: R2,
      query: query, categories: categories, edges: edges,
      totalDicts: (results || []).length,
    };
  }

  return { radialLayout: radialLayout, primaryTag: primaryTag };
});
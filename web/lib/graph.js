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

  function radialLayout(results, registry, opts) {
    opts = opts || {};
    var width = opts.width || 900;
    var height = opts.height || 620;
    var cx = width / 2, cy = height / 2;
    var R1 = opts.r1 || 130, R2 = opts.r2 || 250;
    var cap = opts.cap || 6;
    var query = opts.query || "";

    var byTag = {}, order = [];
    (results || []).forEach(function (r) {
      var t = primaryTag(r, registry);
      if (!byTag[t]) { byTag[t] = []; order.push(t); }
      byTag[t].push(r);
    });
    order.sort(function (a, b) { return tagOrder(a, registry) - tagOrder(b, registry); });

    var N = order.length || 1;
    var categories = [];
    var edges = [];
    order.forEach(function (t, i) {
      var ang = (-90 + (i * 360) / N) * Math.PI / 180;
      var entry = (registry || {})[t] || {};
      var cat = {
        tag: t,
        label: t === "unknown" ? "未分类" : (entry.label || "未分类"),
        color: entry.color || "#5C6673",
        x: cx + R1 * Math.cos(ang),
        y: cy + R1 * Math.sin(ang),
        dicts: [],
        aggregate: null,
      };
      edges.push({ from: "center", to: "cat:" + t });
      var items = byTag[t];
      var M = items.length;
      var shown = Math.min(M, cap);
      var sector = (360 / N) * Math.PI / 180;
      var slots = shown + (M > cap ? 1 : 0);
      var step = slots > 1 ? Math.min((sector * 0.8) / (slots - 1), 0.45) : 0;
      for (var j = 0; j < shown; j++) {
        var a2 = ang + (j - (slots - 1) / 2) * step;
        var r = items[j];
        cat.dicts.push({
          dict_id: r.dict_id, name: r.dict_name, key: r.key, html: r.html,
          x: cx + R2 * Math.cos(a2), y: cy + R2 * Math.sin(a2),
        });
        edges.push({ from: "cat:" + t, to: "dict:" + r.dict_id + ":" + j });
      }
      if (M > cap) {
        var a3 = ang + (shown - (slots - 1) / 2) * step;
        cat.aggregate = {
          count: M - cap, tag: t,
          x: cx + R2 * Math.cos(a3), y: cy + R2 * Math.sin(a3),
        };
      }
      categories.push(cat);
    });

    return {
      width: width, height: height, cx: cx, cy: cy,
      query: query, categories: categories, edges: edges,
      totalDicts: (results || []).length,
    };
  }

  return { radialLayout: radialLayout, primaryTag: primaryTag };
});
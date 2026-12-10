/* Result-list windowing (pure). UMD: window.TouitsuResultPage + CommonJS.
 *
 * The API returns every hit so coverage, the side index and batch history stay
 * complete, but rendering hundreds of iframes at once is what made a 31-
 * dictionary prefix search feel frozen. The view renders a prefix of whole
 * word groups and appends a "load more" control.
 */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuResultPage = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var PAGE_SIZE = 40;

  function prefixByKey(results, limit) {
    var rows = Array.isArray(results) ? results : [];
    var max = Math.max(1, Number(limit) || PAGE_SIZE);
    var out = [];
    var seen = Object.create(null);
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i];
      var key = row && row.key != null ? String(row.key) : "";
      if (!seen[key] && out.length >= max) break;
      if (!seen[key]) seen[key] = true;
      out.push(row);
    }
    return out;
  }

  function nextLimit(current, total, page) {
    var step = Math.max(1, Number(page) || PAGE_SIZE);
    var rows = Math.max(0, Number(total) || 0);
    var next = Math.max(0, Number(current) || 0) + step;
    return rows ? Math.min(rows, next) : next;
  }

  return {
    PAGE_SIZE: PAGE_SIZE,
    prefixByKey: prefixByKey,
    nextLimit: nextLimit,
  };
});

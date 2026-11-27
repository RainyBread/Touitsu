/* Pure helpers for row-major masonry (CSS Grid + measured row spans). */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuMasonry = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function spanForHeight(height, unit, gap) {
    unit = unit || 8;
    gap = gap == null ? 12 : gap;
    var h = Math.max(0, Number(height) || 0);
    return Math.max(1, Math.ceil((h + gap) / (unit + gap)));
  }

  function columnsForWidth(width, minCard, maxColumns) {
    minCard = minCard || 320;
    maxColumns = maxColumns || 3;
    var w = Math.max(0, Number(width) || 0);
    return Math.max(1, Math.min(maxColumns, Math.floor(w / minCard) || 1));
  }

  return { spanForHeight: spanForHeight, columnsForWidth: columnsForWidth };
});

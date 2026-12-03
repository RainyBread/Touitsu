/* Pure positioning math ported from web/app.js:positionSelPop. UMD:
 * window/self.TouitsuEdgePosition + CommonJS. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuEdgePosition = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function num(value) {
    return typeof value === "number" && isFinite(value) ? value : 0;
  }

  /* rect: {left, top, width, height, bottom?}; popSize: {width, height};
   * viewport: {width, height}. Prefer above the selection, flip below on
   * collision, then clamp to an 8px margin. */
  function computePosition(rect, popSize, viewport, margin) {
    var gap = margin == null ? 8 : margin;
    var pw = Math.max(0, num(popSize && popSize.width));
    var ph = Math.max(0, num(popSize && popSize.height));
    var vw = Math.max(0, num(viewport && viewport.width));
    var vh = Math.max(0, num(viewport && viewport.height));
    var left = num(rect && rect.left);
    var top = num(rect && rect.top);
    var width = num(rect && rect.width);
    var height = num(rect && rect.height);

    var x = left + width / 2 - pw / 2;
    x = Math.max(gap, Math.min(x, vw - pw - gap));

    var bottom = rect && rect.bottom != null ? num(rect.bottom) : top + height;
    var y = top - ph - gap;
    if (y < gap) y = bottom + gap;
    y = Math.max(gap, Math.min(y, vh - ph - gap));

    return { left: x, top: y };
  }

  return { computePosition: computePosition };
});

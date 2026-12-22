/* Pure positioning math ported from web/app.js:positionSelPop. UMD:
 * window/self.TouitsuEdgePosition + CommonJS.
 *
 * Prefer above the selection, flip below on collision. When neither side can
 * fit the full stack (zoomed pages / long expanded ribbon + Peek), choose the
 * roomier side and report a dynamic maxHeight so the caller can cap the Peek
 * body instead of clamping the overlay on top of the selected text. */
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
   * collision, then clamp horizontally to an 8px margin. Returns
   * {left, top, placement, maxHeight?}; maxHeight is only present when the
   * stack must be height-capped to avoid covering the selection. */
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
    var aboveRoom = Math.max(0, top - gap * 2);
    var belowRoom = Math.max(0, vh - bottom - gap * 2);
    var aboveY = top - ph - gap;
    var belowY = bottom + gap;

    // Normal path: the whole stack fits on one side, matching the original
    // contract exactly (no maxHeight property).
    if (aboveY >= gap) {
      return { left: x, top: aboveY };
    }
    if (belowY + ph <= vh - gap) {
      return { left: x, top: belowY };
    }

    // Neither side fits: choose the side with more room and cap height.
    if (aboveRoom >= belowRoom && aboveRoom > 0) {
      var aboveH = Math.floor(aboveRoom);
      var clamped = Math.min(ph, aboveH);
      return {
        left: x,
        top: Math.max(gap, Math.round(top - clamped - gap)),
        placement: "top",
        maxHeight: aboveH,
      };
    }
    if (belowRoom > 0) {
      var belowH = Math.floor(belowRoom);
      return {
        left: x,
        top: Math.round(bottom + gap),
        placement: "bottom",
        maxHeight: belowH,
      };
    }
    // Selection fills almost the whole viewport: fall back to a safe clamp.
    return { left: x, top: Math.max(gap, vh - ph - gap) };
  }

  return { computePosition: computePosition };
});

/* Pure 4-way non-occluding popover placement for hover Peek cards.
 * UMD: window.TouitsuPeekPos + CommonJS.
 *
 * Why this exists:
 * When the user zooms the page (or uses a narrow viewport) and hovers a card
 * in the middle of the Today Shelf / Thesaurus Explorer, a horizontal-only
 * placement (right -> left -> centered) runs out of side room and clamps
 * directly ON TOP of the hovered card — stealing pointer hover and blocking
 * the user from clicking the word they were aiming at.
 *
 * Strategy:
 *  1. Evaluate four candidate slots around the anchor: right, left, below,
 *     above (each clamped to viewport margins).
 *  2. Add dynamic maxWidth / maxHeight caps when needed so above/below slots
 *     can fit in tight zoomed viewports without overlapping the anchor.
 *  3. Score each candidate by zero-overlap first (both anchor intersection
 *     area and pointer-hit penalty), then preference order. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuPeekPos = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function num(v) {
    return typeof v === "number" && isFinite(v) ? v : 0;
  }

  function clamp(v, lo, hi) {
    if (hi < lo) return lo;
    return Math.max(lo, Math.min(v, hi));
  }

  function overlapArea(a, b) {
    var x1 = Math.max(a.left, b.left);
    var y1 = Math.max(a.top, b.top);
    var x2 = Math.min(a.left + a.width, b.left + b.width);
    var y2 = Math.min(a.top + a.height, b.top + b.height);
    if (x2 <= x1 || y2 <= y1) return 0;
    return (x2 - x1) * (y2 - y1);
  }

  function containsPoint(box, pt) {
    if (!pt || typeof pt.x !== "number" || typeof pt.y !== "number") return false;
    return (
      pt.x >= box.left &&
      pt.x <= box.left + box.width &&
      pt.y >= box.top &&
      pt.y <= box.top + box.height
    );
  }

  /* anchor: {left, top, right?, bottom?, width, height}
   * popSize: {width, height}
   * viewport: {width, height}
   * opts: {margin?, minHeight?, pointer?: {x, y}}
   * Returns {left, top, placement, maxHeight, maxWidth} */
  function placeAroundAnchor(anchor, popSize, viewport, opts) {
    opts = opts || {};
    var gap = opts.margin == null ? 8 : num(opts.margin);
    var minH = opts.minHeight == null ? 110 : num(opts.minHeight);
    var vw = Math.max(0, num(viewport && viewport.width));
    var vh = Math.max(0, num(viewport && viewport.height));

    var aLeft = num(anchor && anchor.left);
    var aTop = num(anchor && anchor.top);
    var aWidth = Math.max(0, num(anchor && anchor.width));
    var aHeight = Math.max(0, num(anchor && anchor.height));
    var aRight = anchor && anchor.right != null ? num(anchor.right) : aLeft + aWidth;
    var aBottom = anchor && anchor.bottom != null ? num(anchor.bottom) : aTop + aHeight;
    var anchorBox = { left: aLeft, top: aTop, width: aWidth, height: aHeight };

    var maxViewportW = Math.max(120, vw - gap * 2);
    var maxViewportH = Math.max(minH, vh - gap * 2);
    var baseW = Math.min(Math.max(0, num(popSize && popSize.width)), maxViewportW);
    var baseH = Math.min(Math.max(0, num(popSize && popSize.height)), maxViewportH);

    var spaceRight = vw - aRight - gap * 2;
    var spaceLeft = aLeft - gap * 2;
    var spaceBelow = vh - aBottom - gap * 2;
    var spaceAbove = aTop - gap * 2;

    var centeredX = clamp(aLeft + aWidth / 2 - baseW / 2, gap, vw - baseW - gap);
    var alignedY = clamp(aTop, gap, vh - baseH - gap);

    var candidates = [];

    // 1. Right of anchor
    candidates.push({
      placement: "right",
      left: clamp(aRight + gap, gap, vw - baseW - gap),
      top: alignedY,
      width: baseW,
      height: baseH,
      maxHeight: null,
      fitsCleanly: spaceRight >= baseW,
      order: 0,
    });

    // 2. Left of anchor
    candidates.push({
      placement: "left",
      left: clamp(aLeft - baseW - gap, gap, vw - baseW - gap),
      top: alignedY,
      width: baseW,
      height: baseH,
      maxHeight: null,
      fitsCleanly: spaceLeft >= baseW,
      order: 1,
    });

    // 3. Below anchor (shrink maxHeight to available spaceBelow if >= minH so it never climbs onto anchor)
    var belowCapH = spaceBelow >= baseH
      ? null
      : (spaceBelow >= minH ? Math.floor(spaceBelow) : null);
    var belowEffH = belowCapH != null ? Math.min(baseH, belowCapH) : baseH;
    candidates.push({
      placement: "bottom",
      left: centeredX,
      top: clamp(aBottom + gap, gap, vh - belowEffH - gap),
      width: baseW,
      height: belowEffH,
      maxHeight: belowCapH,
      fitsCleanly: spaceBelow >= belowEffH,
      order: 2,
    });

    // 4. Above anchor (shrink maxHeight to available spaceAbove if >= minH so it never drops onto anchor)
    var aboveCapH = spaceAbove >= baseH
      ? null
      : (spaceAbove >= minH ? Math.floor(spaceAbove) : null);
    var aboveEffH = aboveCapH != null ? Math.min(baseH, aboveCapH) : baseH;
    candidates.push({
      placement: "top",
      left: centeredX,
      top: clamp(aTop - aboveEffH - gap, gap, vh - aboveEffH - gap),
      width: baseW,
      height: aboveEffH,
      maxHeight: aboveCapH,
      fitsCleanly: spaceAbove >= aboveEffH,
      order: 3,
    });

    var pointer = opts.pointer || null;
    candidates.forEach(function (c) {
      c.overlap = overlapArea(c, anchorBox);
      c.hitsPointer = containsPoint(c, pointer);
    });

    candidates.sort(function (a, b) {
      // Never cover the live pointer if any alternative avoids it
      if (a.hitsPointer !== b.hitsPointer) return a.hitsPointer ? 1 : -1;
      // Prefer zero overlap with the hovered card
      var aZero = a.overlap === 0;
      var bZero = b.overlap === 0;
      if (aZero !== bZero) return aZero ? -1 : 1;
      // Prefer candidates that didn't need height shrinking, unless shrinking avoided overlap
      var aFull = a.maxHeight == null;
      var bFull = b.maxHeight == null;
      if (aZero && bZero && aFull !== bFull) return aFull ? -1 : 1;
      // Minimize overlap area in ultra-extreme viewports
      if (a.overlap !== b.overlap) return a.overlap - b.overlap;
      return a.order - b.order;
    });

    var best = candidates[0];
    return {
      left: Math.round(best.left),
      top: Math.round(best.top),
      placement: best.placement,
      maxHeight: best.maxHeight,
      maxWidth: maxViewportW,
    };
  }

  return {
    overlapArea: overlapArea,
    placeAroundAnchor: placeAroundAnchor,
  };
});

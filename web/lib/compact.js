/* Sticky search-console compact boundary (pure). UMD: window.TouitsuCompact.
 * Compacting hides console rows, which shortens the document above the
 * current scroll position. The browser clamps scrollY when the new document
 * cannot contain it, and removing the class afterwards does NOT restore the
 * lost scroll, so every wheel step would be reverted. The decision whether a
 * shrink is safe must therefore be made from the post-shrink scroll range,
 * never by toggling first and asking later. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuCompact = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var MIN_ROOM = 160;

  // Scroll range of the document after the console shrinks by delta.
  function newMaxAfter(docHeight, viewportH, delta) {
    return docHeight - (delta || 0) - viewportH;
  }

  // A shrink may stay only when the current scroll survives it, the user is
  // not still at the very top, and at least MIN_ROOM of scrolling remains
  // below; otherwise the transition bottoms out and feels like a reversal.
  function allow(o) {
    var y = o.scrollY || 0;
    var newMax = o.newMax;
    var headerH = o.headerH || 0;
    var minRoom = o.minRoom == null ? MIN_ROOM : o.minRoom;
    if (y > newMax + 1) return false;
    if (y < headerH + 20) return false;
    if (newMax - y < minRoom) return false;
    return true;
  }

  return {
    MIN_ROOM: MIN_ROOM,
    newMaxAfter: newMaxAfter,
    allow: allow,
  };
});

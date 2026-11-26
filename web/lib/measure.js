/* Pure, frame-height stabilization logic.
 * UMD so it loads as a classic browser script (window.TouitsuMeasure)
 * and as a CommonJS module for `node --test`. No DOM access here. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuMeasure = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  /* Resolve a stable iframe height from a raw content measurement.
   *
   * Idempotent: repeated calls with the same `measured` yield the same
   * height (padding is NOT accumulated across calls). Output is clamped to
   * [min, max], so even a pathological measurement that tracks the frame's
   * own height (dictionary CSS `html,body{height:100%}`) converges to `max`
   * instead of growing without bound. `epsilon` provides hysteresis so tiny
   * oscillations do not trigger a resize -> measure -> resize feedback loop. */
  function nextFrameHeight(measured, opts) {
    opts = opts || {};
    var padding = opts.padding || 0;
    var min = opts.min == null ? 40 : opts.min;
    var max = opts.max == null ? 1200 : opts.max;
    var current = opts.current || 0;
    var epsilon = opts.epsilon == null ? 2 : opts.epsilon;
    var target = Math.min(Math.max(measured + padding, min), max);
    var changed = Math.abs(target - current) > epsilon;
    var scroll = measured + padding > max;
    return { height: target, changed: changed, scroll: scroll };
  }

  return { nextFrameHeight: nextFrameHeight };
});
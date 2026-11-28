/* Fixed-scale coverage/收录度 bar helpers (pure). */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuFrequency = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function coverage(count, total) {
    var c = Math.max(0, Number(count) || 0);
    var t = Math.max(1, Number(total) || 0);
    var maxRef = Math.max(5, t);
    var pct = Math.max(0, Math.min(100, (c / maxRef) * 100));
    var tier = c <= 0 ? "zero" : c >= Math.max(5, t * 0.6) ? "high"
      : c >= Math.max(2, t * 0.25) ? "mid" : "low";
    return { pct: pct, tier: tier, text: c + "/" + t + " 部收录", count: c, total: t };
  }

  function corpus(count, rank, words) {
    var c = Math.max(0, Number(count) || 0);
    var r = Number(rank) || 0;
    var w = Math.max(1, Number(words) || 1);
    if (!c) return null;
    var pct = r ? Math.max(0, Math.min(100, (1 - (r - 1) / w) * 100)) : 0;
    var tier = !r ? "low" : r <= Math.max(1, w * 0.1) ? "high"
      : r <= Math.max(2, w * 0.35) ? "mid" : "low";
    return {
      pct: pct,
      tier: tier,
      text: r ? "#" + r + " · " + c + " 次" : c + " 次",
      count: c,
      rank: r,
      words: w,
    };
  }

  return { coverage: coverage, corpus: corpus };
});

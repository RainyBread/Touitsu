/* Result word index (pure). UMD: window.TouitsuResultIndex + CommonJS.
 * Word-level table of contents for the current result set, never a second
 * dictionary list: unique headwords in first-seen order. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuResultIndex = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  function uniqueKeys(results) {
    var out = [];
    (results || []).forEach(function (r) {
      var k = r && r.key;
      if (k && out.indexOf(k) < 0) out.push(k);
    });
    return out;
  }

  function shouldShow(count, threshold) {
    // The index is useful with two words; only a single-word result hides it.
    var t = threshold == null ? 2 : threshold;
    return (count || 0) >= t;
  }

  function activeKey(keys, key) {
    return (keys || []).indexOf(key) >= 0 ? key : "";
  }

  return {
    uniqueKeys: uniqueKeys,
    shouldShow: shouldShow,
    activeKey: activeKey,
  };
});

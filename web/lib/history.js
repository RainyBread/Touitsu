/* Pure navigation history stack (jump trail / breadcrumb).
 * UMD: window.TouitsuHistory + CommonJS. Immutable reducers. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuHistory = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  var CAP = 50;

  function empty() {
    return { stack: [], index: -1 };
  }
  function push(h, word) {
    word = (word || "").trim();
    if (!word) return h;
    var stack = h.stack.slice(0, h.index + 1); // truncate forward branch
    if (stack[stack.length - 1] === word) return { stack: stack, index: stack.length - 1 };
    stack.push(word);
    if (stack.length > CAP) stack = stack.slice(stack.length - CAP);
    return { stack: stack, index: stack.length - 1 };
  }
  /* Append a whole batch after the current entry and point the index at the
   * first new word. The batch keeps its own order (consecutive duplicates
   * are already removed by the batch parser), so history positions can be
   * mapped back to trail node ids. Forward entries are truncated. */
  function pushMany(h, words) {
    var list = [];
    (words || []).forEach(function (w) {
      w = typeof w === "string" ? w.trim() : "";
      if (w) list.push(w);
    });
    if (!list.length) return { hist: h, startIndex: -1 };
    var stack = h.stack.slice(0, h.index + 1);
    var first = stack.length;
    stack = stack.concat(list);
    var dropped = Math.max(0, stack.length - CAP);
    if (dropped) stack = stack.slice(dropped);
    var index = Math.max(0, first - dropped);
    return { hist: { stack: stack, index: index }, startIndex: index };
  }

  function back(h) {
    if (h.index <= 0) return { hist: h, word: null };
    var i = h.index - 1;
    return { hist: { stack: h.stack, index: i }, word: h.stack[i] };
  }
  function forward(h) {
    if (h.index >= h.stack.length - 1) return { hist: h, word: null };
    var i = h.index + 1;
    return { hist: { stack: h.stack, index: i }, word: h.stack[i] };
  }
  function current(h) {
    return h.index >= 0 ? h.stack[h.index] : null;
  }
  function canBack(h) { return h.index > 0; }
  function canForward(h) { return h.index < h.stack.length - 1; }

  return {
    CAP: CAP, empty: empty, push: push, pushMany: pushMany,
    back: back, forward: forward,
    current: current, canBack: canBack, canForward: canForward,
  };
});
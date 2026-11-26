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
    CAP: CAP, empty: empty, push: push, back: back, forward: forward,
    current: current, canBack: canBack, canForward: canForward,
  };
});
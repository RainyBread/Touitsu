/* Command palette filtering (pure). UMD: window.TouitsuCommands + CommonJS. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuCommands = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  function filterCommands(commands, query) {
    var q = (query || "").trim().toLowerCase();
    if (!q) return commands.slice();
    return commands.filter(function (c) {
      return (
        (c.label || "").toLowerCase().indexOf(q) >= 0 ||
        (c.keywords || "").toLowerCase().indexOf(q) >= 0 ||
        (c.id || "").toLowerCase().indexOf(q) >= 0
      );
    });
  }
  function moveSelection(index, delta, length) {
    if (length <= 0) return -1;
    return (index + delta + length) % length;
  }
  return { filterCommands: filterCommands, moveSelection: moveSelection };
});
const test = require("node:test");
const assert = require("node:assert/strict");
const M = require("./masonry.js");

test("spanForHeight converts pixels to row spans with gap", () => {
  assert.equal(M.spanForHeight(8, 8, 12), 1);
  assert.equal(M.spanForHeight(20, 8, 12), 2);
  assert.equal(M.spanForHeight(21, 8, 12), 2);
  assert.equal(M.spanForHeight(41, 8, 12), 3);
  assert.equal(M.spanForHeight(0, 8, 12), 1);
});

test("columnsForWidth is bounded by card width and max", () => {
  assert.equal(M.columnsForWidth(300, 320, 3), 1);
  assert.equal(M.columnsForWidth(640, 320, 3), 2);
  assert.equal(M.columnsForWidth(1200, 320, 3), 3);
  assert.equal(M.columnsForWidth(0, 320, 3), 1);
});

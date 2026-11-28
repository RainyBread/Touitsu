const { test } = require("node:test");
const assert = require("node:assert");
const R = require("./resultindex.js");

test("uniqueKeys preserves first-seen word order", () => {
  assert.deepEqual(
    R.uniqueKeys([
      { key: "猫" }, { key: "犬" }, { key: "猫" }, { key: "" },
    ]),
    ["猫", "犬"]
  );
});

test("shouldShow hides only a single-word result by default", () => {
  assert.equal(R.shouldShow(0), false);
  assert.equal(R.shouldShow(1), false);
  assert.equal(R.shouldShow(2), true);
  assert.equal(R.shouldShow(6, 10), false);
});

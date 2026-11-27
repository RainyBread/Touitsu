const test = require("node:test");
const assert = require("node:assert/strict");
const F = require("./frequency.js");

test("coverage uses a fixed total-based scale and tiers", () => {
  const low = F.coverage(1, 20);
  const high = F.coverage(18, 20);
  assert.equal(low.total, 20);
  assert.equal(low.tier, "low");
  assert.equal(high.tier, "high");
  assert.equal(high.pct, 90);
  assert.equal(F.coverage(0, 20).tier, "zero");
  assert.match(high.text, /18\/20/);
});

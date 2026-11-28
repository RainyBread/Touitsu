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

test("corpus rank/count produces a rank-scaled bar and text", () => {
  const top = F.corpus(1200, 1, 50000);
  assert.equal(top.tier, "high");
  assert.equal(top.rank, 1);
  assert.match(top.text, /#1/);
  assert.match(top.text, /1200/);
  assert.ok(top.pct >= 99);
  assert.equal(F.corpus(0, 0, 50000), null);
  const tail = F.corpus(2, 45000, 50000);
  assert.equal(tail.tier, "low");
  assert.ok(tail.pct < 20);
});

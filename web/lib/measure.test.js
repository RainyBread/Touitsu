const { test } = require("node:test");
const assert = require("node:assert");
const { nextFrameHeight } = require("./measure.js");

test("idempotent: same measurement does not change an already-set height", () => {
  const r = nextFrameHeight(500, { current: 500 });
  assert.equal(r.height, 500);
  assert.equal(r.changed, false);
});

test("clamps to max so tall content scrolls inside the frame", () => {
  assert.equal(nextFrameHeight(5000, { max: 1200 }).height, 1200);
});

test("enforces min for empty content", () => {
  assert.equal(nextFrameHeight(0, { min: 40 }).height, 40);
});

test("epsilon hysteresis ignores sub-pixel oscillation", () => {
  assert.equal(nextFrameHeight(501, { current: 500, epsilon: 2 }).changed, false);
  assert.equal(nextFrameHeight(510, { current: 500, epsilon: 2 }).changed, true);
});

test("REGRESSION: feedback loop (measured tracks current height) stays bounded", () => {
  // Worst case: dictionary CSS makes content height equal the frame height.
  // The old code added +8 every cycle and grew forever. With padding=0 the
  // loop must settle immediately; with padding>0 the max clamp must bound it.
  for (const padding of [0, 8]) {
    let current = 100;
    let stableAt = -1;
    for (let i = 0; i < 500; i++) {
      const measured = current; // feedback: content height == frame height
      const r = nextFrameHeight(measured, { current, padding, max: 1200 });
      if (!r.changed) {
        stableAt = i;
        break;
      }
      current = r.height;
      assert.ok(current <= 1200, "height must never exceed max");
    }
    assert.ok(stableAt >= 0, "loop must converge (padding=" + padding + ")");
    assert.ok(current <= 1200);
  }
});

test("REGRESSION: repeated identical measurements never accumulate padding", () => {
  let current = 0;
  for (let i = 0; i < 100; i++) {
    const r = nextFrameHeight(300, { current, padding: 0 });
    current = r.height;
  }
  assert.equal(current, 300);
});

test("short content fully expands without scroll; tall content scrolls", () => {
  assert.equal(nextFrameHeight(300, { max: 1200 }).scroll, false);
  assert.equal(nextFrameHeight(1200, { max: 1200 }).scroll, false);
  assert.equal(nextFrameHeight(5000, { max: 1200 }).scroll, true);
});
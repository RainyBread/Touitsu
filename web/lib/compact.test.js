const { test } = require("node:test");
const assert = require("node:assert");
const C = require("./compact.js");

const base = { scrollY: 1000, headerH: 60, minRoom: 160 };

test("allow keeps the shrink when there is room below", () => {
  assert.equal(C.allow({ ...base, newMax: 5000 }), true);
  assert.equal(C.allow({ ...base, newMax: 2000 }), true);
});

test("allow refuses a shrink the browser would clamp", () => {
  // The medium page from the bug report: y=300, compact document max=256.
  assert.equal(C.allow({ ...base, scrollY: 300, newMax: 256 }), false);
  assert.equal(C.allow({ ...base, scrollY: 257, newMax: 256 }), false);
});

test("allow refuses when the shrink bottoms out immediately", () => {
  assert.equal(C.allow({ ...base, scrollY: 250, newMax: 256 }), false);
  assert.equal(C.allow({ ...base, scrollY: 200, newMax: 360 }), true);
  assert.equal(C.allow({ ...base, scrollY: 201, newMax: 360 }), false);
});

test("allow refuses while the console would still sit at the top", () => {
  assert.equal(C.allow({ ...base, scrollY: 79, newMax: 5000 }), false);
  assert.equal(C.allow({ ...base, scrollY: 80, newMax: 5000 }), true);
});

test("newMaxAfter projects the compact scroll range", () => {
  assert.equal(C.newMaxAfter(1298, 800, 242), 256);
  assert.equal(C.newMaxAfter(5000, 800, 0), 4200);
});

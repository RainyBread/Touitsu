"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const position = require("../content/position.js");

const viewport = { width: 1000, height: 800 };

test("places the stack above the selection and centered", () => {
  const rect = { left: 400, top: 300, width: 200, height: 20, bottom: 320 };
  const out = position.computePosition(
    rect,
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.deepEqual(out, { left: 350, top: 192 });
});

test("flips below when above would overflow", () => {
  const rect = { left: 400, top: 50, width: 200, height: 20, bottom: 70 };
  const out = position.computePosition(
    rect,
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.equal(out.left, 350);
  assert.equal(out.top, 78);
});

test("clamps horizontally to both viewport edges", () => {
  const leftEdge = position.computePosition(
    { left: 0, top: 300, width: 20, height: 20, bottom: 320 },
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.equal(leftEdge.left, 8);

  const rightEdge = position.computePosition(
    { left: 980, top: 300, width: 20, height: 20, bottom: 320 },
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.equal(rightEdge.left, 692);
});

test("clamps vertically when the popup is taller than the viewport", () => {
  const out = position.computePosition(
    { left: 400, top: 400, width: 100, height: 20, bottom: 420 },
    { width: 300, height: 900 },
    viewport,
    8
  );
  assert.equal(out.top, 8);
});

test("accepts a rect without bottom and defaults to top + height", () => {
  const out = position.computePosition(
    { left: 400, top: 50, width: 200, height: 20 },
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.equal(out.top, 78);
});

test("handles a zero-width selection rect", () => {
  const out = position.computePosition(
    { left: 500, top: 400, width: 0, height: 0 },
    { width: 200, height: 40 },
    viewport,
    8
  );
  assert.deepEqual(out, { left: 400, top: 352 });
});

test("zoomed viewport caps height above the selection instead of covering it", () => {
  const rect = { left: 120, top: 240, width: 220, height: 28, bottom: 268 };
  const out = position.computePosition(
    rect,
    { width: 360, height: 520 },
    { width: 480, height: 420 },
    8
  );
  assert.equal(out.placement, "top");
  assert.ok(out.maxHeight > 0);
  assert.ok(out.top + out.maxHeight <= rect.top - 8 + 1);
  assert.ok(out.maxHeight <= rect.top - 16);
});

test("zoomed viewport near the top uses the roomier bottom side with cap", () => {
  const rect = { left: 100, top: 120, width: 220, height: 28, bottom: 148 };
  const out = position.computePosition(
    rect,
    { width: 360, height: 520 },
    { width: 480, height: 560 },
    8
  );
  assert.equal(out.placement, "bottom");
  assert.ok(out.maxHeight > 0);
  assert.ok(out.top >= rect.bottom + 8);
});

test("normal placements omit maxHeight so the legacy shape is unchanged", () => {
  const out = position.computePosition(
    { left: 400, top: 300, width: 200, height: 20, bottom: 320 },
    { width: 300, height: 100 },
    viewport,
    8
  );
  assert.equal("maxHeight" in out, false);
});

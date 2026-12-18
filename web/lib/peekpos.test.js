"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const PeekPos = require("./peekpos.js");

test("wide viewport places peek to the right of the hovered card without overlap", () => {
  const anchor = { left: 200, top: 180, width: 180, height: 64 };
  const pop = { width: 340, height: 210 };
  const vp = { width: 1280, height: 800 };
  const pos = PeekPos.placeAroundAnchor(anchor, pop, vp);
  assert.equal(pos.placement, "right");
  assert.equal(pos.left, 388);
  assert.equal(PeekPos.overlapArea({ left: pos.left, top: pos.top, width: pop.width, height: pop.height }, anchor), 0);
});

test("right-edge card flips peek cleanly to the left", () => {
  const anchor = { left: 980, top: 180, width: 180, height: 64 };
  const pop = { width: 340, height: 210 };
  const vp = { width: 1280, height: 800 };
  const pos = PeekPos.placeAroundAnchor(anchor, pop, vp);
  assert.equal(pos.placement, "left");
  assert.equal(pos.left, 632);
  assert.equal(PeekPos.overlapArea({ left: pos.left, top: pos.top, width: pop.width, height: pop.height }, anchor), 0);
});

test("REGRESSION: zoomed/cramped page with middle card flips below instead of covering the card", () => {
  // Simulates 175%-200% browser zoom (~640x520 CSS px), hovering the middle card:
  // Neither left (220px) nor right (220px) can fit a 340px-wide peek card.
  const anchor = { left: 220, top: 190, width: 200, height: 68 };
  const pop = { width: 340, height: 200 };
  const vp = { width: 640, height: 520 };
  const pointer = { x: 310, y: 220 };
  const pos = PeekPos.placeAroundAnchor(anchor, pop, vp, { pointer });

  assert.equal(pos.placement, "bottom");
  assert.ok(pos.top >= anchor.top + anchor.height + 8, "peek sits strictly below the hovered card");
  const effH = pos.maxHeight != null ? Math.min(pop.height, pos.maxHeight) : pop.height;
  assert.equal(
    PeekPos.overlapArea({ left: pos.left, top: pos.top, width: pop.width, height: effH }, anchor),
    0,
    "peek must have zero overlap with the hovered middle card"
  );
});

test("zoomed/cramped page near bottom flips above and caps maxHeight to avoid overlapping card", () => {
  const anchor = { left: 210, top: 260, width: 200, height: 68 };
  const pop = { width: 340, height: 280 };
  const vp = { width: 620, height: 400 };
  const pointer = { x: 300, y: 290 };
  const pos = PeekPos.placeAroundAnchor(anchor, pop, vp, { pointer });

  assert.equal(pos.placement, "top");
  assert.ok(pos.maxHeight != null && pos.maxHeight <= anchor.top - 16);
  const effH = Math.min(pop.height, pos.maxHeight);
  assert.ok(pos.top + effH <= anchor.top - 8 + 1);
  assert.equal(
    PeekPos.overlapArea({ left: pos.left, top: pos.top, width: pop.width, height: effH }, anchor),
    0
  );
});

test("never places peek under the live mouse pointer when a non-pointer slot exists", () => {
  const anchor = { left: 180, top: 180, width: 220, height: 70 };
  const pop = { width: 320, height: 180 };
  const vp = { width: 580, height: 500 };
  const pointer = { x: 280, y: 215 };
  const pos = PeekPos.placeAroundAnchor(anchor, pop, vp, { pointer });
  const effH = pos.maxHeight != null ? Math.min(pop.height, pos.maxHeight) : pop.height;
  const inside =
    pointer.x >= pos.left &&
    pointer.x <= pos.left + pop.width &&
    pointer.y >= pos.top &&
    pointer.y <= pos.top + effH;
  assert.equal(inside, false);
});

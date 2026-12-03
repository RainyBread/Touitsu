"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const state = require("../vendor/searchstate.js");

test("cleanSelection collapses whitespace and rejects empty text", () => {
  assert.equal(state.cleanSelection(""), null);
  assert.equal(state.cleanSelection("   "), null);
  assert.equal(state.cleanSelection(null), null);
  assert.equal(state.cleanSelection(undefined), null);
  assert.equal(state.cleanSelection("こんにちは\n世界"), "こんにちは 世界");
  assert.equal(state.cleanSelection("  猫  "), "猫");
});

test("cleanSelection keeps long selections (no length cap)", () => {
  const text = "あ".repeat(500);
  assert.equal(state.cleanSelection(text), text);
});

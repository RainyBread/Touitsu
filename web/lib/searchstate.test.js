const { test } = require("node:test");
const assert = require("node:assert");
const S = require("./searchstate.js");

test("defaults are sane", () => {
  const d = S.defaults();
  assert.deepEqual(d.selectedTags, []);
  assert.equal(d.tagMode, "any");
  assert.equal(d.matchMode, "full");
});

test("normalizeState merges valid raw over defaults", () => {
  const s = S.normalizeState({ selectedTags: ["ja_zh", "ja_zh", "grammar"], tagMode: "all" });
  assert.deepEqual(s.selectedTags, ["ja_zh", "grammar"]);
  assert.equal(s.tagMode, "all");
  assert.equal(s.matchMode, "full");
});

test("normalizeState rejects bad enums and types", () => {
  const s = S.normalizeState({ tagMode: "bogus", matchMode: "nope", selectedTags: "x", recents: 5 });
  assert.equal(s.tagMode, "any");
  assert.equal(s.matchMode, "full");
  assert.deepEqual(s.selectedTags, []);
  assert.deepEqual(s.recents, []);
});

test("normalizeState survives null/corrupt payload", () => {
  assert.deepEqual(S.normalizeState(null).selectedTags, []);
  assert.deepEqual(S.normalizeState("garbage").selectedTags, []);
});

test("pushRecent dedupes, fronts, and caps", () => {
  let r = [];
  r = S.pushRecent(r, "猫");
  r = S.pushRecent(r, "犬");
  r = S.pushRecent(r, "猫");
  assert.deepEqual(r, ["猫", "犬"]);
  for (let i = 0; i < 30; i++) r = S.pushRecent(r, "w" + i);
  assert.equal(r.length, S.MAX_RECENTS);
  assert.equal(r[0], "w29");
});

test("pushRecent ignores empty", () => {
  assert.deepEqual(S.pushRecent(["a"], "  "), ["a"]);
});

test("cleanSelection normalizes and rejects bad selections", () => {
  assert.equal(S.cleanSelection("  猫  "), "猫");
  assert.equal(S.cleanSelection("引き\n上げる"), "引き 上げる");
  assert.equal(S.cleanSelection(""), null);
  assert.equal(S.cleanSelection("   "), null);
  assert.equal(S.cleanSelection("x".repeat(41)), null);
  assert.equal(S.cleanSelection(null), null);
});
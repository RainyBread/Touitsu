const { test } = require("node:test");
const assert = require("node:assert");
const S = require("./searchstate.js");

test("defaults are sane and persistent opt-ins stay predictable", () => {
  const d = S.defaults();
  assert.deepEqual(d.selectedTags, []);
  assert.equal(d.tagSelectMode, "multi");
  assert.equal(d.matchMode, "full");
  assert.equal(d.autoSearch, false);
  assert.equal(d.inlineSuggest, false);
  assert.equal(d.selectionReading, true);
  assert.equal(d.advancedOpen, null);
  assert.equal(d.advancedTouched, false);
  assert.equal(d.group, "");
  assert.equal(d.dictFilter, "");
  assert.equal(d.ankiAudio, false);
  assert.equal(d.sideIndexCollapsed, false);
  assert.equal(d.recommendRotation, 0);
  assert.equal(d.recommendDay, "");
  assert.equal(d.recommendFamiliar, "");
});

test("normalizeState validates the daily recommendation rotation", () => {
  assert.equal(S.normalizeState({ recommendRotation: 3 }).recommendRotation, 3);
  assert.equal(S.normalizeState({ recommendRotation: -1 }).recommendRotation, 0);
  assert.equal(S.normalizeState({ recommendRotation: "3" }).recommendRotation, 0);
  assert.equal(S.normalizeState({ recommendDay: "2026-12-03" }).recommendDay, "2026-12-03");
  assert.equal(S.normalizeState({ recommendDay: "03/12/2026" }).recommendDay, "");
  assert.equal(S.normalizeState({ recommendFamiliar: "猫,犬" }).recommendFamiliar, "猫,犬");
  assert.equal(S.normalizeState({ recommendFamiliar: 1 }).recommendFamiliar, "");
});

test("normalizeState keeps explicit group and single-dictionary scope separate", () => {
  const g = S.normalizeState({ group: "JLPT", dictFilter: "" });
  assert.equal(g.group, "JLPT");
  assert.equal(g.dictFilter, "");
  const d = S.normalizeState({ group: "", dictFilter: "abc123" });
  assert.equal(d.group, "");
  assert.equal(d.dictFilter, "abc123");
  assert.equal(S.normalizeState({ dictFilter: 5 }).dictFilter, "");
  assert.equal(S.normalizeState({ ankiAudio: true }).ankiAudio, true);
  assert.equal(S.normalizeState({ ankiAudio: "yes" }).ankiAudio, false);
  assert.equal(S.normalizeState({ selectionReading: false }).selectionReading, false);
  assert.equal(S.normalizeState({ selectionReading: "yes" }).selectionReading, true);
});

test("normalizeState migrates old tagMode to multi and keeps valid fields", () => {
  const s = S.normalizeState({ selectedTags: ["ja_zh", "ja_zh", "grammar"], tagMode: "all" });
  assert.deepEqual(s.selectedTags, ["ja_zh", "grammar"]);
  assert.equal(s.tagSelectMode, "multi");
  assert.equal(s.matchMode, "full");
  assert.equal(s.autoSearch, false);
});

test("normalizeState never treats v1 advancedOpen:false as an explicit choice", () => {
  const s = S.normalizeState({ advancedOpen: false });
  assert.equal(s.advancedOpen, null);
  assert.equal(s.advancedTouched, false);
  const v2 = S.normalizeState({ uiVersion: 2, advancedOpen: false, advancedTouched: true });
  assert.equal(v2.advancedOpen, false);
  assert.equal(v2.advancedTouched, true);
  assert.equal(S.normalizeState({ matchMode: "content" }).matchMode, "content");
});

test("normalizeState rejects bad enums and types", () => {
  const s = S.normalizeState({ tagSelectMode: "bogus", matchMode: "nope", selectedTags: "x", recents: 5 });
  assert.equal(s.tagSelectMode, "multi");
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
  assert.equal(S.cleanSelection("x".repeat(41)), "x".repeat(41));
  assert.equal(S.cleanSelection("x".repeat(501)), "x".repeat(501));
  assert.equal(S.cleanSelection(null), null);
});
test("single tag mode normalizes persisted multi selection to one", () => {
  const s = S.normalizeState({ tagSelectMode: "single", selectedTags: ["a", "b", "c"] });
  assert.deepEqual(s.selectedTags, ["a"]);
});

test("pitch mode defaults to inflected and validates persisted values", () => {
  assert.equal(S.defaults().pitchMode, "inflected");
  assert.equal(S.normalizeState({}).pitchMode, "inflected");
  assert.equal(S.normalizeState({ pitchMode: "lemma" }).pitchMode, "lemma");
  assert.equal(S.normalizeState({ pitchMode: "garbage" }).pitchMode, "inflected");
});

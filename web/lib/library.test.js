const { test } = require("node:test");
const assert = require("node:assert");
const L = require("./library.js");

const REG = {
  ja_zh: { label: "日中", order: 10 },
  grammar: { label: "语法", order: 50 },
  pitch: { label: "音调", order: 60 },
};
const DICTS = [
  { id: "1", name: "A", tags: ["pitch", "grammar"], priority: 2 },
  { id: "2", name: "B", tags: ["ja_zh"], priority: 1 },
  { id: "3", name: "C", tags: [], priority: 0 },
  { id: "4", name: "D", tags: ["grammar"], priority: 0 },
];

test("primaryTag picks smallest order", () => {
  assert.equal(L.primaryTag(DICTS[0], REG), "grammar");
  assert.equal(L.primaryTag(DICTS[2], REG), L.UNGROUPED);
});

test("groupDictionaries: each dict in exactly one shelf, ordered", () => {
  const shelves = L.groupDictionaries(DICTS, REG);
  const tags = shelves.map((s) => s.tag);
  assert.deepEqual(tags, ["ja_zh", "grammar", L.UNGROUPED]);
  const total = shelves.reduce((n, s) => n + s.dicts.length, 0);
  assert.equal(total, DICTS.length);
  const grammar = shelves.find((s) => s.tag === "grammar");
  assert.deepEqual(grammar.dicts.map((d) => d.id), ["4", "1"]); // priority asc
});

test("groupDictionaries readable labels, no internal leak for ungrouped", () => {
  const shelves = L.groupDictionaries(DICTS, REG);
  assert.equal(shelves.find((s) => s.tag === "ja_zh").label, "日中");
  assert.equal(shelves.find((s) => s.tag === L.UNGROUPED).label, "未分组");
});

test("includeEmpty adds empty shelves for drop targets", () => {
  const shelves = L.groupDictionaries(DICTS, REG, true);
  const pitch = shelves.find((s) => s.tag === "pitch");
  assert.ok(pitch && pitch.dicts.length === 0);
});

test("filterDicts by name case-insensitive", () => {
  assert.deepEqual(L.filterDicts(DICTS, "a").map((d) => d.id), ["1"]);
  assert.equal(L.filterDicts(DICTS, "").length, 4);
  assert.equal(L.filterDicts(DICTS, "zzz").length, 0);
});
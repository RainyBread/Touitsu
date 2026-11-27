const { test } = require("node:test");
const assert = require("node:assert");
const T = require("./tags.js");
const { displayTag, sortedTags, UNKNOWN } = T;

const REG = {
  ja_zh: { label: "日中", color: "#D64545", bg: "#FDECEC", order: 10 },
  grammar: { label: "语法", color: "#8A5CF6", bg: "#F2EDFE", order: 50 },
  unknown: { label: "未分类", color: "#5C6673", bg: "#EEF0F3", order: 999 },
};

test("known tag resolves to readable label", () => {
  assert.equal(displayTag("ja_zh", REG).label, "日中");
});

test("REGRESSION: unknown internal id never leaks as label", () => {
  const out = displayTag("ja_zh_internal_secret", REG);
  assert.notEqual(out.label, "ja_zh_internal_secret");
  assert.equal(out.label, "未分类");
  assert.ok(out.color.startsWith("#"));
});

test("empty registry still gives a safe fallback", () => {
  const out = displayTag("anything", {});
  assert.equal(out.label, "未分类");
});

test("sortedTags orders by order and excludes unknown", () => {
  assert.deepEqual(sortedTags(REG), ["ja_zh", "grammar"]);
});

const ALL = ["a", "b", "c", "d", "e"];

test("toggleTag adds then removes", () => {
  assert.deepEqual(T.toggleTag([], "b"), ["b"]);
  assert.deepEqual(T.toggleTag(["b"], "b"), []);
  assert.deepEqual(T.toggleTag(["a", "c"], "b"), ["a", "c", "b"]);
});

test("selectAll / clear / invert", () => {
  assert.deepEqual(T.selectAll(ALL), ALL);
  assert.deepEqual(T.clearSelection(), []);
  assert.deepEqual(T.invertSelection(ALL, ["a", "c"]), ["b", "d", "e"]);
});

test("rangeBetween inclusive both directions", () => {
  assert.deepEqual(T.rangeBetween(ALL, "b", "d"), ["b", "c", "d"]);
  assert.deepEqual(T.rangeBetween(ALL, "d", "b"), ["b", "c", "d"]);
});

test("plain click toggles and keeps other selections", () => {
  const r = T.applyClick(ALL, ["a"], "c", {}, "a");
  assert.deepEqual(r.selected, ["a", "c"]);
  assert.equal(r.anchor, "c");
});

test("shift+click selects range (replace)", () => {
  const r = T.applyClick(ALL, ["a"], "d", { shift: true }, "b");
  assert.deepEqual(r.selected, ["b", "c", "d"]);
  assert.equal(r.anchor, "b");
});

test("ctrl+shift+click unions range with existing", () => {
  const r = T.applyClick(ALL, ["a"], "d", { shift: true, ctrl: true }, "b");
  assert.deepEqual(r.selected, ["a", "b", "c", "d"]);
});

test("ctrl+click toggles single", () => {
  const r = T.applyClick(ALL, ["a", "b"], "b", { ctrl: true }, "a");
  assert.deepEqual(r.selected, ["a"]);
});

test("shift without anchor falls back to toggle", () => {
  const r = T.applyClick(ALL, [], "c", { shift: true }, null);
  assert.deepEqual(r.selected, ["c"]);
});
test("single mode replaces the selection with the clicked tag", () => {
  assert.deepEqual(T.applyClickMode(["a", "b"], ["a"], "b", "single"), {
    selected: ["b"], anchor: "b",
  });
  assert.deepEqual(T.applyClickMode(["a", "b"], ["a"], "a", "single"), {
    selected: ["a"], anchor: "a",
  });
});

test("multi mode keeps toggle semantics", () => {
  assert.deepEqual(T.applyClickMode(["a", "b"], ["a"], "b", "multi").selected, ["a", "b"]);
  assert.deepEqual(T.applyClickMode(["a", "b"], ["a", "b"], "b", "multi").selected, ["a"]);
});

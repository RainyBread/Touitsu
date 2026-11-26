const { test } = require("node:test");
const assert = require("node:assert");
const { displayTag, sortedTags, UNKNOWN } = require("./tags.js");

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
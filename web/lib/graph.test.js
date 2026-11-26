const { test } = require("node:test");
const assert = require("node:assert");
const G = require("./graph.js");

const REG = {
  ja_zh: { label: "日中", color: "#D64545", order: 10 },
  grammar: { label: "语法", color: "#8A5CF6", order: 50 },
};
const RESULTS = [
  { dict_id: "1", dict_name: "A", tags: ["ja_zh"], key: "猫", html: "a" },
  { dict_id: "2", dict_name: "B", tags: ["grammar"], key: "猫", html: "b" },
  { dict_id: "3", dict_name: "C", tags: ["ja_zh"], key: "猫", html: "c" },
];

test("deterministic: same input same coords", () => {
  const a = G.radialLayout(RESULTS, REG, { query: "猫" });
  const b = G.radialLayout(RESULTS, REG, { query: "猫" });
  assert.deepEqual(a, b);
});

test("center is query, categories sorted by order", () => {
  const g = G.radialLayout(RESULTS, REG, { query: "猫" });
  assert.equal(g.query, "猫");
  assert.equal(g.cx, g.width / 2);
  assert.deepEqual(g.categories.map((c) => c.tag), ["ja_zh", "grammar"]);
  assert.equal(g.categories[0].label, "日中");
});

test("edges connect center->category->dict", () => {
  const g = G.radialLayout(RESULTS, REG, {});
  assert.ok(g.edges.some((e) => e.from === "center" && e.to === "cat:ja_zh"));
  assert.ok(g.edges.some((e) => e.from === "cat:ja_zh" && e.to.startsWith("dict:")));
});

test("aggregation +N when over cap", () => {
  const many = [];
  for (let i = 0; i < 10; i++)
    many.push({ dict_id: "d" + i, dict_name: "D" + i, tags: ["ja_zh"], key: "猫", html: "x" });
  const g = G.radialLayout(many, REG, { cap: 6 });
  const cat = g.categories[0];
  assert.equal(cat.dicts.length, 6);
  assert.equal(cat.aggregate.count, 4);
});

test("empty results yields no categories", () => {
  const g = G.radialLayout([], REG, {});
  assert.equal(g.categories.length, 0);
});
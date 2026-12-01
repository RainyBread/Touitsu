const { test } = require("node:test");
const assert = require("node:assert");
const T = require("./trail.js");

test("trail push creates a root and a child under the current node", () => {
  let t = T.empty();
  t = T.push(t, { word: "猫" });
  t = T.push(t, { word: "犬", source: "猫が好き" });
  assert.equal(t.nodes.length, 2);
  assert.equal(t.nodes[0].parentId, null);
  assert.equal(t.nodes[1].parentId, t.nodes[0].id);
  assert.equal(T.current(t).word, "犬");
  assert.equal(t.nodes[1].source, "猫が好き");
});

test("trail ignores consecutive duplicate words", () => {
  let t = T.push(T.empty(), { word: "猫" });
  const before = t.nodes.length;
  t = T.push(t, { word: "猫" });
  assert.equal(t.nodes.length, before);
});

test("trail ordered exposes depth and focus moves without adding", () => {
  let t = T.empty();
  t = T.push(t, { word: "猫" });
  t = T.push(t, { word: "犬" });
  t = T.push(t, { word: "鳥" });
  const rows = T.ordered(t);
  assert.deepEqual(rows.map((r) => r.word), ["猫", "犬", "鳥"]);
  assert.deepEqual(rows.map((r) => r.depth), [0, 1, 2]);
  const focused = T.focus(t, "犬");
  assert.equal(focused.nodes.length, 3);
  assert.equal(T.current(focused).word, "犬");
});

test("focus on an unknown word leaves the trail unchanged", () => {
  const t = T.push(T.empty(), { word: "猫" });
  const same = T.focus(t, "犬");
  assert.equal(same, t);
});

test("trail caps nodes without losing the current node", () => {
  let t = T.empty();
  for (let i = 0; i < T.CAP + 5; i++) t = T.push(t, { word: "w" + i });
  assert.equal(t.nodes.length, T.CAP);
  assert.equal(T.current(t).word, "w" + (T.CAP + 4));
  assert.ok(t.nodes.every((n) => typeof n.id === "string"));
});

test("ordered groups each branch under its parent (depth-first)", () => {
  let t = T.empty();
  t = T.push(t, { word: "猫" });
  t = T.push(t, { word: "犬" });
  t = T.push(t, { word: "鳥" });
  t = T.focus(t, "猫");
  t = T.push(t, { word: "魚" });
  t = T.focus(t, "犬");
  t = T.push(t, { word: "孫" });
  const rows = T.ordered(t);
  assert.deepEqual(rows.map((r) => r.word), ["猫", "犬", "鳥", "孫", "魚"]);
  assert.deepEqual(rows.map((r) => r.depth), [0, 1, 2, 2, 1]);
});

test("focusId targets the exact node even with duplicate words", () => {
  let t = T.empty();
  t = T.push(t, { word: "猫" });
  const first = T.current(t);
  t = T.push(t, { word: "犬" });
  t = T.push(t, { word: "猫" });
  const second = T.current(t);
  assert.notEqual(first.id, second.id);
  t = T.focusId(t, first.id);
  assert.equal(T.current(t).id, first.id);
});

test("pushBatch adds parallel siblings and parks on the first word", () => {
  let t = T.push(T.empty(), { word: "前" });
  const before = T.current(t);
  const r = T.pushBatch(t, {
    words: ["猫", "犬", "鳥"], batchId: "b1", source: "连续查词",
  });
  t = r.trail;
  assert.equal(r.ids.length, 3);
  assert.equal(T.current(t).word, "猫");
  assert.equal(T.current(t).id, r.ids[0]);
  const added = t.nodes.slice(1);
  assert.deepEqual(added.map((n) => n.parentId), [before.id, before.id, before.id]);
  assert.deepEqual(added.map((n) => n.word), ["猫", "犬", "鳥"]);
  assert.ok(added.every((n) => n.kind === "batch" && n.batchId === "b1"));
  assert.equal(T.depth(t, added[0]), 1);
  assert.equal(T.depth(t, added[2]), 1);
  const rows = T.ordered(t);
  assert.deepEqual(rows.map((n) => n.word), ["前", "猫", "犬", "鳥"]);
  assert.equal(rows[1].batchId, "b1");
});

test("pushBatch from an empty trail creates roots without chaining", () => {
  const r = T.pushBatch(T.empty(), { words: ["a", "b"], batchId: "b2" });
  assert.deepEqual(r.trail.nodes.map((n) => n.parentId), [null, null]);
  assert.deepEqual(r.ids, r.trail.nodes.map((n) => n.id));
});

test("pushBatch keeps repeated words as distinct nodes", () => {
  const r = T.pushBatch(T.empty(), { words: ["猫", "犬", "猫"], batchId: "b3" });
  assert.equal(r.trail.nodes.length, 3);
  assert.equal(r.trail.nodes[2].word, "猫");
  assert.notEqual(r.ids[0], r.ids[2]);
  assert.equal(T.current(r.trail).id, r.ids[0]);
});

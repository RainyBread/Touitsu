const { test } = require("node:test");
const assert = require("node:assert");
const H = require("./history.js");

test("push advances and dedupes consecutive", () => {
  let h = H.empty();
  h = H.push(h, "猫");
  h = H.push(h, "犬");
  h = H.push(h, "犬");
  assert.deepEqual(h.stack, ["猫", "犬"]);
  assert.equal(H.current(h), "犬");
});

test("back / forward navigate", () => {
  let h = H.push(H.push(H.empty(), "猫"), "犬");
  let b = H.back(h);
  assert.equal(b.word, "猫");
  assert.ok(H.canForward(b.hist));
  let f = H.forward(b.hist);
  assert.equal(f.word, "犬");
  assert.equal(H.forward(f.hist).word, null);
  assert.equal(H.back(H.back(b.hist).hist).word, null);
});

test("push after back truncates forward branch", () => {
  let h = H.push(H.push(H.push(H.empty(), "a"), "b"), "c");
  h = H.back(h).hist; // at b
  h = H.push(h, "d");
  assert.deepEqual(h.stack, ["a", "b", "d"]);
});

test("cap limits stack length", () => {
  let h = H.empty();
  for (let i = 0; i < 80; i++) h = H.push(h, "w" + i);
  assert.equal(h.stack.length, H.CAP);
  assert.equal(H.current(h), "w79");
});

test("empty push ignored", () => {
  assert.deepEqual(H.push(H.empty(), "  ").stack, []);
});

test("pushMany appends a batch and parks the index on its first word", () => {
  const r = H.pushMany(H.empty(), ["猫", "犬", "鳥"]);
  assert.deepEqual(r.hist.stack, ["猫", "犬", "鳥"]);
  assert.equal(r.hist.index, 0);
  assert.equal(r.startIndex, 0);
  assert.equal(H.current(r.hist), "猫");
  assert.equal(H.forward(r.hist).word, "犬");
});

test("pushMany truncates forward branch and starts at the first new word", () => {
  let h = H.push(H.push(H.push(H.empty(), "a"), "b"), "c");
  h = H.back(h).hist; // at b
  const r = H.pushMany(h, ["d", "e"]);
  assert.deepEqual(r.hist.stack, ["a", "b", "d", "e"]);
  assert.equal(r.hist.index, 2);
  assert.equal(H.current(r.hist), "d");
  assert.equal(r.startIndex, 2);
});

test("pushMany keeps batch duplicates for exact position mapping", () => {
  const r = H.pushMany(H.push(H.empty(), "猫"), ["猫", "犬"]);
  assert.deepEqual(r.hist.stack, ["猫", "猫", "犬"]);
  assert.equal(r.hist.index, 1);
  assert.equal(r.startIndex, 1);
});

test("pushMany cap shifts the start index with the surviving words", () => {
  let h = H.empty();
  for (let i = 0; i < H.CAP; i++) h = H.push(h, "w" + i);
  const r = H.pushMany(h, ["a", "b"]);
  assert.equal(r.hist.stack.length, H.CAP);
  assert.equal(r.hist.stack[H.CAP - 2], "a");
  assert.equal(r.hist.stack[H.CAP - 1], "b");
  assert.equal(r.hist.index, H.CAP - 2);
  assert.equal(r.startIndex, H.CAP - 2);
});

test("pushMany with no words leaves history untouched", () => {
  const h = H.push(H.empty(), "猫");
  const r = H.pushMany(h, [" ", ""]);
  assert.equal(r.hist, h);
  assert.equal(r.startIndex, -1);
});
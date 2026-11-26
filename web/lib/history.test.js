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
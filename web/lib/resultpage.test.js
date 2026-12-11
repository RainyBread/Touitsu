const { test } = require("node:test");
const assert = require("node:assert");
const P = require("./resultpage.js");

test("prefixByKey does not split a shared word group", () => {
  const rows = [];
  for (let i = 0; i < 10; i++) rows.push({ key: "猫", dict_id: `d${i}` });
  rows.push({ key: "犬", dict_id: "d0" });
  const visible = P.prefixByKey(rows, 5);
  assert.equal(visible.length, 10);
  assert.equal(visible.every((r) => r.key === "猫"), true);
});

test("prefixByKey stops before a new key after the limit", () => {
  const rows = [
    { key: "A" }, { key: "A" }, { key: "B" }, { key: "C" },
  ];
  assert.deepEqual(P.prefixByKey(rows, 2).map((r) => r.key), ["A", "A"]);
  assert.deepEqual(P.prefixByKey(rows, 3).map((r) => r.key), ["A", "A", "B"]);
});

test("nextLimit grows by a page and clamps to the total", () => {
  assert.equal(P.nextLimit(40, 590, 40), 80);
  assert.equal(P.nextLimit(580, 590, 40), 590);
  assert.equal(P.nextLimit(0, 0, 40), 40);
  assert.equal(P.nextLimit(10, 5, 40), 5);
});

test("empty and malformed inputs stay inert", () => {
  assert.deepEqual(P.prefixByKey(null, 40), []);
  assert.deepEqual(P.prefixByKey([], 40), []);
  assert.equal(P.PAGE_SIZE, 40);
});

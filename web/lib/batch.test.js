const { test } = require("node:test");
const assert = require("node:assert");
const B = require("./batch.js");

test("parse splits half-width, full-width, tab and newline separators", () => {
  assert.deepEqual(B.parse("猫 犬 鳥").words, ["猫", "犬", "鳥"]);
  assert.deepEqual(B.parse("猫　犬").words, ["猫", "犬"]); // U+3000
  assert.deepEqual(B.parse(" 猫\t犬\r\n鳥 ").words, ["猫", "犬", "鳥"]);
  assert.deepEqual(B.parse("").words, []);
  assert.deepEqual(B.parse("   ").words, []);
});

test("parse trims empty segments and collapses consecutive duplicates", () => {
  assert.deepEqual(B.parse("猫  犬 ").words, ["猫", "犬"]);
  assert.deepEqual(B.parse("猫 猫 犬 猫").words, ["猫", "犬", "猫"]);
  assert.equal(B.parse("猫 猫 犬").segments, 3);
});

test("parse keeps spaces inside double quotes", () => {
  const p = B.parse('"New York" 猫');
  assert.deepEqual(p.words, ["New York", "猫"]);
  assert.deepEqual(p.quoted, [true, false]);
  assert.equal(p.singleQuoted, false);
  assert.deepEqual(B.parse('“New York” 猫').words, ["New York", "猫"]);
});

test("single fully quoted phrase is marked for unwrapping", () => {
  const p = B.parse(' "New York" ');
  assert.deepEqual(p.words, ["New York"]);
  assert.equal(p.singleQuoted, true);
  assert.equal(B.parse("“New York”").singleQuoted, true);
  assert.equal(B.parse('"猫" "猫"').singleQuoted, false);
  assert.equal(B.parse("New York").singleQuoted, false);
});

test("single quotes are ordinary characters", () => {
  assert.deepEqual(B.parse("don't stop").words, ["don't", "stop"]);
});

test("unbalanced quote keeps the remainder as one word", () => {
  assert.deepEqual(B.parse('"New York 猫').words, ["New York 猫"]);
  assert.equal(B.parse('"New York 猫').singleQuoted, false);
});

test("overLimit reflects more than MAX_WORDS surviving words", () => {
  const eleven = Array.from({ length: 11 }, (_, i) => "w" + i).join(" ");
  assert.equal(B.parse(eleven).overLimit, true);
  assert.equal(B.parse(eleven).words.length, 11);
  assert.equal(B.parse("w0 w0 w1 w2").overLimit, false);
  assert.equal(B.MAX_WORDS, 10);
});

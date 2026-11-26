const { test } = require("node:test");
const assert = require("node:assert");
const P = require("./pitch.js");

test("splitMorae handles small vowels and special morae", () => {
  assert.deepEqual(P.splitMorae("ネコ"), ["ネ", "コ"]);
  assert.deepEqual(P.splitMorae("タベル"), ["タ", "ベ", "ル"]);
  assert.deepEqual(P.splitMorae("ニッポン"), ["ニ", "ッ", "ポ", "ン"]);
  assert.deepEqual(P.splitMorae("キャ"), ["キャ"]);
  assert.deepEqual(P.splitMorae("コーヒー"), ["コ", "ー", "ヒ", "ー"]);
});

test("pitchPattern atamadaka / nakadaka / odaka / heiban", () => {
  assert.deepEqual(P.pitchPattern(2, 1), ["H", "L"]); // 頭高 猫
  assert.deepEqual(P.pitchPattern(3, 2), ["L", "H", "L"]); // 中高 食べる
  assert.deepEqual(P.pitchPattern(2, 2), ["L", "H"]); // 尾高 橋
  assert.deepEqual(P.pitchPattern(2, 0), ["L", "H"]); // 平板
  assert.deepEqual(P.pitchPattern(3, 0), ["L", "H", "H"]);
});

test("typeLabel", () => {
  assert.equal(P.typeLabel(2, 1), "頭高");
  assert.equal(P.typeLabel(3, 2), "中高");
  assert.equal(P.typeLabel(2, 2), "尾高");
  assert.equal(P.typeLabel(2, 0), "平板");
  assert.equal(P.typeLabel(2, null), "？");
});

test("unknown nucleus yields empty pattern", () => {
  assert.deepEqual(P.pitchPattern(2, null), []);
});
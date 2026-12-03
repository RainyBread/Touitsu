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

test("toHiragana converts katakana readings and keeps long vowels", () => {
  assert.equal(P.toHiragana("ソウチョウ"), "そうちょう");
  assert.equal(P.toHiragana("トーキョー"), "とーきょー");
  assert.equal(P.toHiragana("ヴァイオリン"), "ゔぁいおりん");
  assert.equal(P.toHiragana(""), "");
});

test("splitMorae groups hiragana small kana but keeps っ/ー as morae", () => {
  assert.deepEqual(P.splitMorae("うわぐすり"), ["う", "わ", "ぐ", "す", "り"]);
  assert.deepEqual(P.splitMorae("きょう"), ["きょ", "う"]);
  assert.deepEqual(P.splitMorae("がっこう"), ["が", "っ", "こ", "う"]);
  assert.deepEqual(P.splitMorae("コーヒー"), ["コ", "ー", "ヒ", "ー"]);
});

test("accentSegments marks the mora carrying the accent", () => {
  const uwag = P.accentSegments("うわぐすり", "3");
  assert.deepEqual(uwag.map((s) => s.text), ["う", "わ", "ぐ", "す", "り"]);
  assert.deepEqual(uwag.map((s) => s.hit), [false, false, true, false, false]);
  assert.equal(uwag.map((s) => s.text).join(""), "うわぐすり");
});

test("accentSegments leaves heiban / unknown / out-of-range unmarked", () => {
  assert.deepEqual(P.accentSegments("そうちょう", "0").filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("そうちょう", null).filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("たべる", "").filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("たべる", "*").filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("たべる", "9").filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("", "1"), []);
});

test("accentSegments uses the first of multiple accent values", () => {
  assert.deepEqual(P.accentSegments("ところ", "3,0").map((s) => s.hit),
    [false, false, true]);
  assert.deepEqual(P.accentSegments("ところ", "0,3").filter((s) => s.hit), []);
  assert.deepEqual(P.accentSegments("とりあつかう", "0,5").filter((s) => s.hit), []);
});

test("accentSegments marks first mora for atamadaka and last for odaka", () => {
  assert.deepEqual(P.accentSegments("ねこ", "1").map((s) => s.hit), [true, false]);
  assert.deepEqual(P.accentSegments("はし", "2").map((s) => s.hit), [false, true]);
  assert.deepEqual(P.accentSegments("きょう", "1").map((s) => s.hit), [true, false]);
});

test("small capsule label caps at 50 content words; ribbon stays complete", () => {
  const morphemes = Array.from({ length: 51 }, () => ({
    surface: "猫", pos1: "名詞", kana: "ネコ", kana_base: "ネコ", accent: "0",
  }));
  const parts = P.labelParts(morphemes);
  assert.equal(parts.length, 50);
  assert.equal(P.labelText(parts).split("　").length, 50);
  assert.equal(P.tokenSegments(morphemes).filter((s) => s.content).length, 51);
});

test("writingParts prefers orthographic kana over pronunciation", () => {
  const parts = P.writingParts([
    { surface: "後天性", pos1: "名詞", kana: "コウテンセイ",
      kana_base: "コウテンセイ", pron: "コーテンセー", accent: "0" },
    { surface: "の", pos1: "助詞", kana: "ノ", accent: null },
  ]);
  assert.equal(parts[0].text, "こうてんせい");
  assert.equal(parts[0].accent, "0");
  assert.equal(parts[0].content, true);
  assert.equal(parts[1].text, "の");
  assert.equal(parts[1].content, false);
  assert.equal(parts[1].accent, null);
});

test("writingParts keeps all morphemes and content accents", () => {
  const parts = P.writingParts([
    { surface: "その", pos1: "連体詞", kana: "ソノ", accent: "0" },
    { surface: "後", pos1: "名詞", kana: "アト", accent: "1" },
  ]);
  assert.deepEqual(parts.map((p) => p.text), ["その", "あと"]);
  assert.deepEqual(parts.map((p) => p.content), [true, true]);
  assert.deepEqual(parts.map((p) => p.accent), ["0", "1"]);
});

test("writingParts skips tokens without orthographic kana", () => {
  assert.deepEqual(P.writingParts([
    { surface: "*", pos1: "補助記号", pron: "ー" },
  ]), []);
  assert.deepEqual(P.writingParts(null), []);
});

test("labelParts carries per-word accent segments for the capsule", () => {
  const parts = P.labelParts([
    { surface: "上薬", pos1: "名詞", kana_base: "ウワグスリ", accent: "3" },
    { surface: "を", pos1: "助詞", kana_base: "ヲ" },
    { surface: "猫", pos1: "名詞", kana_base: "ネコ", accent: "1" },
  ]);
  assert.equal(P.labelText(parts), "うわぐすり[3]　ねこ[1]");
  assert.deepEqual(parts[0].segments.map((s) => s.hit),
    [false, false, true, false, false]);
  assert.equal(parts[0].segments[2].text, "ぐ");
  assert.deepEqual(parts[1].segments.map((s) => s.hit), [true, false]);
});

test("lemmaLabel uses the restored form's kanaBase and accent", () => {
  assert.equal(P.lemmaLabel([
    { surface: "食べ", lemma: "食べる", pos1: "動詞", pos2: "一般",
      kana_base: "タベル", accent: "2", nucleus: 2 },
    { surface: "させ", pos1: "助動詞", pos2: "*", kana_base: "サセル", accent: null },
    { surface: "た", pos1: "助動詞", pos2: "*", kana_base: "タ", accent: null },
  ]), "たべる[2]");
});

test("lemmaLabel keeps each independent content word's accent", () => {
  assert.equal(P.lemmaLabel([
    { surface: "猫", pos1: "名詞", pos2: "普通名詞", kana_base: "ネコ", accent: "1", nucleus: 1 },
    { surface: "が", pos1: "助詞", pos2: "格助詞", kana_base: "ガ", accent: null },
    { surface: "好き", pos1: "形状詞", pos2: "一般", kana_base: "スキ", accent: "2", nucleus: 2 },
  ]), "ねこ[1]　すき[2]");
});

test("lemmaLabel keeps dependent verbs for wider coverage", () => {
  assert.equal(P.lemmaLabel([
    { surface: "取り扱っ", pos1: "動詞", pos2: "一般", kana_base: "トリアツカウ", accent: "0,5" },
    { surface: "て", pos1: "助詞", pos2: "接続助詞", kana_base: "テ", accent: null },
    { surface: "いる", pos1: "動詞", pos2: "非自立可能", kana_base: "イル", accent: "0" },
  ]), "とりあつかう[0,5]　いる[0]");
});

test("lemmaLabel handles a lone dependent word and hides non-content text", () => {
  assert.equal(P.lemmaLabel([
    { surface: "来", pos1: "動詞", pos2: "非自立可能", kana_base: "クル", accent: "1" },
    { surface: "た", pos1: "助動詞", pos2: "*", kana_base: "タ", accent: null },
  ]), "くる[1]");
  assert.equal(P.lemmaLabel([
    { surface: "です", pos1: "助動詞", pos2: "*", kana_base: "デス", accent: null },
    { surface: "か", pos1: "助詞", pos2: "終助詞", kana_base: "カ", accent: null },
  ]), "");
  assert.equal(P.lemmaLabel([]), "");
});

test("lemmaLabel covers every content word in a phrase", () => {
  assert.equal(P.lemmaLabel([
    { surface: "人", pos1: "名詞", pos2: "普通名詞", kana_base: "ヒト", accent: "0" },
    { surface: "を", pos1: "助詞", pos2: "格助詞", kana_base: "ヲ", accent: null },
    { surface: "感動", pos1: "名詞", pos2: "普通名詞", kana_base: "カンドウ", accent: "0" },
    { surface: "さ", pos1: "動詞", pos2: "非自立可能", kana_base: "スル", accent: "0" },
    { surface: "せる", pos1: "助動詞", pos2: "*", kana_base: "セル", accent: null },
    { surface: "所", pos1: "名詞", pos2: "普通名詞", kana_base: "トコロ", accent: "3,0" },
    { surface: "が", pos1: "助詞", pos2: "格助詞", kana_base: "ガ", accent: null },
    { surface: "ある", pos1: "動詞", pos2: "非自立可能", kana_base: "アル", accent: "1" },
  ]), "ひと[0]　かんどう[0]　する[0]　ところ[3,0]　ある[1]");
});

test("tokenSegments keeps sentence order and marks content words", () => {
  const segs = P.tokenSegments([
    { surface: "人", lemma: "人", pos1: "名詞", pos2: "普通名詞", c_form: "*", kana_base: "ヒト", accent: "0" },
    { surface: "を", lemma: "を", pos1: "助詞", pos2: "格助詞", kana_base: "ヲ", accent: null },
    { surface: "さ", lemma: "為る", pos1: "動詞", pos2: "非自立可能", c_form: "未然形-一般", kana_base: "スル", accent: "0" },
    { surface: "せる", lemma: "せる", pos1: "助動詞", pos2: "*", kana_base: "セル", accent: null },
  ]);
  assert.equal(segs.length, 4);
  assert.equal(segs[0].content, true);
  assert.equal(segs[0].reading, "ひと");
  assert.equal(segs[1].content, false);
  assert.equal(segs[2].inflected, true);
  assert.equal(segs[2].word, "する");
  assert.equal(segs[3].content, false);
});

test("tokenSegments chooses a lookup word that matches what is shown", () => {
  const segs = P.tokenSegments([
    { surface: "人", lemma: "人", pos1: "名詞", kana_base: "ヒト", accent: "0" },
    { surface: "さ", lemma: "為る", pos1: "動詞", c_form: "未然形-一般", kana_base: "スル", accent: "0" },
    { surface: "ある", lemma: "有る", pos1: "動詞", kana_base: "アル", accent: "1" },
    { surface: "アメリカ", lemma: "アメリカ", pos1: "名詞", kana_base: "アメリカ", accent: null },
    { surface: "食べ", lemma: "食べる", pos1: "動詞", c_form: "未然形-一般", kana_base: "タベル", accent: "2" },
  ]);
  assert.deepEqual(segs.map((s) => s.word), ["人", "する", "ある", "アメリカ", "食べる"]);
});

test("tokenSegments drops entries with neither surface nor reading", () => {
  assert.deepEqual(P.tokenSegments([{ surface: "", pron: "*" }]), []);
  assert.deepEqual(P.tokenSegments(null), []);
});

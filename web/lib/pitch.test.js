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

test("inflected kana segments expose a lemma-first lookup with surface fallback", () => {
  const segs = P.inflectedSegments([
    { surface: "たべ", lemma: "食べる", pos1: "動詞", c_form: "連用形-一般",
      kana: "タベ", kana_base: "タベル", accent: "2" },
    { surface: "いっ", lemma: "言う", pos1: "動詞", c_form: "連用形-促音便",
      kana: "イッ", kana_base: "イウ", accent: "0" },
    { surface: "し", lemma: "為る", pos1: "動詞", c_form: "連用形-一般",
      kana: "シ", kana_base: "スル", accent: "0" },
    { surface: "こ", lemma: "来る", pos1: "動詞", c_form: "未然形-一般",
      kana: "コ", kana_base: "クル", accent: "1" },
    { surface: "ある", lemma: "有る", pos1: "動詞", kana: "アル",
      kana_base: "アル", accent: "1" },
    { surface: "アメリカ", lemma: "アメリカ", pos1: "名詞",
      kana: "アメリカ", kana_base: "アメリカ" },
    { surface: "サボっ", lemma: "サボる", pos1: "動詞", c_form: "連用形-促音便",
      kana: "サボッ", kana_base: "サボル", accent: "2" },
    { surface: "食べ", lemma: "食べる", pos1: "動詞", c_form: "未然形-一般",
      kana: "タベ", kana_base: "タベル", accent: "2" },
    { surface: "たかかっ", lemma: "高い", pos1: "形容詞", c_form: "連用形-促音便",
      kana: "タカカッ", kana_base: "タカイ", accent: "2" },
  ]);
  assert.deepEqual(segs.map((s) => s.lookup),
    ["たべる", "いう", "する", "くる", "ある", "アメリカ", "サボる", "食べる", "たかい"]);
  assert.deepEqual(P.peekQueries(segs[0]), ["たべる", "たべ"]);
  assert.deepEqual(P.peekQueries({ lookup: "食べる", word: "食べる" }), ["食べる"]);
  assert.deepEqual(P.peekQueries(null), []);
});

/* ---------- inflected pitch ---------- */

function tok(surface, pos1, opts) {
  opts = opts || {};
  return {
    surface: surface,
    lemma: opts.lemma || surface,
    pos1: pos1,
    pos2: opts.pos2 || "*",
    c_type: opts.c_type || "*",
    c_form: opts.c_form || "*",
    kana: opts.kana || null,
    kana_base: opts.kana_base || opts.kana || null,
    pron: opts.pron || opts.kana || null,
    accent: opts.accent == null ? null : String(opts.accent),
  };
}

function inflectedLabel(morphemes) {
  return P.labelText(P.labelPartsInflected(morphemes));
}

test("accentNumber keeps heiban 0 and parses the first multi-value", () => {
  assert.equal(P.accentNumber("0"), 0);
  assert.equal(P.accentNumber("3,0"), 3);
  assert.equal(P.accentNumber("0,5"), 0);
  assert.equal(P.accentNumber(null), null);
  assert.equal(P.accentNumber("*"), null);
});

test("inflected capsule covers the 助ける OJAD table", () => {
  const stem = () => tok("助け", "動詞", {
    lemma: "助ける", c_type: "下一段-カ行", c_form: "連用形-一般",
    kana: "タスケ", kana_base: "タスケル", accent: 3,
  });
  const te = () => tok("て", "助詞", { pos2: "接続助詞", kana: "テ" });
  const ta = () => tok("た", "助動詞", {
    c_type: "助動詞-タ", c_form: "終止形-一般", kana: "タ",
  });
  const tai = () => tok("たい", "助動詞", {
    c_type: "助動詞-タイ", c_form: "終止形-一般", kana: "タイ",
  });
  const masu = () => tok("ます", "助動詞", {
    c_type: "助動詞-マス", c_form: "終止形-一般", kana: "マス",
  });
  const masa = () => tok("ませ", "助動詞", {
    c_type: "助動詞-マス", c_form: "未然形-一般", kana: "マセ",
  });
  const mashi = () => tok("まし", "助動詞", {
    c_type: "助動詞-マス", c_form: "連用形-一般", kana: "マシ",
  });
  const n = () => tok("ん", "助動詞", {
    c_type: "助動詞-ヌ", c_form: "終止形-撥音便", kana: "ン",
  });
  const rareru = () => tok("られる", "助動詞", {
    c_type: "助動詞-レル", c_form: "終止形-一般", kana: "ラレル",
  });
  const saseru = () => tok("させる", "助動詞", {
    c_type: "下一段-サ行", c_form: "終止形-一般", kana: "サセル",
  });
  const nai = () => tok("ない", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "終止形-一般", kana: "ナイ",
  });

  assert.equal(inflectedLabel([stem()]), "たすけ[2]");
  assert.equal(inflectedLabel([stem(), te()]), "たすけて[2]");
  assert.equal(inflectedLabel([stem(), ta()]), "たすけた[2]");
  assert.equal(inflectedLabel([stem(), nai()]), "たすけない[3]");
  assert.equal(inflectedLabel([stem(), tai()]), "たすけたい[4]");
  assert.equal(inflectedLabel([stem(), masu()]), "たすけます[4]");
  assert.equal(inflectedLabel([stem(), masa(), n()]), "たすけません[5]");
  assert.equal(inflectedLabel([stem(), mashi(), ta()]), "たすけました[4]");
  assert.equal(inflectedLabel([stem(), rareru()]), "たすけられる[5]");
  assert.equal(inflectedLabel([stem(), saseru()]), "たすけさせる[5]");
});

test("inflected capsule covers the 働く flat table", () => {
  const ta = () => tok("た", "助動詞", {
    c_type: "助動詞-タ", c_form: "終止形-一般", kana: "タ",
  });
  const nakatta = () => [
    tok("なかっ", "助動詞", {
      c_type: "助動詞-ナイ", c_form: "連用形-促音便", kana: "ナカッ",
    }),
    ta(),
  ];
  const ba = () => tok("ば", "助詞", { pos2: "接続助詞", kana: "バ" });
  const tara = () => tok("たら", "助動詞", {
    c_type: "助動詞-タ", c_form: "仮定形-一般", kana: "タラ",
  });
  const masu = () => tok("ます", "助動詞", {
    c_type: "助動詞-マス", c_form: "終止形-一般", kana: "マス",
  });
  const stem = (surface, c_form, kana) => tok(surface, "動詞", {
    lemma: "働く", c_type: "五段-カ行", c_form: c_form,
    kana: kana, kana_base: "ハタラク", accent: 0,
  });

  assert.equal(inflectedLabel([stem("働か", "未然形-一般", "ハタラカ"), ...nakatta()]),
    "はたらかなかった[5]");
  assert.equal(inflectedLabel([stem("働け", "仮定形-一般", "ハタラケ"), ba()]),
    "はたらけば[4]");
  assert.equal(inflectedLabel([stem("働い", "連用形-イ音便", "ハタライ"), tara()]),
    "はたらいたら[5]");
  assert.equal(inflectedLabel([stem("働き", "連用形-一般", "ハタラキ"), masu()]),
    "はたらきます[5]");
});

test("inflected capsule walks causative/passive/tensed chains", () => {
  const tabe = (c_form, kana) => tok("食べ", "動詞", {
    lemma: "食べる", c_type: "下一段-バ行", c_form: c_form,
    kana: kana || "タベ", kana_base: "タベル", accent: 2,
  });
  const sase = (c_form, kana) => tok("させ", "助動詞", {
    lemma: "させる", c_type: "下一段-サ行", c_form: c_form,
    kana: kana || "サセ",
  });
  const rare = (c_form, kana) => tok("られ", "助動詞", {
    lemma: "られる", c_type: "助動詞-レル", c_form: c_form,
    kana: kana || "ラレ",
  });
  const rareru = () => tok("られる", "助動詞", {
    lemma: "られる", c_type: "助動詞-レル", c_form: "終止形-一般",
    kana: "ラレル",
  });
  const ta = () => tok("た", "助動詞", {
    c_type: "助動詞-タ", c_form: "終止形-一般", kana: "タ",
  });
  const masu = () => tok("ます", "助動詞", {
    c_type: "助動詞-マス", c_form: "終止形-一般", kana: "マス",
  });
  const mashi = () => tok("まし", "助動詞", {
    c_type: "助動詞-マス", c_form: "連用形-一般", kana: "マシ",
  });
  const ba = () => tok("ば", "助詞", { pos2: "接続助詞", kana: "バ" });
  const te = () => tok("て", "助詞", { pos2: "接続助詞", kana: "テ" });
  const tara = () => tok("たら", "助動詞", {
    c_type: "助動詞-タ", c_form: "仮定形-一般", kana: "タラ",
  });

  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rare("連用形-一般"), ta(),
  ]), "たべさせられた[5]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("連用形-一般"), ta(),
  ]), "たべさせた[3]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("連用形-一般"), te(),
  ]), "たべさせて[3]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rare("連用形-一般"), te(),
  ]), "たべさせられて[5]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rare("連用形-一般"), tara(),
  ]), "たべさせられたら[5]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), rare("連用形-一般"), ta(),
  ]), "たべられた[3]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rareru(),
  ]), "たべさせられる[6]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("連用形-一般"), rare("連用形-一般"), masu(),
  ]), "たべさせられます[7]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("連用形-一般"), mashi(), ta(),
  ]), "たべさせました[5]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"),
    tok("られれ", "助動詞", {
      lemma: "られる", c_type: "助動詞-レル", c_form: "仮定形-一般",
      kana: "ラレレ",
    }), ba(),
  ]), "たべさせられれば[6]");

  const hatarakasa = tok("働かさ", "動詞", {
    lemma: "働かす", c_type: "五段-サ行", c_form: "未然形-一般",
    kana: "ハタラカサ", accent: 0,
  });
  const re = tok("れ", "助動詞", {
    lemma: "れる", c_type: "助動詞-レル", c_form: "連用形-一般", kana: "レ",
  });
  assert.equal(inflectedLabel([hatarakasa, re, ta()]), "はたらかされた[0]");
  const kakasa = tok("書かさ", "動詞", {
    lemma: "書かす", c_type: "五段-サ行", c_form: "未然形-一般",
    kana: "カカサ", accent: 2,
  });
  assert.equal(inflectedLabel([kakasa, re, ta()]), "かかされた[3]");

  const nai = () => tok("ない", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "終止形-一般", kana: "ナイ",
  });
  const nakac = () => tok("なかっ", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "連用形-促音便", kana: "ナカッ",
  });
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rare("未然形-一般"), nai(),
  ]), "たべさせられない[6]");
  assert.equal(inflectedLabel([
    tabe("未然形-一般"), sase("未然形-一般"), rare("未然形-一般"),
    nakac(), ta(),
  ]), "たべさせられなかった[6]");

  const taku = tok("たく", "助動詞", {
    c_type: "助動詞-タイ", c_form: "連用形-一般", kana: "タク",
  });
  assert.equal(inflectedLabel([tabe("連用形-一般"), taku, nai()]),
    "たべたくない[3]");

  const iru = (c_form) => tok("い", "動詞", {
    lemma: "いる", pos2: "非自立可能", c_type: "上一段-ア行",
    c_form: c_form, kana: "イ", kana_base: "イル", accent: 0,
  });
  assert.equal(inflectedLabel([tabe("連用形-一般"), te(), iru("終止形-一般"), nai()]),
    "たべて[1]　いない[0]");
  assert.equal(inflectedLabel([
    tabe("連用形-一般"), te(), iru("連用形-一般"), nakac(), ta(),
  ]), "たべて[1]　いなかった[2]");
});

test("negative forms and 連母音 te/ta follow the surface rule", () => {
  const nai = () => tok("ない", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "終止形-一般", kana: "ナイ",
  });
  const te = () => tok("て", "助詞", { pos2: "接続助詞", kana: "テ" });
  const ta = () => tok("た", "助動詞", {
    c_type: "助動詞-タ", c_form: "終止形-一般", kana: "タ",
  });
  const tara = () => tok("たら", "助動詞", {
    c_type: "助動詞-タ", c_form: "仮定形-一般", kana: "タラ",
  });

  const naru = tok("なら", "動詞", {
    lemma: "なる", c_type: "五段-ラ行", c_form: "未然形-一般",
    kana: "ナラ", kana_base: "ナル", accent: 1,
  });
  assert.equal(inflectedLabel([naru, nai()]), "ならない[2]");

  const kaeru = tok("帰ら", "動詞", {
    lemma: "帰る", c_type: "五段-ラ行", c_form: "未然形-一般",
    kana: "カエラ", kana_base: "カエル", accent: 1,
  });
  assert.equal(inflectedLabel([kaeru, nai()]), "かえらない[3]");

  const deru = tok("出", "動詞", {
    lemma: "出る", c_type: "下一段-ダ行", c_form: "未然形-一般",
    kana: "デ", kana_base: "デル", accent: 1,
  });
  assert.equal(inflectedLabel([deru, nai()]), "でない[1]");

  const miru = tok("見", "動詞", {
    lemma: "見る", c_type: "上一段-マ行", c_form: "未然形-一般",
    kana: "ミ", kana_base: "ミル", accent: 1,
  });
  assert.equal(inflectedLabel([miru, nai()]), "みない[1]");

  const kuru = tok("来", "動詞", {
    lemma: "来る", c_type: "カ行変格", c_form: "未然形-一般",
    kana: "コ", kana_base: "クル", accent: 1,
  });
  assert.equal(inflectedLabel([kuru, nai()]), "こない[1]");

  const taisuru = tok("対し", "動詞", {
    lemma: "対する", c_type: "サ行変格", c_form: "連用形-一般",
    kana: "タイシ", kana_base: "タイスル", accent: 3,
  });
  assert.equal(inflectedLabel([taisuru]), "たいし[1]");
  assert.equal(inflectedLabel([taisuru, te()]), "たいして[1]");
  assert.equal(inflectedLabel([taisuru, ta()]), "たいした[1]");
  assert.equal(inflectedLabel([taisuru, tara()]), "たいしたら[1]");

  const aisuru = tok("愛し", "動詞", {
    lemma: "愛する", c_type: "サ行変格", c_form: "連用形-一般",
    kana: "アイシ", kana_base: "アイスル", accent: 3,
  });
  assert.equal(inflectedLabel([aisuru]), "あいし[1]");
  assert.equal(inflectedLabel([aisuru, te()]), "あいして[1]");

  const kaette = tok("帰っ", "動詞", {
    lemma: "帰る", c_type: "五段-ラ行", c_form: "連用形-促音便",
    kana: "カエッ", kana_base: "カエル", accent: 1,
  });
  assert.equal(inflectedLabel([kaette, te()]), "かえって[1]");

  const kansuru = tok("関し", "動詞", {
    lemma: "関する", c_type: "サ行変格", c_form: "連用形-一般",
    kana: "カンシ", kana_base: "カンスル", accent: 3,
  });
  assert.equal(inflectedLabel([kansuru, te()]), "かんして[1]");

  const zokusuru = tok("属し", "動詞", {
    lemma: "属する", c_type: "サ行変格", c_form: "連用形-一般",
    kana: "ゾクシ", kana_base: "ゾクスル", accent: 3,
  });
  assert.equal(inflectedLabel([zokusuru, te()]), "ぞくして[2]");
});

test("inflected capsule uses the te-form for ている", () => {
  const segs = [
    tok("食べ", "動詞", {
      lemma: "食べる", c_type: "下一段-バ行", c_form: "連用形-一般",
      kana: "タベ", kana_base: "タベル", accent: 2,
    }),
    tok("て", "助詞", { pos2: "接続助詞", kana: "テ" }),
    tok("いる", "動詞", {
      lemma: "いる", pos2: "非自立可能", c_type: "上一段-ア行",
      c_form: "終止形-一般", kana: "イル", kana_base: "イル", accent: 0,
    }),
  ];
  assert.equal(inflectedLabel(segs), "たべて[1]　いる[0]");
});

test("pitch units split after particles and repeat identical accents", () => {
  const you = tok("よう", "形状詞", {
    pos2: "助動詞語幹", kana: "ヨウ", accent: 1,
  });
  const ni = tok("に", "助動詞", {
    c_type: "助動詞-ダ", c_form: "連用形-ニ", kana: "ニ",
  });
  const nara = tok("なら", "動詞", {
    lemma: "なる", pos2: "非自立可能", c_type: "五段-ラ行",
    c_form: "未然形-一般", kana: "ナラ", kana_base: "ナル", accent: 1,
  });
  const nai = tok("ない", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "終止形-一般", kana: "ナイ",
  });
  const natt = tok("なっ", "動詞", {
    lemma: "なる", pos2: "非自立可能", c_type: "五段-ラ行",
    c_form: "連用形-促音便", kana: "ナッ", kana_base: "ナル", accent: 1,
  });
  const te = tok("て", "助詞", { pos2: "接続助詞", kana: "テ" });
  const iru = tok("いる", "動詞", {
    lemma: "いる", pos2: "非自立可能", c_type: "上一段-ア行",
    c_form: "終止形-一般", kana: "イル", kana_base: "イル", accent: 0,
  });

  assert.equal(inflectedLabel([you, ni, nara, nai]),
    "ように[1]　ならない[2]");
  assert.equal(inflectedLabel([natt, te, iru]), "なって[1]　いる[0]");
  assert.equal(inflectedLabel([you, ni, natt, te, iru]),
    "ように[1]　なって[1]　いる[0]");

  const neko = tok("猫", "名詞", {
    pos2: "普通名詞", kana: "ネコ", accent: 1,
  });
  const wo = tok("を", "助詞", { pos2: "格助詞", kana: "ヲ" });
  assert.equal(inflectedLabel([neko, wo, neko, wo]),
    "ねこを[1]　ねこを[1]");
  const units = P.buildPitchUnits([neko, wo, neko, wo])
    .filter((u) => u.kind === "pitch");
  assert.equal(units.length, 2);
  assert.equal(units[0].tokens.map((t) => t.surface).join(""), "猫を");
  assert.equal(units[1].tokens.map((t) => t.surface).join(""), "猫を");

  const kore = tok("これ", "代名詞", { kana: "コレ", accent: 0 });
  const wa = tok("は", "助詞", { pos2: "係助詞", kana: "ハ" });
  const pen = tok("ペン", "名詞", { pos2: "普通名詞", kana: "ペン", accent: 1 });
  const desu = tok("です", "助動詞", {
    c_type: "助動詞-デス", c_form: "終止形-一般", kana: "デス",
  });
  assert.equal(inflectedLabel([kore, wa, pen, desu]),
    "これは[0]　ぺんです[1]");
});

test("known heiban units show [0]; unknown accents omit the bracket", () => {
  const gakko = tok("学校", "名詞", {
    pos2: "普通名詞", kana: "ガッコウ", accent: 0,
  });
  const ni = tok("に", "助詞", { pos2: "格助詞", kana: "ニ" });
  assert.equal(inflectedLabel([gakko, ni]), "がっこうに[0]");
  assert.equal(P.labelText(P.labelParts([gakko])), "がっこう[0]");
  assert.equal(
    P.inflectedSegments([gakko, ni]).find((s) => s.content).accent,
    "0"
  );

  const iru = tok("いる", "動詞", {
    lemma: "いる", pos2: "非自立可能", c_type: "上一段-ア行",
    c_form: "終止形-一般", kana: "イル", kana_base: "イル", accent: 0,
  });
  assert.equal(inflectedLabel([iru]), "いる[0]");
  assert.equal(
    P.inflectedSegments([iru]).find((s) => s.content).accent,
    "0"
  );

  const unknown = tok("謎", "名詞", {
    pos2: "普通名詞", kana: "ナゾ", accent: null,
  });
  assert.equal(inflectedLabel([unknown]), "なぞ");
  assert.equal(P.labelText(P.labelParts([unknown])), "なぞ");
  assert.equal(
    P.inflectedSegments([unknown]).find((s) => s.content).accent,
    null
  );
});

test("punctuation is a non-clickable connector and is merged", () => {
  const morphemes = [
    tok("猫", "名詞", { pos2: "普通名詞", kana: "ネコ", accent: 1 }),
    tok("が", "助詞", { pos2: "格助詞", kana: "ガ" }),
    tok("、", "補助記号", { pos2: "読点" }),
    tok("好き", "形状詞", { pos2: "一般", kana: "スキ", accent: 2 }),
    tok("。", "補助記号", { pos2: "句点" }),
    tok("「", "補助記号", { pos2: "括弧開" }),
  ];
  const segs = P.inflectedSegments(morphemes);
  const punct = segs.filter((s) => s.punct);
  assert.deepEqual(punct.map((s) => s.surface), ["、", "。「"]);
  assert.equal(punct[0].content, false);
  assert.equal(punct[0].reading, "");
  assert.equal(inflectedLabel(morphemes), "ねこが[1]　すき[2]");
  assert.equal(P.labelText(P.labelParts(morphemes)), "ねこ[1]　すき[2]");
  const lemmaSegs = P.tokenSegments(morphemes);
  assert.deepEqual(lemmaSegs.filter((s) => s.punct).map((s) => s.surface),
    ["、", "。「"]);
});

test("volitional forms always use the penultimate mora", () => {
  const vol = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "意志推量形", kana, kana_base: kanaBase, accent,
  });
  assert.equal(inflectedLabel([
    vol("なしとげよう", "成し遂げる", "五段-ラ行", "ナシトゲヨウ", "ナシトゲル", 4),
  ]), "なしとげよう[5]");
  assert.equal(inflectedLabel([
    vol("書こう", "書く", "五段-カ行", "カコウ", "カク", 1),
  ]), "かこう[2]");
  assert.equal(inflectedLabel([
    vol("置こう", "置く", "五段-カ行", "オコウ", "オク", 0),
  ]), "おこう[2]");
  assert.equal(inflectedLabel([
    vol("食べよう", "食べる", "下一段-バ行", "タベヨウ", "タベル", 2),
  ]), "たべよう[3]");
  assert.equal(inflectedLabel([
    vol("しよう", "為る", "サ行変格", "シヨウ", "スル", 0),
  ]), "しよう[2]");
  assert.equal(inflectedLabel([
    vol("働こう", "働く", "五段-カ行", "ハタラコウ", "ハタラク", 0),
  ]), "はたらこう[4]");
  assert.equal(inflectedLabel([
    vol("浴びよう", "浴びる", "上一段-バ行", "アビヨウ", "アビル", 0),
  ]), "あびよう[3]");
  assert.equal(inflectedLabel([
    vol("しよう", "為る", "サ行変格", "シヨウ", "スル", null),
  ]), "しよう[2]");
});

test("heiban imperatives take the final mora", () => {
  const imp = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "命令形", kana, kana_base: kanaBase, accent,
  });
  assert.equal(inflectedLabel([
    imp("泣け", "泣く", "五段-カ行", "ナケ", "ナク", 0),
  ]), "なけ[2]");
  assert.equal(inflectedLabel([
    imp("働け", "働く", "五段-カ行", "ハタラケ", "ハタラク", 0),
  ]), "はたらけ[4]");
  assert.equal(inflectedLabel([
    imp("置け", "置く", "五段-カ行", "オケ", "オク", 0),
  ]), "おけ[2]");
  assert.equal(inflectedLabel([
    imp("笑え", "笑う", "五段-ワア行", "ワラエ", "ワラウ", 0),
  ]), "わらえ[3]");
  assert.equal(inflectedLabel([
    imp("浴びろ", "浴びる", "上一段-バ行", "アビロ", "アビル", 0),
  ]), "あびろ[3]");
  assert.equal(inflectedLabel([
    imp("並べろ", "並べる", "下一段-バ行", "ナラベロ", "ナラベル", 0),
  ]), "ならべろ[4]");
  assert.equal(inflectedLabel([
    imp("寝ろ", "寝る", "下一段-ナ行", "ネロ", "ネル", 0),
  ]), "ねろ[2]");
  assert.equal(inflectedLabel([
    imp("しろ", "為る", "サ行変格", "シロ", "スル", 0),
  ]), "しろ[2]");
  assert.equal(inflectedLabel([
    imp("せよ", "為る", "サ行変格", "セヨ", "スル", 0),
  ]), "せよ[1]");
  // Missing aType stays unmarked: the rule only promotes a known heiban.
  assert.equal(inflectedLabel([
    imp("泣け", "泣く", "五段-カ行", "ナケ", "ナク", null),
  ]), "なけ");
});

test("potential-shaped bare stems of heiban godan verbs use rule 41", () => {
  // UniDic tags these as the potential verb's 連用形 (lemma 泣く,
  // cType 下一段, kanaBase ナケル), but standalone they are imperatives.
  const pot = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "連用形-一般", kana, kana_base: kanaBase, accent,
  });
  assert.equal(inflectedLabel([
    pot("泣け", "泣く", "下一段-カ行", "ナケ", "ナケル", 0),
  ]), "なけ[2]");
  assert.equal(inflectedLabel([
    pot("働け", "働く", "下一段-カ行", "ハタラケ", "ハタラケル", 0),
  ]), "はたらけ[4]");
  assert.equal(inflectedLabel([
    pot("笑え", "笑う", "下一段-ア行", "ワラエ", "ワラエル", 0),
  ]), "わらえ[3]");
  assert.equal(inflectedLabel([
    pot("買え", "買う", "下一段-ア行", "カエ", "カエル", 0),
  ]), "かえ[2]");
});

test("context selects continuative rules before rule 41", () => {
  const nake = (cForm) => tok("泣け", "動詞", {
    lemma: "泣く", c_type: "下一段-カ行", c_form: cForm,
    kana: "ナケ", kana_base: "ナケル", accent: 0,
  });
  const hatarake = () => tok("働け", "動詞", {
    lemma: "働く", c_type: "下一段-カ行", c_form: "連用形-一般",
    kana: "ハタラケ", kana_base: "ハタラケル", accent: 0,
  });
  const te = () => tok("て", "助詞", { pos2: "接続助詞", kana: "テ" });
  const nai = () => tok("ない", "助動詞", {
    c_type: "助動詞-ナイ", c_form: "終止形-一般", kana: "ナイ",
  });
  // 泣けない / 泣けて keep the continuation rules; only the standalone
  // 泣け is identified as the rule 41 potential/imperative shape.
  assert.equal(inflectedLabel([nake("未然形-一般"), nai()]), "なけない[0]");
  assert.equal(inflectedLabel([nake("連用形-一般"), te()]), "なけて[0]");
  assert.equal(inflectedLabel([nake("連用形-一般")]), "なけ[2]");
  assert.equal(inflectedLabel([hatarake(), te()]), "はたらけて[0]");
  assert.equal(inflectedLabel([hatarake()]), "はたらけ[4]");
});

test("true ichidan continuatives are not promoted by rule 41", () => {
  const cont = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "連用形-一般", kana, kana_base: kanaBase, accent,
  });
  assert.equal(inflectedLabel([
    cont("浴び", "浴びる", "上一段-バ行", "アビ", "アビル", 0),
  ]), "あび[0]");
  assert.equal(inflectedLabel([
    cont("食べ", "食べる", "下一段-バ行", "タベ", "タベル", 2),
  ]), "たべ[1]");
  assert.equal(inflectedLabel([
    cont("いれ", "入れる", "下一段-ラ行", "イレ", "イレル", 0),
  ]), "いれ[0]");
});

test("accented imperatives keep their dictionary nucleus", () => {
  const imp = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "命令形", kana, kana_base: kanaBase, accent,
  });
  assert.equal(inflectedLabel([
    imp("読め", "読む", "五段-マ行", "ヨメ", "ヨム", 1),
  ]), "よめ[1]");
  assert.equal(inflectedLabel([
    imp("見ろ", "見る", "上一段-マ行", "ミロ", "ミル", 1),
  ]), "みろ[1]");
  assert.equal(inflectedLabel([
    imp("起きろ", "起きる", "上一段-カ行", "オキロ", "オキル", 2),
  ]), "おきろ[2]");
  assert.equal(inflectedLabel([
    imp("来い", "来る", "カ行変格", "コイ", "クル", 1),
  ]), "こい[1]");
  assert.equal(inflectedLabel([
    imp("泳げ", "泳ぐ", "五段-ガ行", "オヨゲ", "オヨグ", 2),
  ]), "およげ[2]");
  assert.equal(inflectedLabel([
    imp("喜べ", "喜ぶ", "五段-バ行", "ヨロコベ", "ヨロコブ", 3),
  ]), "よろこべ[3]");
});

test("irregular and fused imperatives are left untouched", () => {
  const imp = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "命令形", kana, kana_base: kanaBase, accent,
  });
  // くれる/くださる/なさる/いらっしゃる have irregular くれ/ください/…
  assert.equal(inflectedLabel([
    imp("くれ", "呉れる", "下一段-カ行", "クレ", "クレル", 0),
  ]), "くれ[0]");
  assert.equal(inflectedLabel([
    imp("ください", "下さる", "五段-ラ行", "クダサイ", "クダサル", 0),
  ]), "ください[0]");
  assert.equal(inflectedLabel([
    imp("なさい", "為さる", "五段-ラ行", "ナサイ", "ナサル", 0),
  ]), "なさい[0]");
  assert.equal(inflectedLabel([
    imp("いらっしゃい", "いらっしゃる", "五段-ラ行",
      "イラッシャイ", "イラッシャル", 0),
  ]), "いらっしゃい[0]");
  // カ変 is not part of the regular e-row/ろ derivation.
  assert.equal(inflectedLabel([
    imp("来い", "来る", "カ行変格", "コイ", "クル", 0),
  ]), "こい[0]");
  // A fused imperative longer than the lemma is not a bare command.
  assert.equal(inflectedLabel([
    imp("泣けよ", "泣く", "五段-カ行", "ナケヨ", "ナク", 0),
  ]), "なけよ[0]");
});

test("volitional keeps N-1 in polite and derived chains", () => {
  const tabe = () => tok("食べ", "動詞", {
    lemma: "食べる", c_type: "下一段-バ行", c_form: "未然形-一般",
    kana: "タベ", kana_base: "タベル", accent: 2,
  });
  const saseyo = tok("させよう", "助動詞", {
    lemma: "させる", c_type: "下一段-サ行", c_form: "意志推量形", kana: "サセヨウ",
  });
  const rareyo = tok("られよう", "助動詞", {
    lemma: "られる", c_type: "助動詞-レル", c_form: "意志推量形", kana: "ラレヨウ",
  });
  const sase = tok("させ", "助動詞", {
    lemma: "させる", c_type: "下一段-サ行", c_form: "未然形-一般", kana: "サセ",
  });
  const masho = tok("ましょう", "助動詞", {
    lemma: "ます", c_type: "助動詞-マス", c_form: "意志推量形", kana: "マショー",
  });
  assert.equal(inflectedLabel([tabe(), saseyo]), "たべさせよう[5]");
  assert.equal(inflectedLabel([tabe(), sase, rareyo]), "たべさせられよう[7]");
  const tasuke = tok("助け", "動詞", {
    lemma: "助ける", c_type: "下一段-カ行", c_form: "連用形-一般",
    kana: "タスケ", kana_base: "タスケル", accent: 3,
  });
  assert.equal(inflectedLabel([tasuke, masho]), "たすけましょー[5]");
});

test("a volitional head keeps N-1 when a particle follows", () => {
  const vol = (surface, lemma, cType, kana, kanaBase, accent) => tok(surface, "動詞", {
    lemma, c_type: cType, c_form: "意志推量形", kana, kana_base: kanaBase, accent,
  });
  const to = () => tok("と", "助詞", { pos2: "格助詞", kana: "ト" });
  const ka = () => tok("か", "助詞", { pos2: "終助詞", kana: "カ" });
  assert.equal(inflectedLabel([
    vol("なしとげよう", "成し遂げる", "下一段-ガ行", "ナシトゲヨウ", "ナシトゲル", "4,0"),
    to(),
  ]), "なしとげようと[5]");
  assert.equal(inflectedLabel([
    vol("書こう", "書く", "五段-カ行", "カコウ", "カク", 1),
    to(),
  ]), "かこうと[2]");
  assert.equal(inflectedLabel([
    vol("置こう", "置く", "五段-カ行", "オコウ", "オク", 0),
    to(),
  ]), "おこうと[2]");
  assert.equal(inflectedLabel([
    vol("食べよう", "食べる", "下一段-バ行", "タベヨウ", "タベル", 2),
    to(),
  ]), "たべようと[3]");
  assert.equal(inflectedLabel([
    vol("しよう", "為る", "サ行変格", "シヨウ", "スル", 0),
    to(),
  ]), "しようと[2]");
  assert.equal(inflectedLabel([
    vol("働こう", "働く", "五段-カ行", "ハタラコウ", "ハタラク", 0),
    to(),
  ]), "はたらこうと[4]");
  assert.equal(inflectedLabel([
    vol("浴びよう", "浴びる", "上一段-バ行", "アビヨウ", "アビル", 0),
    to(),
  ]), "あびようと[3]");

  const tasuke = tok("助け", "動詞", {
    lemma: "助ける", c_type: "下一段-カ行", c_form: "連用形-一般",
    kana: "タスケ", kana_base: "タスケル", accent: 3,
  });
  const masho = tok("ましょう", "助動詞", {
    lemma: "ます", c_type: "助動詞-マス", c_form: "意志推量形", kana: "マショー",
  });
  assert.equal(inflectedLabel([tasuke, masho, ka()]), "たすけましょーか[5]");

  const tabe = tok("食べ", "動詞", {
    lemma: "食べる", c_type: "下一段-バ行", c_form: "未然形-一般",
    kana: "タベ", kana_base: "タベル", accent: 2,
  });
  const saseyo = tok("させよう", "助動詞", {
    lemma: "させる", c_type: "下一段-サ行", c_form: "意志推量形", kana: "サセヨウ",
  });
  assert.equal(inflectedLabel([tabe, saseyo, to()]), "たべさせようと[5]");
});

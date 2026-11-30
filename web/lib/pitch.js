/* Pitch-accent contour logic (pure). UMD: window.TouitsuPitch + CommonJS.
 * mora splitting + H/L pattern + accent-type label. Data (pron/nucleus)
 * comes from the backend UniDic extractor. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuPitch = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  var SMALL = "ァィゥェォャュョヮ";

  function splitMorae(pron) {
    var morae = [];
    var chars = Array.from(pron || "");
    for (var i = 0; i < chars.length; i++) {
      var ch = chars[i];
      if (SMALL.indexOf(ch) >= 0 && morae.length) {
        morae[morae.length - 1] += ch;
      } else {
        morae.push(ch);
      }
    }
    return morae;
  }

  /* H/L per mora. nucleus = mora index after which pitch drops (1-based).
   * 0 = heiban (flat), 1 = atamadaka, n = odaka, else nakadaka. */
  function pitchPattern(n, nucleus) {
    if (nucleus == null || n <= 0) return [];
    var k = Math.min(nucleus, n);
    var out = [];
    if (k === 0) {
      out.push("L");
      for (var i = 1; i < n; i++) out.push("H");
    } else if (k === 1) {
      out.push("H");
      for (var j = 1; j < n; j++) out.push("L");
    } else {
      out.push("L");
      for (var a = 1; a < k; a++) out.push("H");
      for (var b = k; b < n; b++) out.push("L");
    }
    return out;
  }

  function typeLabel(n, nucleus) {
    if (nucleus == null) return "？";
    if (nucleus === 0) return "平板";
    if (nucleus === 1) return "頭高";
    if (nucleus >= n) return "尾高";
    return "中高";
  }

  /* Katakana reading (UniDic kana/kanaBase) -> hiragana for display. */
  function toHiragana(text) {
    return Array.from(text || "").map(function (ch) {
      var code = ch.charCodeAt(0);
      return code >= 0x30a1 && code <= 0x30f6
        ? String.fromCharCode(code - 0x60)
        : ch;
    }).join("");
  }

  var CONTENT_POS = ["名詞", "動詞", "形容詞", "形状詞", "副詞", "連体詞",
    "接続詞", "感動詞", "接頭辞", "接尾辞"];

  /* Restored (lemma) reading + pitch for a selection, e.g. たべる[2].
   * Uses UniDic kanaBase/accent rather than the inflected surface. Keep
   * every content word, including dependent verbs (する/いる/ある), so
   * phrases such as 人を感動させる所がある expose all five readings;
   * particles and auxiliaries are still dropped. Words are separated by a
   * full-width space so long phrases can wrap in the capsule. */
  function lemmaLabel(morphemes) {
    var parts = [];
    (morphemes || []).forEach(function (m) {
      if (!m || CONTENT_POS.indexOf(m.pos1) < 0) return;
      var kana = toHiragana(m.kana_base || m.kana || m.pron_base || m.pron || "");
      if (!kana) return;
      var accent = m.accent;
      if (accent == null && m.nucleus != null) accent = String(m.nucleus);
      if (accent == null || accent === "" || accent === "*") parts.push(kana);
      else parts.push(kana + "[" + accent + "]");
    });
    return parts.join("　");
  }

  return {
    splitMorae: splitMorae,
    pitchPattern: pitchPattern,
    typeLabel: typeLabel,
    toHiragana: toHiragana,
    lemmaLabel: lemmaLabel,
  };
});

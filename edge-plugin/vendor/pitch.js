/* Pitch-accent contour logic (pure). UMD: window.TouitsuPitch + CommonJS.
 * mora splitting + H/L pattern + accent-type label. Data (pron/nucleus)
 * comes from the backend UniDic extractor. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuPitch = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";
  /* Kana that never start a mora on their own: きゃ/きょ, ヴァ etc. Both
   * scripts because the displayed reading has been converted to hiragana. */
  var SMALL = "ァィゥェォャュョヮぁぃぅぇぉゃゅょゎ";
  var MAX_PITCH_WORDS = 50;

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

  /* UniDic aType may be a comma-separated list ("3,0"); the first value is
   * the accepted accent for display. 0 = heiban, so there is no accented
   * mora to mark. */
  function accentNucleus(accent) {
    if (accent == null) return null;
    var first = String(accent).split(/[,\s]+/)[0];
    if (!/^\d+$/.test(first)) return null;
    var n = parseInt(first, 10);
    return n > 0 ? n : null;
  }

  /* Split a displayed reading into morae and flag the mora the accent falls
   * on (1-based nucleus): うわぐすり[3] -> う わ [ぐ] す り. Out-of-range
   * nuclei are left unmarked rather than guessed. */
  function accentSegments(reading, accent) {
    var morae = splitMorae(reading);
    var n = accentNucleus(accent);
    var hit = n != null && n <= morae.length ? n - 1 : -1;
    return morae.map(function (mora, i) {
      return { text: mora, hit: i === hit };
    });
  }

  var CONTENT_POS = ["名詞", "動詞", "形容詞", "形状詞", "副詞", "連体詞",
    "接続詞", "感動詞", "接頭辞", "接尾辞"];

  /* Normalized selection tokens for the ribbon. Content words keep their
   * restored reading/accent and a lookup word (lemma when available);
   * particles/auxiliaries stay as dimmed connectors in sentence order. */
  function tokenSegments(morphemes) {
    function clean(value) {
      return value == null || value === "*" ? "" : String(value);
    }
    return (morphemes || []).map(function (m) {
      if (!m) return null;
      var surface = clean(m.surface);
      var lemma = clean(m.lemma);
      var reading = toHiragana(
        clean(m.kana_base) || clean(m.kana) || clean(m.pron_base) || clean(m.pron)
      );
      var accent = m.accent;
      if (accent == null && m.nucleus != null) accent = String(m.nucleus);
      if (accent === "" || accent === "*") accent = null;
      var content = CONTENT_POS.indexOf(m.pos1) >= 0;
      var cForm = clean(m.c_form);
      // Inflected = conjugated form, not merely an orthographic lemma variant
      // (ある/有る and する/為る are dictionary forms and must not get 活).
      var inflected = content && !!cForm && cForm !== "*" &&
        cForm.indexOf("終止形") !== 0;
      // What to look up when a ribbon chip is clicked:
      // - kanji surface: the lemma (人/食べる/取り扱う);
      // - katakana surface: the surface (アメリカ is not あめりか);
      // - other kana: the base reading (さ→する, よかっ→よい, ある→ある),
      //   which avoids wrong orthographic lemmas such as 為る→なる.
      var hasKanji = /[㐀-鿿]/.test(surface);
      var isKatakana = /^[゠-ヿ]+$/.test(surface);
      var word;
      if (hasKanji) word = lemma || surface || reading;
      else if (isKatakana) word = surface || reading;
      else word = reading || surface || lemma;
      return {
        surface: surface,
        lemma: lemma,
        word: word,
        reading: reading,
        accent: accent,
        pos1: m.pos1 || "",
        pos2: m.pos2 || "",
        cForm: cForm,
        content: content,
        inflected: inflected,
      };
    }).filter(function (s) { return s && (s.surface || s.reading); });
  }

  /* Restored (lemma) reading + pitch for a selection, e.g. たべる[2].
   * Uses UniDic kanaBase/accent rather than the inflected surface. Keep
   * every content word, including dependent verbs (する/いる/ある), so
   * phrases such as 人を感動させる所がある expose all five readings;
   * particles and auxiliaries are still dropped. Words are separated by a
   * full-width space so long phrases can wrap in the capsule. */
  function labelParts(morphemes) {
    return tokenSegments(morphemes).filter(function (s) {
      return s.content && s.reading;
    }).slice(0, MAX_PITCH_WORDS).map(function (s) {
      return {
        reading: s.reading,
        accent: s.accent,
        segments: accentSegments(s.reading, s.accent),
      };
    });
  }

  function labelText(parts) {
    return parts.map(function (p) {
      return p.accent == null ? p.reading : p.reading + "[" + p.accent + "]";
    }).join("　");
  }

  /* Orthographic kana for a whole card (particles included), with the
   * content words' accents kept separate. Unlike tokenSegments() this
   * never uses pronunciation: ``kana`` (writing) comes first, then
   * ``kanaBase``. Used by the daily word cards so 後天性 reads こうてんせい,
   * not the pronunciation こーてんせー. */
  function writingParts(morphemes) {
    var out = [];
    (morphemes || []).forEach(function (m) {
      if (!m) return;
      var kana = m.kana || m.kana_base;
      if (!kana) return;
      var text = toHiragana(String(kana));
      if (!text) return;
      var accent = m.accent;
      if (accent == null && m.nucleus != null) accent = String(m.nucleus);
      if (accent === "" || accent === "*") accent = null;
      out.push({
        text: text,
        content: CONTENT_POS.indexOf(m.pos1) >= 0,
        accent: accent,
      });
    });
    return out;
  }

  function lemmaLabel(morphemes) {
    return labelText(labelParts(morphemes));
  }

  return {
    MAX_PITCH_WORDS: MAX_PITCH_WORDS,
    splitMorae: splitMorae,
    pitchPattern: pitchPattern,
    typeLabel: typeLabel,
    toHiragana: toHiragana,
    accentNucleus: accentNucleus,
    accentSegments: accentSegments,
    tokenSegments: tokenSegments,
    labelParts: labelParts,
    labelText: labelText,
    writingParts: writingParts,
    lemmaLabel: lemmaLabel,
  };
});

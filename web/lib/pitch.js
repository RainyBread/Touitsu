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

  function clean(value) {
    return value == null || value === "*" ? "" : String(value);
  }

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

  /* Raw first value of UniDic aType. Unlike accentNucleus(), this keeps 0
   * (heiban), which is meaningful when deriving an inflected contour. */
  function accentNumber(accent) {
    if (accent == null) return null;
    var first = String(accent).split(/[,\s]+/)[0];
    if (!/^\d+$/.test(first)) return null;
    return parseInt(first, 10);
  }

  /* UniDic aType may be a comma-separated list ("3,0"); the first value is
   * the accepted accent for display. 0 = heiban, so there is no accented
   * mora to mark. */
  function accentNucleus(accent) {
    var n = accentNumber(accent);
    return n != null && n > 0 ? n : null;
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

  var CONTENT_POS = ["名詞", "代名詞", "動詞", "形容詞", "形状詞", "副詞",
    "連体詞", "接続詞", "感動詞", "接頭辞", "接尾辞"];
  var PUNCT_POS = "補助記号";

  function isContent(m) {
    return !!m && CONTENT_POS.indexOf(clean(m.pos1)) >= 0;
  }

  /* A unit head starts a new pitch word. Dependent verbs (いる/なる/…)
   * are heads too, so なって + いる and ように + ならない split; a
   * dependent adjective (ない/よい) is an ending and stays attached. */
  function isContentHead(m) {
    if (!isContent(m)) return false;
    return !(clean(m.pos1) === "形容詞" && clean(m.pos2) === "非自立可能");
  }

  function isPunct(m) {
    return !!m && clean(m.pos1) === PUNCT_POS;
  }

  /* Surface writing kana (preferred) converted to hiragana. Falls back to
   * the base reading when UniDic leaves kana empty, and finally to the
   * surface so punctuation still has a visible form. */
  function surfaceReading(m) {
    return toHiragana(clean(m && m.kana) || clean(m && m.kana_base) ||
      clean(m && m.pron_base) || clean(m && m.pron) ||
      clean(m && m.surface));
  }

  function lemmaReading(m) {
    return toHiragana(clean(m && m.kana_base) || clean(m && m.kana) ||
      clean(m && m.pron_base) || clean(m && m.pron) ||
      clean(m && m.surface));
  }

  function verbClass(cType) {
    var t = clean(cType);
    if (t.indexOf("五段") >= 0) return "godan";
    if (t.indexOf("一段") >= 0) return "ichidan";
    if (t.indexOf("サ行変格") >= 0) return "sahen";
    if (t.indexOf("カ行変格") >= 0) return "kahen";
    return "";
  }

  /* The te/ta rule for an underived stem: godan keeps the dictionary
   * nucleus; ichidan/suru-compound with 3+ morae moves one mora earlier;
   * 2-mora ichidan and kuru/suru stay put. Heiban stays heiban. */
  function teAccent(accent, cls, lemmaMorae) {
    if (accent == null) return null;
    if (accent === 0) return 0;
    if (cls === "godan") return accent;
    if ((cls === "ichidan" || cls === "sahen") && lemmaMorae >= 3) {
      return Math.max(1, accent - 1);
    }
    return accent;
  }

  /* Rule 41 (新明解アクセント辞典): the regular imperative of a heiban
   * (A=0) verb takes the final mora: ナケ＼[2], ハタラケ＼[4],
   * アビロ＼[3]. する is シロ＼[2], literary セ＼ヨ[1]. Derive only the
   * regular shape so irregular imperatives (来い, くれ, ください,
   * なさい) and fused forms such as 泣けよ keep their current value. */
  var GODAN_IMPERATIVE = {
    "う": "え", "く": "け", "ぐ": "げ", "す": "せ", "つ": "て",
    "ぬ": "ね", "ぶ": "べ", "む": "め", "る": "れ"
  };

  function imperativeAccent(head, reading, cls, lemmaMorae) {
    var n = splitMorae(reading).length;
    if (!n || n > lemmaMorae) return null;
    var lemma = clean(head.lemma);
    if (cls === "sahen") {
      if (lemma !== "する" && lemma !== "為る") return null;
      if (reading === "しろ") return n;
      if (reading === "せよ") return Math.max(1, n - 1);
      return null;
    }
    if (cls !== "godan" && cls !== "ichidan") return null;
    var base = lemmaReading(head);
    if (!base || n !== lemmaMorae) return null;
    var regular;
    if (cls === "ichidan") {
      if (base.charAt(base.length - 1) !== "る") return null;
      regular = base.slice(0, -1) + "ろ";
    } else {
      var tail = base.charAt(base.length - 1);
      var eRow = GODAN_IMPERATIVE[tail];
      if (!eRow) return null;
      regular = base.slice(0, -1) + eRow;
    }
    return reading === regular ? n : null;
  }

  /* UniDic often reads a bare 泣け/働け/笑え as the potential verb's
   * 連用形 (lemma 泣く, cType 下一段, kanaBase ナケル), not as 命令形.
   * Shape check only: is this standalone token the potential stem of a
   * godan verb? Accent is deliberately not consulted here; form
   * identification and accent application are separate steps.
   *
   * When ない/て/ます/ば follows, the token is in a multi-token unit
   * and never reaches this check, so the continuation rules apply
   * (泣けない, 泣けて). Only a standalone token is ambiguous. The
   * surface must be the e-row of the lemma's final kana, and true
   * ichidan stems (食べる, 浴びる, 入れる) are excluded so they stay on
   * the deferred CNT-01 path. */
  var ICHIDAN_STEM_END = "いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ";

  function potentialStandalone(head, reading) {
    if (clean(head.pos1) !== "動詞") return false;
    if (verbClass(head.c_type) !== "ichidan") return false;
    var surface = clean(head.surface);
    var lemma = clean(head.lemma);
    if (!surface || !lemma || surface + "る" === lemma) return false;
    var eRow = GODAN_IMPERATIVE[lemma.charAt(lemma.length - 1)];
    if (!eRow) return false;
    var lemmaPenult = lemma.charAt(lemma.length - 2);
    if (lemma.charAt(lemma.length - 1) === "る" &&
        ICHIDAN_STEM_END.indexOf(lemmaPenult) >= 0) {
      return false;
    }
    var morae = splitMorae(reading);
    if (!morae.length || morae[morae.length - 1] !== eRow) return false;
    var base = lemmaReading(head);
    if (!base || splitMorae(base).length !== morae.length + 1) return false;
    return true;
  }

  /* Identify the form a standalone token realizes. cForm is primary;
   * context has already narrowed this to a token with no following
   * auxiliary inside its pitch unit. "potential-or-imperative" marks
   * the ambiguous 泣け/働け/笑え shape without deciding its accent or
   * calling it a potential continuative; unitAccent() applies the
   * matching rule. */
  function singleTokenForm(head, reading) {
    var cf = clean(head.c_form);
    var pos1 = clean(head.pos1);
    if (cf.indexOf("意志推量形") >= 0) return "volitional";
    if (cf.indexOf("命令形") >= 0) return "imperative";
    if (cf.indexOf("連用形") >= 0 && (pos1 === "動詞" || pos1 === "形容詞")) {
      if (pos1 === "動詞" && potentialStandalone(head, reading)) {
        return "potential-or-imperative";
      }
      return "continuative";
    }
    return "plain";
  }

  var VOWEL_ONLY = "あいうえおアイウエオ";

  function isVowelOnlyMora(mora) {
    return mora.length === 1 && VOWEL_ONLY.indexOf(mora) >= 0;
  }

  function isUnaccentableMora(mora) {
    return mora === "ん" || mora === "っ" || mora === "ー" ||
      mora === "ン" || mora === "ッ";
  }

  /* After the te/ta shift, 連母音 and ん/っ/ー can block the nucleus:
   * たいして 3 -> 2 (い) would sit on the second vowel, so move to た
   * (1); かんして 3 -> 2 (ん) cannot carry the accent, so move to か. */
  function adjustTeAccent(accent, morae) {
    if (accent == null || accent <= 0 || !morae.length) return accent;
    var idx = Math.min(accent, morae.length) - 1;
    while (idx > 0 && isUnaccentableMora(morae[idx])) idx -= 1;
    if (idx > 0 && isVowelOnlyMora(morae[idx])) {
      var start = idx;
      while (start > 0 && isVowelOnlyMora(morae[start - 1])) start -= 1;
      idx = Math.max(0, start - 1);
      while (idx > 0 && isUnaccentableMora(morae[idx])) idx -= 1;
    }
    return idx + 1;
  }

  /* The te/ta shift used for a standalone continuative. */
  function continuativeAccent(accent, cls, lemmaMorae, reading) {
    return adjustTeAccent(teAccent(accent, cls, lemmaMorae), splitMorae(reading));
  }

  function suffixKind(t) {
    if (!t) return "";
    var pos1 = clean(t.pos1);
    var pos2 = clean(t.pos2);
    var ct = clean(t.c_type);
    var s = clean(t.surface);
    var lemma = clean(t.lemma);
    if (pos1 === "助詞") {
      if (s === "て" || s === "で") return "te";
      if (s === "ば") return "ba";
      if (s === "ながら") return "nagara";
      return "";
    }
    if (pos1 === "助動詞") {
      if (clean(t.c_form).indexOf("意志推量形") >= 0) return "volitional";
      if (ct.indexOf("レル") >= 0) return "valency";
      if (ct.indexOf("下一段-サ行") >= 0 &&
          (s.indexOf("させ") === 0 || s.indexOf("せる") === 0 || s.indexOf("せ") === 0)) {
        return "valency";
      }
      if (ct.indexOf("助動詞-タ") >= 0 && ct.indexOf("助動詞-タイ") < 0) {
        if (s === "たら" || s === "だら") return "tara";
        if (s === "たり" || s === "だり") return "tari";
        return "past";
      }
      if (ct.indexOf("助動詞-ナイ") >= 0) {
        return s.indexOf("なかっ") === 0 ? "negative_past" : "negative";
      }
      if (ct.indexOf("助動詞-ヌ") >= 0) return "zu";
      if (ct.indexOf("助動詞-マス") >= 0) return "masu";
      if (ct.indexOf("助動詞-タイ") >= 0) return "tai";
      if (ct.indexOf("デス") >= 0 || ct.indexOf("助動詞-ダ") >= 0) return "copula";
      return "other";
    }
    if (pos1 === "動詞" && pos2 === "非自立可能") {
      if (s === "さす" || lemma === "さす") return "valency";
      return "dependent";
    }
    if (pos1 === "形容詞" && pos2 === "非自立可能") return "dependent";
    return "";
  }

  /* A pitch unit is a content head plus all following non-content tokens
   * (particles, auxiliaries, dependent adjectives) until the next content
   * head. This splits ようにならない into ように + ならない and
   * なっている into なって + いる, while keeping 食べさせられた together.
   * Punctuation becomes its own connector unit. */
  function buildPitchUnits(morphemes) {
    var list = Array.isArray(morphemes) ? morphemes : [];
    var units = [];
    var i = 0;
    while (i < list.length) {
      var m = list[i];
      if (!m) { i++; continue; }
      if (!isContentHead(m)) {
        units.push({ kind: isPunct(m) ? "punct" : "connector", tokens: [m], head: null });
        i++;
        continue;
      }
      var tokens = [m];
      var j = i + 1;
      while (j < list.length) {
        var t = list[j];
        if (!t || isPunct(t) || isContentHead(t)) break;
        tokens.push(t);
        j++;
      }
      units.push({ kind: "pitch", tokens: tokens, head: m });
      i = j;
    }
    return units;
  }

  /* Derive the surface accent of one pitch unit. Walks the auxiliary chain
   * left-to-right so 食べさせられた、働かされた etc. keep/carry the accent
   * the same way the spoken forms do. Returns {reading, accent}; accent may
   * be null when UniDic has no usable aType. */
  function unitAccent(unit) {
    var head = unit && unit.head;
    if (!head) return null;
    var tokens = unit.tokens || [head];
    var readings = tokens.map(surfaceReading);
    var reading = readings[0] || "";
    var accent = accentNumber(head.accent);
    var cls = verbClass(head.c_type);
    var pos1 = clean(head.pos1);
    if (!cls && (pos1 === "形容詞" || pos1 === "形状詞")) cls = "adj";
    var lemmaMorae = splitMorae(lemmaReading(head)).length;
    var classNow = cls;
    var derived = false;
    var skipNext = "";

    function morae(text) { return splitMorae(text).length; }

    if (tokens.length === 1) {
      var form = singleTokenForm(head, reading);
      var n = morae(reading);
      if (form === "volitional") {
        accent = n > 0 ? n - 1 : null;
      } else if (form === "imperative") {
        var imperativeLemma = clean(head.lemma);
        if ((imperativeLemma === "する" || imperativeLemma === "為る") &&
            (clean(head.surface) === "せよ" || reading === "せよ")) {
          accent = n > 0 ? n - 1 : accent;
        } else if (accent === 0) {
          var imperative = imperativeAccent(head, reading, classNow, lemmaMorae);
          if (imperative != null) accent = imperative;
        }
      } else if (form === "potential-or-imperative") {
        /* A=0: the potential form is flat, so the standalone 泣け/働け/
         * 笑え is the rule 41 imperative and takes N. A>0: aType is the
         * potential form's accent, not the base verb's imperative
         * accent, so keep the existing continuative derivation instead
         * of applying IMP-02 to the wrong A. */
        if (accent === 0) {
          accent = n > 0 ? n : accent;
        } else {
          accent = continuativeAccent(accent, classNow, lemmaMorae, reading);
        }
      } else if (form === "continuative") {
        accent = continuativeAccent(accent, classNow, lemmaMorae, reading);
      }
      return { reading: reading, accent: accent };
    }

    /* A volitional head keeps its own penultimate nucleus when a
     * particle follows: なしとげようと[5], never the dictionary aType
     * [4]. The loop below only sees volitional suffixes (食べさせよう);
     * the head itself is never a suffix. */
    if (clean(head.c_form).indexOf("意志推量形") >= 0) {
      var headMorae = morae(reading);
      if (headMorae > 0) accent = headMorae - 1;
    }

    for (var k = 1; k < tokens.length; k++) {
      var t = tokens[k];
      var s = readings[k] || "";
      var N = morae(reading + s);
      var kind = suffixKind(t);
      var tForm = clean(t.c_form);

      if (skipNext) {
        var skip = skipNext;
        skipNext = "";
        if ((skip === "masen" && s === "ん") ||
            (skip === "mashita" && s === "た") ||
            (skip === "nakatta" && s === "た") ||
            (skip === "takatta" && s === "た")) {
          reading += s;
          continue;
        }
      }

      if (kind === "valency") {
        if (accent != null && accent > 0) {
          /* A stem token (させ/られ, no final る) gets one more mora from
           * the next suffix; its last mora is then the penultimate. A
           * terminal/attributive/hypothetical token already has the final
           * mora, so use N-1. */
          var stemForm = tForm.indexOf("未然形") >= 0 || tForm.indexOf("連用形") >= 0;
          var katei = tForm.indexOf("仮定形") >= 0;
          accent = (stemForm && !katei) ? N : N - 1;
        } else if (accent === 0) {
          accent = 0;
        }
        derived = true;
        classNow = (s === "さす" || clean(t.lemma) === "さす") ? "godan" : "ichidan";
        lemmaMorae = N;
      } else if (kind === "past" || kind === "te" ||
                 kind === "tara" || kind === "tari") {
        if (accent != null && accent > 0) {
          /* た/て follow the -3 rule for an accented ichidan/suru-compound
           * form, even when the current nucleus sits on a derived suffix:
           * 食べさせられる[6] -> 食べさせられた[5], not [6]. */
          if ((classNow === "ichidan" || classNow === "sahen") &&
              lemmaMorae >= 3) {
            accent = Math.max(1, accent - 1);
          }
          accent = adjustTeAccent(accent, splitMorae(reading + s));
        } else if (accent === 0) {
          accent = (kind === "tara" || kind === "tari") ? N - 1 : 0;
        }
      } else if (kind === "negative") {
        /* After a derived form the nucleus is already on the suffix
         * (食べさせられない, 食べたくない); keep it. Only an underived
         * stem uses the -ない shift. */
        if (derived) {
          /* keep */
        } else if (accent != null && accent > 0) {
          accent = N - 2;
        } else if (accent === 0) {
          accent = 0;
        }
        derived = true;
        classNow = "adj";
        lemmaMorae = N;
      } else if (kind === "negative_past") {
        if (derived) {
          /* keep */
        } else if (accent != null && accent > 0) {
          accent = N - 3;
        } else if (accent === 0) {
          accent = N - 2;
        }
        derived = true;
        classNow = "adj";
        lemmaMorae = N;
        skipNext = "nakatta";
      } else if (kind === "zu") {
        if (derived) {
          /* keep */
        } else if (accent != null && accent > 0) {
          accent = N - 1;
        } else if (accent === 0) {
          var headLemma = clean(head.lemma);
          if ((headLemma === "する" || headLemma === "為る") &&
              clean(head.surface) === "せ") {
            accent = N - 1;
          } else {
            accent = 0;
          }
        }
        derived = true;
        classNow = "adj";
        lemmaMorae = N;
      } else if (kind === "masu") {
        if (s.indexOf("ませ") === 0) {
          accent = N;
          skipNext = "masen";
        } else if (s.indexOf("ましょ") === 0) {
          accent = N - 1;
        } else if (s.indexOf("まし") === 0) {
          accent = N - 1;
          skipNext = "mashita";
        } else {
          accent = N - 1;
        }
        derived = true;
        classNow = "aux";
        lemmaMorae = N;
      } else if (kind === "tai") {
        if (s.indexOf("たかっ") === 0) {
          if (accent != null && accent > 0) accent = N - 2;
          else if (accent === 0) accent = 0;
          skipNext = "takatta";
        } else if (accent != null && accent > 0) {
          accent = N - 1;
        } else if (accent === 0) {
          accent = 0;
        }
        derived = true;
        classNow = "adj";
        lemmaMorae = N;
      } else if (kind === "nagara") {
        if (accent != null && accent > 0) accent = N - 2;
        else if (accent === 0) accent = 0;
        derived = true;
        lemmaMorae = N;
      } else if (kind === "ba") {
        if (accent != null && accent > 0) {
          /* keep the current nucleus */
        } else if (accent === 0) {
          accent = N - 1;
        }
        derived = true;
      } else if (kind === "volitional") {
        accent = N - 1;
        derived = true;
      } else if (kind === "dependent") {
        /* ている/てしまう/ておく etc. inherit the te-form nucleus for
         * now; later suffixes (ない, た) keep it. */
        derived = true;
        classNow = "aux";
      } else if (kind === "copula" || kind === "other" || kind === "") {
        /* Keep the current nucleus. です/だ do not introduce a new one. */
      }

      reading += s;
    }
    return { reading: reading, accent: accent };
  }

  function mergePunctuation(segs) {
    var out = [];
    segs.forEach(function (s) {
      var last = out[out.length - 1];
      if (s.punct && last && last.punct) {
        last.surface += s.surface;
      } else {
        out.push(s);
      }
    });
    return out;
  }

  /* One token segment. `reading`/`accent` are relative to this token; the
   * accent is null unless the unit's nucleus falls inside it. */
  function makeTokenSegment(m, reading, accent, punct) {
    var surface = clean(m.surface);
    var lemma = clean(m.lemma);
    var pos1 = clean(m.pos1);
    var pos2 = clean(m.pos2);
    var cForm = clean(m.c_form);
    var content = !punct && CONTENT_POS.indexOf(pos1) >= 0;
    var inflected = content && !!cForm && cForm !== "*" &&
      cForm.indexOf("終止形") !== 0;
    var hasKanji = /[㐀-鿿]/.test(surface);
    var isKatakana = /^[゠-ヿ]+$/.test(surface);
    var hasKatakana = /[ァ-ヺ]/.test(surface);
    var word;
    if (hasKanji) word = lemma || surface || reading;
    else if (isKatakana) word = surface || reading;
    else word = reading || surface || lemma;
    // Lookup is lemma-first for inflected kana words while `word` stays the
    // surface-matched display/fallback query. Kanji already uses lemma;
    // katakana loanwords keep their surface form.
    var lookup = word;
    if (content && inflected && !hasKanji) {
      lookup = hasKatakana
        ? (lemma || word)
        : (lemmaReading(m) || lemma || word);
    }
    return {
      surface: surface,
      lemma: lemma,
      word: word,
      lookup: lookup,
      reading: punct ? "" : reading,
      accent: accent == null ? null : String(accent),
      pos1: pos1,
      pos2: pos2,
      cForm: cForm,
      content: content,
      inflected: inflected,
      punct: !!punct
    };
  }

  /* Normalized selection tokens for the ribbon. Content words keep their
   * restored reading/accent and a lookup word (lemma when available);
   * particles/auxiliaries stay as dimmed connectors in sentence order.
   * Punctuation is kept as a non-clickable connector. */
  function tokenSegments(morphemes) {
    var out = (morphemes || []).map(function (m) {
      if (!m) return null;
      var surface = clean(m.surface);
      var lemma = clean(m.lemma);
      var punct = isPunct(m);
      var reading = punct ? "" : toHiragana(
        clean(m.kana_base) || clean(m.kana) || clean(m.pron_base) || clean(m.pron)
      );
      var accent = m.accent;
      if (accent == null && m.nucleus != null) accent = String(m.nucleus);
      if (accent === "" || accent === "*") accent = null;
      var content = !punct && CONTENT_POS.indexOf(m.pos1) >= 0;
      var cForm = clean(m.c_form);
      var inflected = content && !!cForm && cForm !== "*" &&
        cForm.indexOf("終止形") !== 0;
      var hasKanji = /[㐀-鿿]/.test(surface);
      var isKatakana = /^[゠-ヿ]+$/.test(surface);
      var hasKatakana = /[ァ-ヺ]/.test(surface);
      var word;
      if (hasKanji) word = lemma || surface || reading;
      else if (isKatakana) word = surface || reading;
      else word = reading || surface || lemma;
      var lookup = word;
      if (content && inflected && !hasKanji) {
        lookup = hasKatakana
          ? (lemma || word)
          : (lemmaReading(m) || lemma || word);
      }
      return {
        surface: surface,
        lemma: lemma,
        word: word,
        lookup: lookup,
        reading: reading,
        accent: accent,
        pos1: m.pos1 || "",
        pos2: m.pos2 || "",
        cForm: cForm,
        content: content,
        inflected: inflected,
        punct: punct
      };
    }).filter(function (s) { return s && (s.surface || s.reading); });
    return mergePunctuation(out);
  }

  /* Inflected mode: surface readings + derived nucleus. Each token gets a
   * relative accent (1-based inside that token) only where the unit's
   * nucleus falls. Punctuation stays a bare connector. */
  function inflectedSegments(morphemes) {
    var units = buildPitchUnits(morphemes);
    var out = [];
    units.forEach(function (u) {
      if (u.kind === "pitch") {
        var info = unitAccent(u);
        var readings = u.tokens.map(surfaceReading);
        var ranges = [];
        var pos = 0;
        readings.forEach(function (r) {
          var n = splitMorae(r).length;
          ranges.push({ start: pos + 1, end: pos + n });
          pos += n;
        });
        u.tokens.forEach(function (m, i) {
          var reading = readings[i];
          var rel = null;
          if (info && info.accent != null) {
            if (info.accent === 0) {
              /* Known heiban: keep [0] on the head chip. Only an unknown
               * accent (null) omits the number. */
              if (i === 0) rel = 0;
            } else if (info.accent > 0) {
              var rg = ranges[i];
              if (info.accent >= rg.start && info.accent <= rg.end) {
                rel = info.accent - rg.start + 1;
              }
            }
          }
          out.push(makeTokenSegment(m, reading, rel, false));
        });
      } else {
        u.tokens.forEach(function (m) {
          out.push(makeTokenSegment(m, "", null, isPunct(m)));
        });
      }
    });
    return mergePunctuation(out);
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

  /* Inflected-mode capsule: one part per pitch unit (content word plus its
   * auxiliaries), e.g. 食べさせられた -> たべさせられた[5]. */
  function labelPartsInflected(morphemes) {
    var units = buildPitchUnits(morphemes);
    var out = [];
    units.forEach(function (u) {
      if (u.kind !== "pitch") return;
      var info = unitAccent(u);
      if (!info || !info.reading) return;
      var accent = info.accent == null ? null : String(info.accent);
      out.push({
        reading: info.reading,
        accent: accent,
        segments: accentSegments(info.reading, accent)
      });
    });
    return out.slice(0, MAX_PITCH_WORDS);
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

  /* Queries for Peek in priority order: lemma-first, then the surface-matched
   * fallback. De-duplicated so callers do not issue the same request twice. */
  function peekQueries(segment) {
    var out = [];
    if (!segment) return out;
    [segment.lookup, segment.word].forEach(function (value) {
      var query = typeof value === "string" ? value.trim() : "";
      if (query && out.indexOf(query) < 0) out.push(query);
    });
    return out;
  }

  return {
    MAX_PITCH_WORDS: MAX_PITCH_WORDS,
    splitMorae: splitMorae,
    pitchPattern: pitchPattern,
    typeLabel: typeLabel,
    toHiragana: toHiragana,
    accentNumber: accentNumber,
    accentNucleus: accentNucleus,
    accentSegments: accentSegments,
    tokenSegments: tokenSegments,
    inflectedSegments: inflectedSegments,
    labelParts: labelParts,
    labelPartsInflected: labelPartsInflected,
    labelText: labelText,
    writingParts: writingParts,
    lemmaLabel: lemmaLabel,
    peekQueries: peekQueries,
    buildPitchUnits: buildPitchUnits,
    unitAccent: unitAccent
  };
});

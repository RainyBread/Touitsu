import '../japanese/normalize.dart';
import '../models/morpheme.dart';

/// Pure pitch-contour logic, ported from `web/lib/pitch.js` at commit
/// a96e00b (unit splitting at content heads, heiban [0] preservation).
///
/// This file contains NO UniDic extraction; callers pass [Morpheme]s from the
/// MeCab worker. The rules are deliberately kept independent of the UI so the
/// capsule/ribbon can be tested on host.
class AccentMora {
  const AccentMora(this.text, this.hit);
  final String text;
  final bool hit;
}

class LabelPart {
  const LabelPart({
    required this.reading,
    required this.accent,
    required this.segments,
  });

  final String reading;
  final String? accent;
  final List<AccentMora> segments;
}

class PitchSegment {
  const PitchSegment({
    required this.surface,
    required this.lemma,
    required this.word,
    required this.lookup,
    required this.reading,
    required this.accent,
    required this.pos1,
    required this.pos2,
    required this.cForm,
    required this.content,
    required this.inflected,
    required this.punct,
  });

  final String surface;
  final String lemma;
  final String word;
  final String lookup;
  final String reading;
  final String? accent;
  final String pos1;
  final String pos2;
  final String cForm;
  final bool content;
  final bool inflected;
  final bool punct;
}

class PitchUnit {
  PitchUnit({required this.kind, required this.tokens, required this.head});

  final String kind; // pitch / connector / punct
  final List<Morpheme> tokens;
  final Morpheme? head;
}

class PitchResult {
  const PitchResult(this.reading, this.accent);
  final String reading;
  final int? accent;
}

const int kMaxPitchWords = 50;
const String _smallKana = 'ァィゥェォャュョヮぁぃぅぇぉゃゅょゎ';
const String _vowelOnly = 'あいうえおアイウエオ';
const Set<String> _contentPos = {
  '名詞',
  '代名詞',
  '動詞',
  '形容詞',
  '形状詞',
  '副詞',
  '連体詞',
  '接続詞',
  '感動詞',
  '接頭辞',
  '接尾辞',
};

String _clean(String? value) => value == null || value == '*' ? '' : value;

bool _isContent(Morpheme? m) =>
    m != null && _contentPos.contains(_clean(m.pos1));

bool _isContentHead(Morpheme? m) {
  if (!_isContent(m)) return false;
  return !(_clean(m!.pos1) == '形容詞' && _clean(m.pos2) == '非自立可能');
}

bool _isPunct(Morpheme? m) => m != null && _clean(m.pos1) == '補助記号';

String _toHiragana(String text) => katakanaToHiragana(text);

List<String> splitMorae(String? reading) {
  final morae = <String>[];
  for (final rune in (reading ?? '').runes) {
    final ch = String.fromCharCode(rune);
    if (_smallKana.contains(ch) && morae.isNotEmpty) {
      morae[morae.length - 1] += ch;
    } else {
      morae.add(ch);
    }
  }
  return morae;
}

/// H/L per mora. `nucleus` is 1-based; 0 is heiban (LHH…).
List<String> pitchPattern(int n, int? nucleus) {
  if (nucleus == null || n <= 0) return const [];
  final k = nucleus > n ? n : nucleus;
  final out = <String>[];
  if (k == 0) {
    out.add('L');
    for (var i = 1; i < n; i++) {
      out.add('H');
    }
  } else if (k == 1) {
    out.add('H');
    for (var i = 1; i < n; i++) {
      out.add('L');
    }
  } else {
    out.add('L');
    for (var i = 1; i < k; i++) {
      out.add('H');
    }
    for (var i = k; i < n; i++) {
      out.add('L');
    }
  }
  return out;
}

String typeLabel(int n, int? nucleus) {
  if (nucleus == null) return '？';
  if (nucleus == 0) return '平板';
  if (nucleus == 1) return '頭高';
  if (nucleus >= n) return '尾高';
  return '中高';
}

int? accentNumber(String? accent) {
  if (accent == null) return null;
  final first = accent.split(RegExp(r'[,\s]+')).first;
  if (!RegExp(r'^\d+$').hasMatch(first)) return null;
  return int.tryParse(first);
}

int? accentNucleus(String? accent) {
  final n = accentNumber(accent);
  return n != null && n > 0 ? n : null;
}

List<AccentMora> accentSegments(String reading, String? accent) {
  final morae = splitMorae(reading);
  final n = accentNucleus(accent);
  final hit = n != null && n <= morae.length ? n - 1 : -1;
  return [
    for (var i = 0; i < morae.length; i++) AccentMora(morae[i], i == hit),
  ];
}

String surfaceReading(Morpheme m) {
  return _toHiragana(
    _firstNonEmpty([
      _clean(m.kana),
      _clean(m.kanaBase),
      _clean(m.pronBase),
      _clean(m.pron),
      _clean(m.surface),
    ]),
  );
}

String lemmaReading(Morpheme m) {
  return _toHiragana(
    _firstNonEmpty([
      _clean(m.kanaBase),
      _clean(m.kana),
      _clean(m.pronBase),
      _clean(m.pron),
      _clean(m.surface),
    ]),
  );
}

String _firstNonEmpty(List<String> values) {
  for (final value in values) {
    if (value.isNotEmpty) return value;
  }
  return '';
}

String _verbClass(String cType) {
  final t = _clean(cType);
  if (t.contains('五段')) return 'godan';
  if (t.contains('一段')) return 'ichidan';
  if (t.contains('サ行変格')) return 'sahen';
  if (t.contains('カ行変格')) return 'kahen';
  return '';
}

int? _teAccent(int? accent, String cls, int lemmaMorae) {
  if (accent == null) return null;
  if (accent == 0) return 0;
  if (cls == 'godan') return accent;
  if ((cls == 'ichidan' || cls == 'sahen') && lemmaMorae >= 3) {
    return accent - 1 < 1 ? 1 : accent - 1;
  }
  return accent;
}

/* Rule 41 (新明解アクセント辞典): the regular imperative of a heiban
 * (A=0) verb takes the final mora: ナケ＼[2], ハタラケ＼[4],
 * アビロ＼[3]. する is シロ＼[2], literary セ＼ヨ[1]. Derive only the
 * regular shape so irregular imperatives (来い, くれ, ください,
 * なさい) and fused forms such as 泣けよ keep their current value. */
const _godanImperative = <String, String>{
  'う': 'え',
  'く': 'け',
  'ぐ': 'げ',
  'す': 'せ',
  'つ': 'て',
  'ぬ': 'ね',
  'ぶ': 'べ',
  'む': 'め',
  'る': 'れ',
};

int? _imperativeAccent(
  Morpheme head,
  String reading,
  String cls,
  int lemmaMorae,
) {
  final n = splitMorae(reading).length;
  if (n == 0 || n > lemmaMorae) return null;
  final lemma = _clean(head.lemma);
  if (cls == 'sahen') {
    if (lemma != 'する' && lemma != '為る') return null;
    if (reading == 'しろ') return n;
    if (reading == 'せよ') return n - 1 < 1 ? 1 : n - 1;
    return null;
  }
  if (cls != 'godan' && cls != 'ichidan') return null;
  final base = lemmaReading(head);
  if (base.isEmpty || n != lemmaMorae) return null;
  String regular;
  if (cls == 'ichidan') {
    if (!base.endsWith('る')) return null;
    regular = '${base.substring(0, base.length - 1)}ろ';
  } else {
    final tail = base.substring(base.length - 1);
    final eRow = _godanImperative[tail];
    if (eRow == null) return null;
    regular = '${base.substring(0, base.length - 1)}$eRow';
  }
  return reading == regular ? n : null;
}

/* UniDic often reads a bare 泣け/働け/笑え as the potential verb's
 * 連用形 (lemma 泣く, cType 下一段, kanaBase ナケル), not as 命令形.
 * Shape check only: is this standalone token the potential stem of a
 * godan verb? Accent is deliberately not consulted here; form
 * identification and accent application are separate steps.
 *
 * When ない/て/ます/ば follows, the token is in a multi-token unit and
 * never reaches this check, so the continuation rules apply
 * (泣けない, 泣けて). Only a standalone token is ambiguous. The surface
 * must be the e-row of the lemma's final kana, and true ichidan stems
 * (食べる, 浴びる, 入れる) are excluded so they stay on the deferred
 * CNT-01 path. */
const _ichidanStemEnd = 'いきぎしじちぢにひびぴみりえけげせぜてでねへべぺめれ';

bool _potentialStandalone(Morpheme head, String reading) {
  if (_clean(head.pos1) != '動詞') return false;
  if (_verbClass(head.cType) != 'ichidan') return false;
  final surface = _clean(head.surface);
  final lemma = _clean(head.lemma);
  if (surface.isEmpty || lemma.isEmpty || '$surfaceる' == lemma) return false;
  final eRow = _godanImperative[lemma.substring(lemma.length - 1)];
  if (eRow == null) return false;
  final lemmaPenult = lemma.length >= 2
      ? lemma.substring(lemma.length - 2, lemma.length - 1)
      : '';
  if (lemma.endsWith('る') && _ichidanStemEnd.contains(lemmaPenult)) {
    return false;
  }
  final morae = splitMorae(reading);
  if (morae.isEmpty || morae.last != eRow) return false;
  final base = lemmaReading(head);
  if (base.isEmpty || splitMorae(base).length != morae.length + 1) {
    return false;
  }
  return true;
}

/* Identify the form a standalone token realizes. cForm is primary;
 * context has already narrowed this to a token with no following
 * auxiliary inside its pitch unit. 'potential-or-imperative' marks the
 * ambiguous 泣け/働け/笑え shape without deciding its accent or
 * calling it a potential continuative; unitAccent() applies the
 * matching rule. */
String _singleTokenForm(Morpheme head, String reading) {
  final cf = _clean(head.cForm);
  final pos1 = _clean(head.pos1);
  if (cf.contains('意志推量形')) return 'volitional';
  if (cf.contains('命令形')) return 'imperative';
  if (cf.contains('連用形') && (pos1 == '動詞' || pos1 == '形容詞')) {
    if (pos1 == '動詞' && _potentialStandalone(head, reading)) {
      return 'potential-or-imperative';
    }
    return 'continuative';
  }
  return 'plain';
}

bool _isVowelOnlyMora(String mora) =>
    mora.length == 1 && _vowelOnly.contains(mora);

bool _isUnaccentableMora(String mora) =>
    mora == 'ん' || mora == 'っ' || mora == 'ー' || mora == 'ン' || mora == 'ッ';

int? _adjustTeAccent(int? accent, List<String> morae) {
  if (accent == null || accent <= 0 || morae.isEmpty) return accent;
  var idx = (accent > morae.length ? morae.length : accent) - 1;
  while (idx > 0 && _isUnaccentableMora(morae[idx])) {
    idx -= 1;
  }
  if (idx > 0 && _isVowelOnlyMora(morae[idx])) {
    var start = idx;
    while (start > 0 && _isVowelOnlyMora(morae[start - 1])) {
      start -= 1;
    }
    idx = start - 1 < 0 ? 0 : start - 1;
    while (idx > 0 && _isUnaccentableMora(morae[idx])) {
      idx -= 1;
    }
  }
  return idx + 1;
}

/* The te/ta shift used for a standalone continuative. */
int? _continuativeAccent(
  int? accent,
  String cls,
  int lemmaMorae,
  String reading,
) {
  return _adjustTeAccent(
    _teAccent(accent, cls, lemmaMorae),
    splitMorae(reading),
  );
}

String _suffixKind(Morpheme? t) {
  if (t == null) return '';
  final pos1 = _clean(t.pos1);
  final pos2 = _clean(t.pos2);
  final ct = _clean(t.cType);
  final s = _clean(t.surface);
  final lemma = _clean(t.lemma);
  if (pos1 == '助詞') {
    if (s == 'て' || s == 'で') return 'te';
    if (s == 'ば') return 'ba';
    if (s == 'ながら') return 'nagara';
    return '';
  }
  if (pos1 == '助動詞') {
    if (_clean(t.cForm).contains('意志推量形')) return 'volitional';
    if (ct.contains('レル')) return 'valency';
    if (ct.contains('下一段-サ行') &&
        (s.startsWith('させ') || s.startsWith('せる') || s.startsWith('せ'))) {
      return 'valency';
    }
    if (ct.contains('助動詞-タ') && !ct.contains('助動詞-タイ')) {
      if (s == 'たら' || s == 'だら') return 'tara';
      if (s == 'たり' || s == 'だり') return 'tari';
      return 'past';
    }
    if (ct.contains('助動詞-ナイ')) {
      return s.startsWith('なかっ') ? 'negative_past' : 'negative';
    }
    if (ct.contains('助動詞-ヌ')) return 'zu';
    if (ct.contains('助動詞-マス')) return 'masu';
    if (ct.contains('助動詞-タイ')) return 'tai';
    if (ct.contains('デス') || ct.contains('助動詞-ダ')) return 'copula';
    return 'other';
  }
  if (pos1 == '動詞' && pos2 == '非自立可能') {
    if (s == 'さす' || lemma == 'さす') return 'valency';
    return 'dependent';
  }
  if (pos1 == '形容詞' && pos2 == '非自立可能') return 'dependent';
  return '';
}

List<PitchUnit> buildPitchUnits(List<Morpheme> morphemes) {
  final units = <PitchUnit>[];
  var i = 0;
  while (i < morphemes.length) {
    final m = morphemes[i];
    if (!_isContentHead(m)) {
      units.add(
        PitchUnit(
          kind: _isPunct(m) ? 'punct' : 'connector',
          tokens: [m],
          head: null,
        ),
      );
      i++;
      continue;
    }
    final tokens = <Morpheme>[m];
    var j = i + 1;
    while (j < morphemes.length) {
      final t = morphemes[j];
      if (_isPunct(t) || _isContentHead(t)) break;
      tokens.add(t);
      j++;
    }
    units.add(PitchUnit(kind: 'pitch', tokens: tokens, head: m));
    i = j;
  }
  return units;
}

PitchResult? unitAccent(PitchUnit unit) {
  final head = unit.head;
  if (head == null) return null;
  final tokens = unit.tokens;
  final readings = [for (final token in tokens) surfaceReading(token)];
  var reading = readings.isEmpty ? '' : readings[0];
  var accent = accentNumber(head.accent);
  final cls = _verbClass(head.cType);
  final pos1 = _clean(head.pos1);
  var classNow = cls.isEmpty && (pos1 == '形容詞' || pos1 == '形状詞') ? 'adj' : cls;
  var lemmaMorae = splitMorae(lemmaReading(head)).length;
  var derived = false;
  var skipNext = '';

  int morae(String text) => splitMorae(text).length;

  if (tokens.length == 1) {
    final form = _singleTokenForm(head, reading);
    final n = morae(reading);
    if (form == 'volitional') {
      accent = n > 0 ? n - 1 : null;
    } else if (form == 'imperative') {
      final imperativeLemma = _clean(head.lemma);
      if ((imperativeLemma == 'する' || imperativeLemma == '為る') &&
          (_clean(head.surface) == 'せよ' || reading == 'せよ')) {
        accent = n > 0 ? n - 1 : accent;
      } else if (accent == 0) {
        final imperative = _imperativeAccent(
          head,
          reading,
          classNow,
          lemmaMorae,
        );
        if (imperative != null) accent = imperative;
      }
    } else if (form == 'potential-or-imperative') {
      /* A=0: the potential form is flat, so the standalone 泣け/働け/
       * 笑え is the rule 41 imperative and takes N. A>0: aType is the
       * potential form's accent, not the base verb's imperative accent,
       * so keep the existing continuative derivation instead of
       * applying IMP-02 to the wrong A. */
      if (accent == 0) {
        accent = n > 0 ? n : accent;
      } else {
        accent = _continuativeAccent(accent, classNow, lemmaMorae, reading);
      }
    } else if (form == 'continuative') {
      accent = _continuativeAccent(accent, classNow, lemmaMorae, reading);
    }
    return PitchResult(reading, accent);
  }

  /* A volitional head keeps its own penultimate nucleus when a
   * particle follows: なしとげようと[5], never the dictionary aType
   * [4]. The loop below only sees volitional suffixes (食べさせよう);
   * the head itself is never a suffix. */
  if (_clean(head.cForm).contains('意志推量形')) {
    final headMorae = morae(reading);
    if (headMorae > 0) accent = headMorae - 1;
  }

  for (var k = 1; k < tokens.length; k++) {
    final t = tokens[k];
    final s = readings[k];
    final n = morae(reading + s);
    final kind = _suffixKind(t);
    final tForm = _clean(t.cForm);

    if (skipNext.isNotEmpty) {
      final skip = skipNext;
      skipNext = '';
      if ((skip == 'masen' && s == 'ん') ||
          (skip == 'mashita' && s == 'た') ||
          (skip == 'nakatta' && s == 'た') ||
          (skip == 'takatta' && s == 'た')) {
        reading += s;
        continue;
      }
    }

    if (kind == 'valency') {
      if (accent != null && accent > 0) {
        final stemForm = tForm.contains('未然形') || tForm.contains('連用形');
        final katei = tForm.contains('仮定形');
        accent = (stemForm && !katei) ? n : n - 1;
      } else if (accent == 0) {
        accent = 0;
      }
      derived = true;
      classNow = (s == 'さす' || _clean(t.lemma) == 'さす') ? 'godan' : 'ichidan';
      lemmaMorae = n;
    } else if (kind == 'past' ||
        kind == 'te' ||
        kind == 'tara' ||
        kind == 'tari') {
      if (accent != null && accent > 0) {
        if ((classNow == 'ichidan' || classNow == 'sahen') && lemmaMorae >= 3) {
          accent = accent - 1 < 1 ? 1 : accent - 1;
        }
        accent = _adjustTeAccent(accent, splitMorae(reading + s));
      } else if (accent == 0) {
        accent = (kind == 'tara' || kind == 'tari') ? n - 1 : 0;
      }
    } else if (kind == 'negative') {
      if (derived) {
        // keep the current nucleus
      } else if (accent != null && accent > 0) {
        accent = n - 2;
      } else if (accent == 0) {
        accent = 0;
      }
      derived = true;
      classNow = 'adj';
      lemmaMorae = n;
    } else if (kind == 'negative_past') {
      if (derived) {
        // keep
      } else if (accent != null && accent > 0) {
        accent = n - 3;
      } else if (accent == 0) {
        accent = n - 2;
      }
      derived = true;
      classNow = 'adj';
      lemmaMorae = n;
      skipNext = 'nakatta';
    } else if (kind == 'zu') {
      if (derived) {
        // keep
      } else if (accent != null && accent > 0) {
        accent = n - 1;
      } else if (accent == 0) {
        final headLemma = _clean(head.lemma);
        accent =
            ((headLemma == 'する' || headLemma == '為る') &&
                _clean(head.surface) == 'せ')
            ? n - 1
            : 0;
      }
      derived = true;
      classNow = 'adj';
      lemmaMorae = n;
    } else if (kind == 'masu') {
      if (s.startsWith('ませ')) {
        accent = n;
        skipNext = 'masen';
      } else if (s.startsWith('ましょ')) {
        accent = n - 1;
      } else if (s.startsWith('まし')) {
        accent = n - 1;
        skipNext = 'mashita';
      } else {
        accent = n - 1;
      }
      derived = true;
      classNow = 'aux';
      lemmaMorae = n;
    } else if (kind == 'tai') {
      if (s.startsWith('たかっ')) {
        if (accent != null && accent > 0) {
          accent = n - 2;
        } else if (accent == 0) {
          accent = 0;
        }
        skipNext = 'takatta';
      } else if (accent != null && accent > 0) {
        accent = n - 1;
      } else if (accent == 0) {
        accent = 0;
      }
      derived = true;
      classNow = 'adj';
      lemmaMorae = n;
    } else if (kind == 'nagara') {
      if (accent != null && accent > 0) {
        accent = n - 2;
      } else if (accent == 0) {
        accent = 0;
      }
      derived = true;
      lemmaMorae = n;
    } else if (kind == 'ba') {
      if (accent != null && accent > 0) {
        // keep
      } else if (accent == 0) {
        accent = n - 1;
      }
      derived = true;
    } else if (kind == 'volitional') {
      accent = n - 1;
      derived = true;
    } else if (kind == 'dependent') {
      derived = true;
      classNow = 'aux';
    } else if (kind == 'copula' || kind == 'other' || kind == '') {
      // keep the current nucleus
    }
    reading += s;
  }
  return PitchResult(reading, accent);
}

/// Peek queries in priority order: lemma-first lookup, then the
/// surface-matched fallback. Empty/duplicate values are removed.
List<String> peekQueries(PitchSegment? segment) {
  if (segment == null) return const [];
  final out = <String>[];
  for (final value in [segment.lookup, segment.word]) {
    final query = value.trim();
    if (query.isNotEmpty && !out.contains(query)) out.add(query);
  }
  return out;
}

List<PitchSegment> mergePunctuation(List<PitchSegment> segments) {
  final out = <PitchSegment>[];
  for (final segment in segments) {
    if (segment.punct && out.isNotEmpty && out.last.punct) {
      final last = out.removeLast();
      out.add(
        PitchSegment(
          surface: last.surface + segment.surface,
          lemma: last.lemma,
          word: last.word,
          lookup: last.lookup,
          reading: last.reading,
          accent: last.accent,
          pos1: last.pos1,
          pos2: last.pos2,
          cForm: last.cForm,
          content: false,
          inflected: false,
          punct: true,
        ),
      );
    } else {
      out.add(segment);
    }
  }
  return out;
}

final RegExp _kanjiRe = RegExp(r'[㐀-鿿]');
final RegExp _katakanaRe = RegExp(r'^[゠-ヿ]+$');

PitchSegment _makeTokenSegment(
  Morpheme m,
  String reading,
  int? accent,
  bool punct,
) {
  final surface = _clean(m.surface);
  final lemma = _clean(m.lemma);
  final pos1 = _clean(m.pos1);
  final pos2 = _clean(m.pos2);
  final cForm = _clean(m.cForm);
  final content = !punct && _contentPos.contains(pos1);
  final inflected =
      content && cForm.isNotEmpty && cForm != '*' && !cForm.startsWith('終止形');
  final hasKanji = _kanjiRe.hasMatch(surface);
  final isKatakana = _katakanaRe.hasMatch(surface);
  final hasKatakana = RegExp(r'[ァ-ヺ]').hasMatch(surface);
  String word;
  if (hasKanji) {
    word = _firstNonEmpty([lemma, surface, reading]);
  } else if (isKatakana) {
    word = _firstNonEmpty([surface, reading]);
  } else {
    word = _firstNonEmpty([reading, surface, lemma]);
  }
  var lookup = word;
  if (content && inflected && !hasKanji) {
    lookup = hasKatakana
        ? _firstNonEmpty([lemma, word])
        : _firstNonEmpty([lemmaReading(m), lemma, word]);
  }
  return PitchSegment(
    surface: surface,
    lemma: lemma,
    word: word,
    lookup: lookup,
    reading: punct ? '' : reading,
    accent: accent == null ? null : '$accent',
    pos1: pos1,
    pos2: pos2,
    cForm: cForm,
    content: content,
    inflected: inflected,
    punct: punct,
  );
}

List<PitchSegment> tokenSegments(List<Morpheme> morphemes) {
  final out = <PitchSegment>[];
  for (final m in morphemes) {
    final surface = _clean(m.surface);
    final lemma = _clean(m.lemma);
    final punct = _isPunct(m);
    final reading = punct
        ? ''
        : _toHiragana(
            _firstNonEmpty([
              _clean(m.kanaBase),
              _clean(m.kana),
              _clean(m.pronBase),
              _clean(m.pron),
            ]),
          );
    var accent = m.accent;
    if (accent == null && m.nucleus != null) accent = '${m.nucleus}';
    if (accent == '' || accent == '*') accent = null;
    final content = !punct && _contentPos.contains(_clean(m.pos1));
    final cForm = _clean(m.cForm);
    final inflected =
        content && cForm.isNotEmpty && cForm != '*' && !cForm.startsWith('終止形');
    final hasKanji = _kanjiRe.hasMatch(surface);
    final isKatakana = _katakanaRe.hasMatch(surface);
    final hasKatakana = RegExp(r'[ァ-ヺ]').hasMatch(surface);
    String word;
    if (hasKanji) {
      word = _firstNonEmpty([lemma, surface, reading]);
    } else if (isKatakana) {
      word = _firstNonEmpty([surface, reading]);
    } else {
      word = _firstNonEmpty([reading, surface, lemma]);
    }
    var lookup = word;
    if (content && inflected && !hasKanji) {
      lookup = hasKatakana
          ? _firstNonEmpty([lemma, word])
          : _firstNonEmpty([lemmaReading(m), lemma, word]);
    }
    if (surface.isEmpty && reading.isEmpty) continue;
    out.add(
      PitchSegment(
        surface: surface,
        lemma: lemma,
        word: word,
        lookup: lookup,
        reading: reading,
        accent: accent,
        pos1: _clean(m.pos1),
        pos2: _clean(m.pos2),
        cForm: cForm,
        content: content,
        inflected: inflected,
        punct: punct,
      ),
    );
  }
  return mergePunctuation(out);
}

List<PitchSegment> inflectedSegments(List<Morpheme> morphemes) {
  final units = buildPitchUnits(morphemes);
  final out = <PitchSegment>[];
  for (final unit in units) {
    if (unit.kind == 'pitch') {
      final info = unitAccent(unit);
      final readings = [for (final token in unit.tokens) surfaceReading(token)];
      final ranges = <(int, int)>[];
      var pos = 0;
      for (final reading in readings) {
        final n = splitMorae(reading).length;
        ranges.add((pos + 1, pos + n));
        pos += n;
      }
      for (var i = 0; i < unit.tokens.length; i++) {
        final reading = readings[i];
        int? rel;
        if (info != null && info.accent != null) {
          if (info.accent == 0) {
            if (i == 0) rel = 0;
          } else if (info.accent! > 0) {
            final range = ranges[i];
            if (info.accent! >= range.$1 && info.accent! <= range.$2) {
              rel = info.accent! - range.$1 + 1;
            }
          }
        }
        out.add(_makeTokenSegment(unit.tokens[i], reading, rel, false));
      }
    } else {
      for (final token in unit.tokens) {
        out.add(_makeTokenSegment(token, '', null, _isPunct(token)));
      }
    }
  }
  return mergePunctuation(out);
}

List<LabelPart> labelParts(List<Morpheme> morphemes) {
  return [
    for (final segment in tokenSegments(morphemes))
      if (segment.content && segment.reading.isNotEmpty)
        LabelPart(
          reading: segment.reading,
          accent: segment.accent,
          segments: accentSegments(segment.reading, segment.accent),
        ),
  ].take(kMaxPitchWords).toList();
}

List<LabelPart> labelPartsInflected(List<Morpheme> morphemes) {
  final out = <LabelPart>[];
  for (final unit in buildPitchUnits(morphemes)) {
    if (unit.kind != 'pitch') continue;
    final info = unitAccent(unit);
    if (info == null || info.reading.isEmpty) continue;
    final accent = info.accent == null ? null : '${info.accent}';
    out.add(
      LabelPart(
        reading: info.reading,
        accent: accent,
        segments: accentSegments(info.reading, accent),
      ),
    );
  }
  return out.take(kMaxPitchWords).toList();
}

String labelText(List<LabelPart> parts) {
  return parts
      .map(
        (part) => part.accent == null
            ? part.reading
            : '${part.reading}[${part.accent}]',
      )
      .join('　');
}

class WritingPart {
  const WritingPart(this.text, this.content, this.accent);
  final String text;
  final bool content;
  final String? accent;
}

List<WritingPart> writingParts(List<Morpheme> morphemes) {
  final out = <WritingPart>[];
  for (final m in morphemes) {
    final kana = _clean(m.kana).isNotEmpty
        ? _clean(m.kana)
        : _clean(m.kanaBase);
    if (kana.isEmpty) continue;
    final text = _toHiragana(kana);
    if (text.isEmpty) continue;
    var accent = m.accent;
    if (accent == null && m.nucleus != null) accent = '${m.nucleus}';
    if (accent == '' || accent == '*') accent = null;
    out.add(WritingPart(text, _contentPos.contains(_clean(m.pos1)), accent));
  }
  return out;
}

String lemmaLabel(List<Morpheme> morphemes) => labelText(labelParts(morphemes));

import 'normalize.dart';

/// One deinflection hypothesis. The original query is always first with an
/// empty trace; all other candidates are ordered by tier, depth, suffix
/// length, priority and word length exactly like the desktop engine.
class DeinflectCandidate {
  const DeinflectCandidate(this.word, this.trace);

  final String word;
  final List<String> trace;

  @override
  String toString() =>
      trace.isEmpty ? word : '$word  ${trace.join(' › ')}';
}

class _Rule {
  const _Rule(
    this.suffix,
    this.replacement,
    this.reason,
    this.tier,
    this.priority,
    this.minStem,
  );

  final String suffix;
  final String replacement;
  final String reason;
  final int tier;
  final int priority;
  final int minStem;
}

final List<_Rule> _rules = _buildRules();

void _add(
  List<_Rule> out,
  String suffix,
  String replacement,
  String reason, {
  int tier = 2,
  int priority = 100,
  int minStem = 1,
}) {
  if (suffix.isEmpty) return;
  out.add(_Rule(suffix, replacement, reason, tier, priority, minStem));
}

const Map<String, String> _exactSuru = {
  'した': 'する',
  'して': 'する',
  'しろ': 'する',
  'せよ': 'する',
  'される': 'する',
  'させる': 'する',
  'させられる': 'する',
};

const List<(String, String, String, String, String)> _godan = [
  ('う', 'わ', 'い', 'え', 'お'),
  ('く', 'か', 'き', 'け', 'こ'),
  ('ぐ', 'が', 'ぎ', 'げ', 'ご'),
  ('す', 'さ', 'し', 'せ', 'そ'),
  ('つ', 'た', 'ち', 'て', 'と'),
  ('ぬ', 'な', 'に', 'ね', 'の'),
  ('ぶ', 'ば', 'び', 'べ', 'ぼ'),
  ('む', 'ま', 'み', 'め', 'も'),
  ('る', 'ら', 'り', 'れ', 'ろ'),
];

const Map<String, String> _te = {
  'う': 'って',
  'つ': 'って',
  'る': 'って',
  'む': 'んで',
  'ぬ': 'んで',
  'ぶ': 'んで',
  'く': 'いて',
  'ぐ': 'いで',
  'す': 'して',
};

const Map<String, String> _ta = {
  'う': 'った',
  'つ': 'った',
  'る': 'った',
  'む': 'んだ',
  'ぬ': 'んだ',
  'ぶ': 'んだ',
  'く': 'いた',
  'ぐ': 'いだ',
  'す': 'した',
};

List<_Rule> _buildRules() {
  final out = <_Rule>[];

  // ---- irregular / suppletive (tier 0) ----
  for (final (suffix, replacement, reason) in const [
    ('行った', '行く', '行く促音過去'),
    ('行って', '行く', '行く促音て形'),
    ('行っている', '行く', '行くている'),
    ('行っていた', '行く', '行くていた'),
    ('行っています', '行く', '行くています'),
    ('行っていました', '行く', '行くていました'),
    ('いった', 'いく', 'いく促音過去'),
    ('いって', 'いく', 'いく促音て形'),
    ('来させる', '来る', '来る使役'),
    ('来させられる', '来る', '来る使役受身'),
    ('来い', '来る', '来る命令'),
    ('こさせる', 'くる', 'くる使役'),
    ('こさせられる', 'くる', 'くる使役受身'),
    ('こい', 'くる', 'くる命令'),
    ('よかった', 'いい', 'いい過去'),
    ('よくない', 'いい', 'いい否定'),
    ('よくなかった', 'いい', 'いい否定過去'),
    ('よくて', 'いい', 'いいて形'),
    ('よければ', 'いい', 'いい仮定'),
    ('よく', 'いい', 'いい連用'),
  ]) {
    _add(out, suffix, replacement, reason, tier: 0, priority: 1, minStem: 0);
  }

  // ---- godan rows ----
  for (final (u, a, i, e, o) in _godan) {
    // polite
    _add(out, '$iます', u, '五段$uます', tier: 1, priority: 10);
    _add(out, '$iません', u, '五段$uません', tier: 1, priority: 11);
    _add(out, '$iました', u, '五段$uました', tier: 1, priority: 12);
    _add(out, '$iませんでした', u, '五段$uませんでした', tier: 1, priority: 13);
    _add(out, '$iましょう', u, '五段$uましょう', tier: 1, priority: 14);
    // negatives
    _add(out, '$aない', u, '五段$uない', tier: 1, priority: 20);
    _add(out, '$aなかった', u, '五段$uなかった', tier: 1, priority: 21);
    _add(out, '$aなくて', u, '五段$uなくて', tier: 1, priority: 22);
    _add(out, '$aなければ', u, '五段$uなければ', tier: 1, priority: 23);
    _add(out, '$aないで', u, '五段$uないで', tier: 1, priority: 24);
    _add(out, '$aず', u, '五段$uず', tier: 1, priority: 25);
    _add(out, '$aぬ', u, '五段$uぬ', tier: 1, priority: 26);
    // passive / causative
    _add(out, '$aれる', u, '五段$u受身', tier: 1, priority: 30);
    _add(out, '$aれます', u, '五段$u受身ます', tier: 1, priority: 31);
    _add(out, '$aせる', u, '五段$u使役', tier: 1, priority: 32);
    _add(out, '$aせます', u, '五段$u使役ます', tier: 1, priority: 33);
    _add(out, '$aせられる', u, '五段$u使役受身', tier: 1, priority: 34);
    // volitional / conditional / imperative / potential
    _add(out, '$oう', u, '五段$u意向', tier: 1, priority: 40);
    _add(out, '$eば', u, '五段$u仮定', tier: 1, priority: 41);
    _add(out, e, u, '五段$u命令', tier: 3, priority: 70);
    _add(out, '$eる', u, '五段$u可能', tier: 1, priority: 42);
    _add(out, '$eます', u, '五段$u可能ます', tier: 1, priority: 43);
    // te / ta
    final te = _te[u]!;
    final ta = _ta[u]!;
    _add(out, te, u, '五段$uて形', tier: 1, priority: 50);
    _add(out, ta, u, '五段$u過去', tier: 1, priority: 51);
    _add(out, '$teいる', u, '五段$uている', tier: 1, priority: 52);
    _add(out, '$teいた', u, '五段$uていた', tier: 1, priority: 53);
    _add(out, '$teいます', u, '五段$uています', tier: 1, priority: 54);
    _add(out, '$teいました', u, '五段$uていました', tier: 1, priority: 55);
    _add(out, '$teいない', u, '五段$uていない', tier: 1, priority: 56);
    _add(out, '$teおく', u, '五段$uておく', tier: 3, priority: 60);
    _add(out, '$teしまう', u, '五段$uてしまう', tier: 3, priority: 61);
    _add(out, '$teみる', u, '五段$uてみる', tier: 3, priority: 62);
    // desiderative / while / appearance / too much / easy-hard
    _add(out, '$iたい', u, '五段$uたい', tier: 1, priority: 44);
    _add(out, '$iたかった', u, '五段$uたかった', tier: 1, priority: 45);
    _add(out, '$iたくない', u, '五段$uたくない', tier: 1, priority: 46);
    _add(out, '$iながら', u, '五段$uながら', tier: 2, priority: 80);
    _add(out, '$iそう', u, '五段$uそう', tier: 2, priority: 81);
    _add(out, '$iすぎる', u, '五段$uすぎる', tier: 2, priority: 82);
    _add(out, '$iやすい', u, '五段$uやすい', tier: 2, priority: 83);
    _add(out, '$iにくい', u, '五段$uにくい', tier: 2, priority: 84);
  }

  // ---- ichidan ----
  for (final (suffix, replacement, reason, tier, priority) in const [
    ('ます', 'る', '一段ます', 1, 10),
    ('ません', 'る', '一段ません', 1, 11),
    ('ました', 'る', '一段ました', 1, 12),
    ('ませんでした', 'る', '一段ませんでした', 1, 13),
    ('ましょう', 'る', '一段ましょう', 1, 14),
    ('ない', 'る', '一段ない', 1, 20),
    ('なかった', 'る', '一段なかった', 1, 21),
    ('なくて', 'る', '一段なくて', 1, 22),
    ('なければ', 'る', '一段なければ', 1, 23),
    ('ないで', 'る', '一段ないで', 1, 24),
    ('た', 'る', '一段過去', 1, 50),
    ('て', 'る', '一段て形', 1, 51),
    ('たら', 'る', '一段たら', 2, 52),
    ('たり', 'る', '一段たり', 2, 53),
    ('ている', 'る', '一段ている', 2, 54),
    ('ていた', 'る', '一段ていた', 2, 55),
    ('ています', 'る', '一段ています', 2, 56),
    ('ていました', 'る', '一段ていました', 2, 57),
    ('れば', 'る', '一段仮定', 2, 60),
    ('ろ', 'る', '一段命令', 3, 70),
    ('よ', 'る', '一段命令', 3, 71),
    ('よう', 'る', '一段意向', 2, 61),
    ('られる', 'る', '一段受身/可能', 2, 30),
    ('させる', 'る', '一段使役', 2, 32),
    ('させられる', 'る', '一段使役受身', 2, 33),
    ('れる', 'る', 'ら抜き可能', 3, 90),
    ('たい', 'る', '一段たい', 2, 44),
    ('たかった', 'る', '一段たかった', 2, 45),
    ('たくない', 'る', '一段たくない', 2, 46),
    ('ながら', 'る', '一段ながら', 2, 80),
    ('そう', 'る', '一段そう', 2, 81),
    ('すぎる', 'る', '一段すぎる', 2, 82),
    ('やすい', 'る', '一段やすい', 2, 83),
    ('にくい', 'る', '一段にくい', 2, 84),
  ]) {
    _add(out, suffix, replacement, reason, tier: tier, priority: priority);
  }

  // ---- suru ----
  for (final (suffix, reason, priority) in const [
    ('します', 'するます', 10),
    ('しません', 'するません', 11),
    ('しました', 'するました', 12),
    ('しませんでした', 'するませんでした', 13),
    ('しましょう', 'するましょう', 14),
    ('しない', 'するない', 20),
    ('しなかった', 'するなかった', 21),
    ('しなくて', 'するなくて', 22),
    ('しなければ', 'するなければ', 23),
    ('しないで', 'するないで', 24),
    ('して', 'するて形', 50),
    ('した', 'する過去', 51),
    ('しよう', 'する意向', 40),
    ('すれば', 'する仮定', 41),
    ('しろ', 'する命令', 70),
    ('せよ', 'する命令', 71),
    ('される', 'する受身', 30),
    ('させる', 'する使役', 32),
    ('させられる', 'する使役受身', 33),
    ('しています', 'するています', 56),
    ('していた', 'するていた', 55),
    ('したい', 'するたい', 44),
    ('しながら', 'するながら', 80),
    ('しそう', 'するそう', 81),
    ('しすぎる', 'するすぎる', 82),
  ]) {
    _add(
      out,
      suffix,
      'する',
      reason,
      tier: (suffix == 'しろ' || suffix == 'せよ') ? 1 : 2,
      priority: priority,
    );
  }

  // ---- kuru ----
  for (final (suffix, reason, priority) in const [
    ('きます', 'くるます', 10),
    ('きません', 'くるません', 11),
    ('きました', 'くるました', 12),
    ('きませんでした', 'くるませんでした', 13),
    ('こない', 'くるない', 20),
    ('こなかった', 'くるなかった', 21),
    ('こなくて', 'くるなくて', 22),
    ('こなければ', 'くるなければ', 23),
    ('きて', 'くるて形', 50),
    ('きた', 'くる過去', 51),
    ('こよう', 'くる意向', 40),
    ('くれば', 'くる仮定', 41),
    ('こられる', 'くる受身', 30),
    ('こさせる', 'くる使役', 32),
    ('こさせられる', 'くる使役受身', 33),
    ('こい', 'くる命令', 70),
    ('きています', 'くることができる', 56),
  ]) {
    _add(
      out,
      suffix,
      'くる',
      reason,
      tier: (suffix == 'こさせる' || suffix == 'こさせられる' || suffix == 'こい')
          ? 0
          : 1,
      priority: priority,
      minStem: 0,
    );
  }

  // ---- i-adjective ----
  for (final (suffix, replacement, reason, tier, priority) in const [
    ('かった', 'い', 'い形容詞過去', 1, 10),
    ('くなかった', 'い', 'い形容詞否定過去', 1, 11),
    ('くない', 'い', 'い形容詞否定', 1, 12),
    ('くて', 'い', 'い形容詞て形', 1, 13),
    ('ければ', 'い', 'い形容詞仮定', 2, 20),
    ('かったら', 'い', 'い形容詞たら', 2, 21),
    ('かったり', 'い', 'い形容詞たり', 2, 22),
    ('く', 'い', 'い形容詞連用', 2, 30),
    ('そう', 'い', 'い形容詞そう', 1, 5),
    ('さ', 'い', 'い形容詞名詞化', 3, 41),
    ('すぎる', 'い', 'い形容詞すぎる', 3, 42),
  ]) {
    _add(out, suffix, replacement, reason, tier: tier, priority: priority);
  }

  // ---- na-adjective / noun / copula ----
  for (final (suffix, reason, priority) in const [
    ('だった', '形容動詞過去', 10),
    ('じゃない', '形容動詞否定', 11),
    ('ではない', '形容動詞否定', 12),
    ('じゃなかった', '形容動詞否定過去', 13),
    ('ではなかった', '形容動詞否定過去', 14),
    ('でした', '形容動詞過去敬体', 15),
    ('じゃありません', '形容動詞否定敬体', 16),
    ('ではありません', '形容動詞否定敬体', 17),
    ('じゃありませんでした', '形容動詞否定過去敬体', 18),
    ('ではありませんでした', '形容動詞否定過去敬体', 19),
    ('ならば', '形容動詞仮定', 20),
    ('なら', '形容動詞仮定', 21),
    ('だろう', '形容動詞推量', 22),
    ('でしょう', '形容動詞推量', 23),
    ('で', '形容動詞連用', 30),
    ('に', '形容動詞連用', 31),
    ('な', '形容動詞連体', 32),
    ('だ', '断定', 33),
    ('です', '丁寧断定', 34),
  ]) {
    _add(
      out,
      suffix,
      '',
      reason,
      tier: suffix.length >= 2 ? 1 : 3,
      priority: priority,
      minStem: 1,
    );
  }

  return out;
}

const Map<String, String> _aRowToU = {
  'か': 'く',
  'が': 'ぐ',
  'さ': 'す',
  'た': 'つ',
  'な': 'ぬ',
  'は': 'ふ',
  'ば': 'ぶ',
  'ま': 'む',
  'ら': 'る',
  'わ': 'う',
};

const Set<String> _eRow = {
  'け', 'げ', 'せ', 'ぜ', 'て', 'で', 'ね', 'へ', 'べ', 'ぺ', 'め', 'れ',
};

const List<String> _causativeSuffixes = [
  'させられる',
  'させられた',
  'させる',
  'させた',
  'させます',
  'させました',
  'させません',
  'させませんでした',
  'せられる',
  'せられた',
  'せる',
  'せた',
  'せます',
  'せました',
  'せません',
];

(String, String)? _causativeBase(String word) {
  for (final suffix in _causativeSuffixes) {
    if (!word.endsWith(suffix) || word.length <= suffix.length) continue;
    final prefix = word.substring(0, word.length - suffix.length);
    final last = prefix.substring(prefix.length - 1);
    final u = _aRowToU[last];
    if (u != null) {
      return ('${prefix.substring(0, prefix.length - 1)}$u', suffix);
    }
    if (_eRow.contains(last)) {
      return ('$prefixる', suffix);
    }
  }
  return null;
}

class _Pending {
  _Pending(
    this.word,
    this.trace,
    this.depth,
    this.tier,
    this.suffixLength,
    this.priority,
  );

  final String word;
  final List<String> trace;
  final int depth;
  final int tier;
  final int suffixLength;
  final int priority;
}

/// Generate dictionary-form candidates for an inflected Japanese word.
///
/// This mirrors `src/touitsu/core/japanese.py` exactly: a class-aware suffix
/// BFS (depth 4, 60 results) with tiered rules and a causative-stem heuristic.
List<DeinflectCandidate> deinflect(
  String word, {
  int maxDepth = 4,
  int limit = 60,
}) {
  final original = word.trim();
  if (original.isEmpty) return const [];
  final normalized = normKey(original);
  final results = <DeinflectCandidate>[
    DeinflectCandidate(original, const []),
  ];
  final pendingByWord = <String, _Pending>{};
  final seen = <String>{normalized};

  final exact = _exactSuru[normalized];
  if (exact != null && seen.add(exact)) {
    final trace = ['$normalized→$exact（する活用）'];
    results.add(DeinflectCandidate(exact, trace));
    pendingByWord[exact] = _Pending(exact, trace, 0, 0, normalized.length, 0);
  }
  final causative = _causativeBase(normalized);
  if (causative != null) {
    final (base, matched) = causative;
    if (seen.add(base)) {
      final last = base.substring(base.length - 1);
      final trace = ['$matched→$last（使役/使役受身·词干判定）'];
      results.add(DeinflectCandidate(base, trace));
      pendingByWord[base] = _Pending(base, trace, 0, 0, matched.length, 0);
    }
  }

  var frontier = <(String, List<String>)>[(normalized, const [])];
  outer:
  for (var depth = 1; depth <= maxDepth; depth++) {
    final next = <(String, List<String>)>[];
    for (final (current, trace) in frontier) {
      for (final rule in _rules) {
        if (!current.endsWith(rule.suffix)) continue;
        final stem = current.substring(0, current.length - rule.suffix.length);
        if (stem.length < rule.minStem) continue;
        final candidate = '$stem${rule.replacement}';
        if (candidate.isEmpty || !seen.add(candidate)) continue;
        final newTrace = [
          ...trace,
          '${rule.suffix}→${rule.replacement}（${rule.reason}）',
        ];
        results.add(DeinflectCandidate(candidate, newTrace));
        pendingByWord[candidate] = _Pending(
          candidate,
          newTrace,
          depth,
          rule.tier,
          rule.suffix.length,
          rule.priority,
        );
        next.add((candidate, newTrace));
        if (results.length >= limit * 2) break outer;
      }
    }
    frontier = next;
    if (frontier.isEmpty || results.length >= limit * 2) break;
  }

  // The original is always first; every hypothesis keeps its BFS trace. The
  // pending list is already in insertion order, and the final ordering mirrors
  // Python's (tier, depth, -suffixLength, priority, len(word)).
  final ordered = List<DeinflectCandidate>.from(results);
  final stableIndex = <DeinflectCandidate, int>{
    for (var i = 0; i < ordered.length; i++) ordered[i]: i,
  };
  final rest = ordered.sublist(1)
    ..sort((a, b) {
      final pa = pendingByWord[a.word]!;
      final pb = pendingByWord[b.word]!;
      var c = pa.tier.compareTo(pb.tier);
      if (c != 0) return c;
      c = pa.depth.compareTo(pb.depth);
      if (c != 0) return c;
      c = pb.suffixLength.compareTo(pa.suffixLength);
      if (c != 0) return c;
      c = pa.priority.compareTo(pb.priority);
      if (c != 0) return c;
      c = a.word.length.compareTo(b.word.length);
      if (c != 0) return c;
      return stableIndex[a]!.compareTo(stableIndex[b]!);
    });
  return <DeinflectCandidate>[
    results.first,
    ...rest.take(limit - 1),
  ];
}

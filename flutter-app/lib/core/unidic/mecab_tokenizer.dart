import 'package:mecab/mecab.dart';

import '../japanese/normalize.dart';
import '../models/morpheme.dart';
import 'feature_schema.dart';
import 'kanji.dart';
import 'tokenizer.dart';

/// Synchronous wrapper around the bundled MeCab native library.
///
/// This class is used inside the dedicated MeCab worker isolate (pitch/trim)
/// and inside build isolates (readings/recommend). Creating it on a host
/// without an Android native asset throws; tests use a fake [Tokenizer].
class MecabTokenizer implements Tokenizer {
  MecabTokenizer._(this._mecab, this.schema);

  final Mecab _mecab;
  final FeatureSchema schema;

  factory MecabTokenizer.open(String unidicDir) {
    final mecab = Mecab.init(unidicDir);
    try {
      final probe = _rawTokens(mecab.rawParse('猫'));
      final count = probe.isEmpty ? 0 : probe.first.$2.length;
      return MecabTokenizer._(mecab, FeatureSchema.fromFieldCount(count));
    } catch (_) {
      mecab.dispose();
      rethrow;
    }
  }

  static List<(String, List<String>)> _rawTokens(String raw) {
    final out = <(String, List<String>)>[];
    for (final line in raw.split('\n')) {
      if (line.isEmpty || line == 'EOS') continue;
      final tab = line.indexOf('\t');
      if (tab <= 0) continue;
      out.add((
        line.substring(0, tab),
        parseCsvFeatures(line.substring(tab + 1)),
      ));
    }
    return out;
  }

  @override
  List<Morpheme> tokenize(String text) {
    if (text.isEmpty) return const [];
    return [
      for (final (surface, fields) in _rawTokens(_mecab.rawParse(text)))
        morphemeFromFields(surface, fields, schema),
    ];
  }

  @override
  String? readingFor(String word) {
    if (word.isEmpty || !hasKanji(word)) return null;
    final parts = <String>[];
    for (final morpheme in tokenize(word)) {
      parts.add(morpheme.pron ?? morpheme.lForm ?? morpheme.surface);
    }
    if (parts.isEmpty) return null;
    return katakanaToHiragana(parts.join());
  }

  @override
  List<String> shortUnits(String text) {
    return [
      for (final morpheme in tokenize(text))
        if (morpheme.surface.trim().isNotEmpty) morpheme.surface,
    ];
  }

  @override
  List<String> lemmas(String word) {
    final out = <String>[];
    for (final morpheme in tokenize(word)) {
      final lemma = morpheme.lemma.trim();
      if (lemma.isEmpty ||
          lemma == '*' ||
          lemma == word ||
          out.contains(lemma)) {
        continue;
      }
      out.add(lemma);
    }
    return out;
  }

  static const Set<String> _allowedPos = {
    '名詞',
    '動詞',
    '形容詞',
    '形状詞',
    '副詞',
    '接頭辞',
    '接尾辞',
  };

  /// Recommend-pool POS gate: content words only, no pronouns/numerals or
  /// proper nouns, and every content token must be an allowed POS.
  bool posAllowed(String word) {
    final tokens = tokenize(word);
    if (tokens.isEmpty) return false;
    var hasContent = false;
    for (final morpheme in tokens) {
      if (morpheme.pos2 == '固有名詞' ||
          morpheme.pos1 == '代名詞' ||
          morpheme.pos1 == '数詞') {
        return false;
      }
      if (morpheme.isContent) {
        if (!_allowedPos.contains(morpheme.pos1)) return false;
        hasContent = true;
      }
    }
    return hasContent;
  }

  void dispose() => _mecab.dispose();
}

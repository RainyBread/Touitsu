/// Continuous-lookup input parser, ported from `web/lib/batch.js`.
class BatchParse {
  const BatchParse({
    required this.words,
    required this.quoted,
    required this.segments,
    required this.overLimit,
    required this.singleQuoted,
  });

  final List<String> words;
  final List<bool> quoted;
  final int segments;
  final bool overLimit;
  final bool singleQuoted;
}

const int kBatchMaxWords = 10;
const String _openQuotes = '"“';
const String _closeQuotes = '"”';
final RegExp _separator = RegExp(r'[\s　]');

/// Split committed search text into words for continuous lookup.
///
/// Half/full-width spaces, tabs and newlines separate words; quotes keep
/// spaces inside one word and are removed; empty segments and consecutive
/// duplicates are dropped. The caller decides what to do over the limit.
BatchParse parseBatch(String? text) {
  final source = text ?? '';
  final words = <String>[];
  final quoted = <bool>[];
  var segments = 0;
  var buffer = StringBuffer();
  var inQuote = false;
  var wasQuoted = false;

  void push() {
    final word = buffer.toString().trim();
    if (word.isNotEmpty) {
      segments += 1;
      if (words.isEmpty || words.last != word) {
        words.add(word);
        quoted.add(wasQuoted);
      }
    }
    buffer = StringBuffer();
    wasQuoted = false;
  }

  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    if (inQuote) {
      if (_closeQuotes.contains(ch)) {
        inQuote = false;
      } else {
        buffer.write(ch);
        if (!_separator.hasMatch(ch)) wasQuoted = true;
      }
      continue;
    }
    if (_openQuotes.contains(ch)) {
      inQuote = true;
      continue;
    }
    if (_separator.hasMatch(ch)) {
      push();
      continue;
    }
    buffer.write(ch);
  }
  push();

  final trimmed = source.trim();
  final singleQuoted = segments == 1 &&
      words.length == 1 &&
      quoted[0] &&
      trimmed.length >= 2 &&
      _openQuotes.contains(trimmed[0]) &&
      _closeQuotes.contains(trimmed[trimmed.length - 1]);

  return BatchParse(
    words: words,
    quoted: quoted,
    segments: segments,
    overLimit: words.length > kBatchMaxWords,
    singleQuoted: singleQuoted,
  );
}

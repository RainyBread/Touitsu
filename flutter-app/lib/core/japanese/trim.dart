/// Unicode-aware word-character test (letters, numbers, marks, underscore).
/// Python's `\w` is Unicode by default; Dart's `\w` is ASCII, so a plain
/// `^[\W_]+$` regex would classify 猫 as punctuation. Keep the intent instead.
final RegExp _wordChar = RegExp(r'[\p{L}\p{N}\p{M}_]', unicode: true);

/// True when [text] contains no letter/number/mark/underscore at all.
bool isPunctuationOnly(String text) => !_wordChar.hasMatch(text);

/// Whether a token can change a text prefix (whitespace/punctuation cannot).
bool isUsableToken(String surface) {
  final s = surface.trim();
  return s.isNotEmpty && !isPunctuationOnly(s);
}

/// Selection-lookup fallback: progressively remove trailing UniDic tokens.
///
/// Always returns the stripped original first, then each shorter prefix with
/// the last token removed, skipping empty/duplicate/punctuation-only strings.
List<String> trimCandidates(String text, List<String> tokens) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];
  final out = <String>[trimmed];
  final remaining = <String>[
    for (final token in tokens)
      if (token.isNotEmpty) token,
  ];
  while (remaining.isNotEmpty) {
    remaining.removeLast();
    final candidate = remaining.join().trim();
    if (candidate.isEmpty ||
        out.contains(candidate) ||
        isPunctuationOnly(candidate)) {
      continue;
    }
    out.add(candidate);
  }
  return out;
}

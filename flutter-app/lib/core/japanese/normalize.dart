import 'package:unorm_dart/unorm_dart.dart' as unorm;

/// Katakana U+30A1..U+30F6 -> hiragana (offset 0x60), matching the desktop
/// `japanese.katakana_to_hiragana`. ヷ..ヺ and ・ are intentionally untouched.
String katakanaToHiragana(String text) {
  final out = StringBuffer();
  for (final rune in text.runes) {
    if (rune >= 0x30a1 && rune <= 0x30f6) {
      out.writeCharCode(rune - 0x60);
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Approximates Python's `str.casefold()` on top of Dart's locale-independent
/// `toLowerCase()`. The extra mappings cover the common full-fold expansions;
/// Japanese dictionary keys only need ASCII lowercasing in practice.
String caseFold(String text) {
  final lower = text.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    switch (rune) {
      case 0x00df || 0x1e9e: // ß, ẞ
        out.write('ss');
      case 0x03c2: // ς
        out.write('σ');
      case 0x0130: // İ
        out.write('i̇');
      case 0x0149: // ŉ
        out.write('ʼn');
      case 0x01f0: // ǰ
        out.write('ǰ');
      default:
        out.writeCharCode(rune);
    }
  }
  return out.toString();
}

/// Lookup-key normalization: NFKC -> katakana to hiragana -> casefold -> trim.
/// This is the single source of truth for `key_norm`, reading keys and query
/// normalization; keep it byte-for-byte compatible with the desktop app.
String normKey(String text) {
  final normalized = unorm.nfkc(text);
  return caseFold(katakanaToHiragana(normalized)).trim();
}

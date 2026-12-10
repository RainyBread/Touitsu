/// One UniDic morpheme, mirroring the desktop `/api/pitch` extractor fields.
///
/// The inflected-pitch display rules are intentionally not part of this model;
/// they live in a separate engine so an in-flight change to that feature can
/// land without touching tokenization/readings.
class Morpheme {
  const Morpheme({
    required this.surface,
    required this.lemma,
    required this.pos1,
    required this.pos2,
    required this.cType,
    required this.cForm,
    required this.pron,
    required this.kana,
    required this.pronBase,
    required this.kanaBase,
    required this.nucleus,
    required this.accent,
    required this.punct,
    required this.lForm,
  });

  final String surface;
  final String lemma;
  final String pos1;
  final String pos2;
  final String cType;
  final String cForm;
  final String? pron;
  final String? kana;
  final String? pronBase;
  final String? kanaBase;
  final int? nucleus;
  final String? accent;
  final bool punct;

  /// Dictionary-form reading (UniDic `lForm`); used by the reading index and
  /// Anki export. Surface `pron` is preferred there when present.
  final String? lForm;

  bool get isContent => const {
        '名詞',
        '動詞',
        '形容詞',
        '形状詞',
        '副詞',
        '連体詞',
        '接続詞',
        '感動詞',
        '接頭辞',
        '接尾辞',
      }.contains(pos1);
}

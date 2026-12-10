import '../models/morpheme.dart';

/// UniDic feature layouts differ by release. Fugashi recognizes 17/26/29-field
/// schemas; we map the same indices from the raw MeCab feature string.
class FeatureSchema {
  const FeatureSchema({
    required this.fieldCount,
    required this.pos1,
    required this.pos2,
    required this.cType,
    required this.cForm,
    required this.lForm,
    required this.lemma,
    required this.pron,
    required this.pronBase,
    required this.kana,
    required this.kanaBase,
    required this.aType,
  });

  final int fieldCount;
  final int pos1;
  final int pos2;
  final int cType;
  final int cForm;
  final int lForm;
  final int lemma;
  final int pron;
  final int pronBase;
  final int kana;
  final int kanaBase;
  final int aType;

  bool get hasAccent => aType >= 0;
  bool get hasWritingKana => kana >= 0;

  static const FeatureSchema uniDic29 = FeatureSchema(
    fieldCount: 29,
    pos1: 0,
    pos2: 1,
    cType: 4,
    cForm: 5,
    lForm: 6,
    lemma: 7,
    pron: 9,
    pronBase: 11,
    kana: 20,
    kanaBase: 21,
    aType: 24,
  );

  static const FeatureSchema uniDic26 = FeatureSchema(
    fieldCount: 26,
    pos1: 0,
    pos2: 1,
    cType: 4,
    cForm: 5,
    lForm: 6,
    lemma: 7,
    pron: 9,
    pronBase: 11,
    kana: 17,
    kanaBase: 18,
    aType: 23,
  );

  static const FeatureSchema uniDic17 = FeatureSchema(
    fieldCount: 17,
    pos1: 0,
    pos2: 1,
    cType: 4,
    cForm: 5,
    lForm: 6,
    lemma: 7,
    pron: 9,
    pronBase: 11,
    kana: -1,
    kanaBase: -1,
    aType: -1,
  );

  static FeatureSchema fromFieldCount(int count) {
    if (count == 29) return uniDic29;
    if (count == 26) return uniDic26;
    if (count == 17) return uniDic17;
    if (count > 29) return uniDic29;
    if (count > 26) return uniDic26;
    if (count > 17) return uniDic17;
    return uniDic17;
  }
}

/// Parse one MeCab feature string. UniDic aType values such as `"0,5"` are
/// quoted because they contain a comma, so a naive split is not enough.
List<String> parseCsvFeatures(String raw) {
  if (!raw.contains('"')) return raw.split(',');
  final out = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < raw.length; i++) {
    final ch = raw[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < raw.length && raw[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(ch);
      }
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
    } else if (ch == ',') {
      out.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(ch);
    }
  }
  out.add(buffer.toString());
  return out;
}

String? _clean(String? value) =>
    value == null || value.isEmpty || value == '*' ? null : value;

Morpheme morphemeFromFields(
  String surface,
  List<String> fields,
  FeatureSchema schema,
) {
  String at(int index) =>
      index >= 0 && index < fields.length ? fields[index] : '';
  final pos1 = at(schema.pos1);
  final atype = schema.hasAccent ? _clean(at(schema.aType)) : null;
  final accent = atype;
  final nucleus = atype != null && !atype.contains(',') ? int.tryParse(atype) : null;
  return Morpheme(
    surface: surface,
    lemma: at(schema.lemma),
    pos1: pos1,
    pos2: at(schema.pos2),
    cType: at(schema.cType),
    cForm: at(schema.cForm),
    pron: _clean(at(schema.pron)),
    kana: schema.hasWritingKana ? _clean(at(schema.kana)) : null,
    pronBase: _clean(at(schema.pronBase)),
    kanaBase: schema.hasWritingKana ? _clean(at(schema.kanaBase)) : null,
    nucleus: nucleus,
    accent: accent,
    punct: pos1 == '補助記号',
    lForm: _clean(at(schema.lForm)),
  );
}

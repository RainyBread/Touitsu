/// Tag display registry and dictionary-name tag inference, ported from
/// `src/touitsu/core/tags.py` and `catalog.infer_tags`.
class TagDisplay {
  const TagDisplay({
    required this.id,
    required this.label,
    required this.color,
    required this.bg,
    required this.order,
  });

  final String id;
  final String label;
  final int color;
  final int bg;
  final int order;
}

const List<TagDisplay> kDefaultTags = [
  TagDisplay(
    id: 'ja_zh',
    label: '日中',
    color: 0xffd64545,
    bg: 0xfffdecec,
    order: 10,
  ),
  TagDisplay(
    id: 'zh_ja',
    label: '中日',
    color: 0xff2f6fed,
    bg: 0xffeaf1fe,
    order: 20,
  ),
  TagDisplay(
    id: 'ja_ja',
    label: '日日',
    color: 0xff1f9d55,
    bg: 0xffe8f6ee,
    order: 30,
  ),
  TagDisplay(
    id: 'dual',
    label: '双解',
    color: 0xff0e7c86,
    bg: 0xffe6f4f5,
    order: 40,
  ),
  TagDisplay(
    id: 'grammar',
    label: '语法',
    color: 0xff8a5cf6,
    bg: 0xfff2edfe,
    order: 50,
  ),
  TagDisplay(
    id: 'pitch',
    label: '音调',
    color: 0xffc77700,
    bg: 0xfffff3e0,
    order: 60,
  ),
  TagDisplay(
    id: 'thesaurus',
    label: '类语',
    color: 0xffb5479a,
    bg: 0xfff8edf5,
    order: 70,
  ),
  TagDisplay(
    id: 'kanji',
    label: '汉字',
    color: 0xff5c6673,
    bg: 0xffeef0f3,
    order: 80,
  ),
  TagDisplay(
    id: 'etymology',
    label: '语源',
    color: 0xff7a6a2f,
    bg: 0xfff3f0e2,
    order: 90,
  ),
  TagDisplay(
    id: 'other',
    label: '其他',
    color: 0xff5c6673,
    bg: 0xffeef0f3,
    order: 100,
  ),
  TagDisplay(
    id: 'unknown',
    label: '未分类',
    color: 0xff5c6673,
    bg: 0xffeef0f3,
    order: 999,
  ),
];

final Map<String, TagDisplay> _byId = {
  for (final tag in kDefaultTags) tag.id: tag,
};

/// Built-in tags keep their curated label/colour. User-defined tags are shown
/// verbatim instead of collapsing every one of them into “未分类”, which made
/// custom tags indistinguishable (and looked like a crash when several were
/// added).
TagDisplay displayFor(String id) {
  final known = _byId[id];
  if (known != null) return known;
  final label = id.trim();
  if (label.isEmpty) return _byId['unknown']!;
  return TagDisplay(
    id: label,
    label: label,
    color: 0xff5c6673,
    bg: 0xffeef0f3,
    order: 500,
  );
}

String tagLabel(String id) => displayFor(id).label;

const Map<String, List<String>> _tagRules = {
  'pitch': ['アクセント', '音調', '発音'],
  'thesaurus': ['類語', '類義', 'シソーラス', '語感'],
  'dual': ['双解'],
  'ja_ja': ['国語', '日日', '明鏡', '大辞林', '広辞苑', '新明解', '日本語大辞典', '大辞泉'],
  'ja_zh': ['日汉', '日漢'],
  'zh_ja': ['中日', '汉日', '漢日'],
  'grammar': ['文型', '句型', '文法', '语法', 'てにをは', 'JLPT', '表現文型', '複合動詞'],
  'kanji': ['漢字', '漢辞海', '漢検', '漢和'],
  'etymology': ['語源'],
};

/// Infer one or more tags from a dictionary display name (first matches in
/// the desktop's fixed order). Returns `['other']` when nothing matches.
List<String> inferTags(String name) {
  final out = <String>[
    for (final entry in _tagRules.entries)
      if (entry.value.any(name.contains)) entry.key,
  ];
  return out.isEmpty ? const ['other'] : out;
}

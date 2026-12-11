final RegExp _kanji = RegExp(
  r'[㐀-䶿一-鿿豈-﫿々〆〇\u{20000}-\u{2ffff}]',
  unicode: true,
);

/// True when [text] contains a CJK ideograph, 々/〆/〇, or an Ext-B rune.
/// Pure kana is never sent through the reading index.
bool hasKanji(String text) => _kanji.hasMatch(text);

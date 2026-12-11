import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/models/morpheme.dart';
import 'package:touitsu/core/pitch/pitch_engine.dart';

Morpheme tok(
  String surface,
  String pos1, {
  String? lemma,
  String pos2 = '*',
  String cType = '*',
  String cForm = '*',
  String? kana,
  String? kanaBase,
  String? pron,
  String? accent,
}) {
  final atype = accent;
  final nucleus = atype != null && !atype.contains(',')
      ? int.tryParse(atype)
      : null;
  return Morpheme(
    surface: surface,
    lemma: lemma ?? surface,
    pos1: pos1,
    pos2: pos2,
    cType: cType,
    cForm: cForm,
    pron: pron ?? kana,
    kana: kana,
    pronBase: kanaBase,
    kanaBase: kanaBase ?? kana,
    nucleus: nucleus,
    accent: atype,
    punct: pos1 == '補助記号',
    lForm: null,
  );
}

String inflectedLabel(List<Morpheme> morphemes) =>
    labelText(labelPartsInflected(morphemes));

void main() {
  test('morae, patterns and hiragana', () {
    expect(splitMorae('ネコ'), ['ネ', 'コ']);
    expect(splitMorae('ニッポン'), ['ニ', 'ッ', 'ポ', 'ン']);
    expect(splitMorae('キャ'), ['キャ']);
    expect(splitMorae('コーヒー'), ['コ', 'ー', 'ヒ', 'ー']);
    expect(splitMorae('きょう'), ['きょ', 'う']);
    expect(pitchPattern(2, 1), ['H', 'L']);
    expect(pitchPattern(3, 2), ['L', 'H', 'L']);
    expect(pitchPattern(2, 0), ['L', 'H']);
    expect(pitchPattern(2, null), isEmpty);
    expect(typeLabel(2, 1), '頭高');
    expect(typeLabel(3, 2), '中高');
    expect(typeLabel(2, 2), '尾高');
    expect(typeLabel(2, 0), '平板');
    expect(toHiraganaForTest('ヴァイオリン'), 'ゔぁいおりん');
  });

  test('accent segments use the first aType value', () {
    expect(accentSegments('うわぐすり', '3').map((s) => s.hit).toList(), [
      false,
      false,
      true,
      false,
      false,
    ]);
    expect(accentSegments('そうちょう', '0').any((s) => s.hit), isFalse);
    expect(accentSegments('たべる', '*').any((s) => s.hit), isFalse);
    expect(accentSegments('ところ', '3,0').map((s) => s.hit).toList(), [
      false,
      false,
      true,
    ]);
    expect(accentSegments('とりあつかう', '0,5').any((s) => s.hit), isFalse);
    expect(accentNumber('0'), 0);
    expect(accentNumber('0,5'), 0);
    expect(accentNumber('*'), isNull);
  });

  test('lemma capsule keeps every content word', () {
    final morphemes = [
      tok('人', '名詞', pos2: '普通名詞', kanaBase: 'ヒト', accent: '0'),
      tok('を', '助詞', pos2: '格助詞', kanaBase: 'ヲ'),
      tok('感動', '名詞', pos2: '普通名詞', kanaBase: 'カンドウ', accent: '0'),
      tok(
        'さ',
        '動詞',
        lemma: '為る',
        pos2: '非自立可能',
        cForm: '未然形-一般',
        kanaBase: 'スル',
        accent: '0',
      ),
      tok('せる', '助動詞', kanaBase: 'セル'),
      tok('所', '名詞', pos2: '普通名詞', kanaBase: 'トコロ', accent: '3,0'),
      tok('が', '助詞', pos2: '格助詞', kanaBase: 'ガ'),
      tok('ある', '動詞', lemma: '有る', pos2: '非自立可能', kanaBase: 'アル', accent: '1'),
    ];
    expect(
      labelText(labelParts(morphemes)),
      'ひと[0]　かんどう[0]　する[0]　ところ[3,0]　ある[1]',
    );
  });

  test('token segments choose lookup words and mark inflection', () {
    final segs = tokenSegments([
      tok('人', '名詞', kanaBase: 'ヒト', accent: '0'),
      tok(
        'さ',
        '動詞',
        lemma: '為る',
        pos2: '非自立可能',
        cForm: '未然形-一般',
        kanaBase: 'スル',
        accent: '0',
      ),
      tok('ある', '動詞', lemma: '有る', kanaBase: 'アル', accent: '1'),
      tok('アメリカ', '名詞', kanaBase: 'アメリカ'),
      tok(
        '食べ',
        '動詞',
        lemma: '食べる',
        cForm: '未然形-一般',
        kanaBase: 'タベル',
        accent: '2',
      ),
    ]);
    expect(segs.map((s) => s.word).toList(), ['人', 'する', 'ある', 'アメリカ', '食べる']);
    expect(segs[1].inflected, isTrue);
  });

  test('inflected kana segments expose a lemma-first lookup', () {
    final segs = inflectedSegments([
      tok(
        'たべ',
        '動詞',
        lemma: '食べる',
        cType: '下一段-バ行',
        cForm: '連用形-一般',
        kana: 'タベ',
        kanaBase: 'タベル',
        accent: '2',
      ),
      tok(
        'いっ',
        '動詞',
        lemma: '言う',
        cType: '五段-ワア行',
        cForm: '連用形-促音便',
        kana: 'イッ',
        kanaBase: 'イウ',
        accent: '0',
      ),
      tok(
        'し',
        '動詞',
        lemma: '為る',
        cType: 'サ行変格',
        cForm: '連用形-一般',
        kana: 'シ',
        kanaBase: 'スル',
        accent: '0',
      ),
      tok(
        'こ',
        '動詞',
        lemma: '来る',
        cType: 'カ行変格',
        cForm: '未然形-一般',
        kana: 'コ',
        kanaBase: 'クル',
        accent: '1',
      ),
      tok('ある', '動詞', lemma: '有る', kana: 'アル', kanaBase: 'アル', accent: '1'),
      tok('アメリカ', '名詞', kana: 'アメリカ', kanaBase: 'アメリカ'),
      tok(
        'サボっ',
        '動詞',
        lemma: 'サボる',
        cForm: '連用形-促音便',
        kana: 'サボッ',
        kanaBase: 'サボル',
        accent: '2',
      ),
      tok(
        '食べ',
        '動詞',
        lemma: '食べる',
        cForm: '未然形-一般',
        kana: 'タベ',
        kanaBase: 'タベル',
        accent: '2',
      ),
      tok(
        'たかかっ',
        '形容詞',
        lemma: '高い',
        cForm: '連用形-促音便',
        kana: 'タカカッ',
        kanaBase: 'タカイ',
        accent: '2',
      ),
    ]);
    expect(segs.map((s) => s.lookup).toList(), [
      'たべる',
      'いう',
      'する',
      'くる',
      'ある',
      'アメリカ',
      'サボる',
      '食べる',
      'たかい',
    ]);
    expect(peekQueries(segs[0]), ['たべる', 'たべ']);
    expect(
      peekQueries(
        const PitchSegment(
          surface: '食べ',
          lemma: '食べる',
          word: '食べる',
          lookup: '食べる',
          reading: 'たべ',
          accent: '2',
          pos1: '動詞',
          pos2: '*',
          cForm: '未然形-一般',
          content: true,
          inflected: true,
          punct: false,
        ),
      ),
      ['食べる'],
    );
  });

  test('inflected capsule covers the 助ける table', () {
    Morpheme stem() => tok(
      '助け',
      '動詞',
      lemma: '助ける',
      cType: '下一段-カ行',
      cForm: '連用形-一般',
      kana: 'タスケ',
      kanaBase: 'タスケル',
      accent: '3',
    );
    final te = tok('て', '助詞', pos2: '接続助詞', kana: 'テ');
    final ta = tok('た', '助動詞', cType: '助動詞-タ', cForm: '終止形-一般', kana: 'タ');
    final nai = tok('ない', '助動詞', cType: '助動詞-ナイ', cForm: '終止形-一般', kana: 'ナイ');
    final tai = tok('たい', '助動詞', cType: '助動詞-タイ', cForm: '終止形-一般', kana: 'タイ');
    final masu = tok('ます', '助動詞', cType: '助動詞-マス', cForm: '終止形-一般', kana: 'マス');
    final masa = tok('ませ', '助動詞', cType: '助動詞-マス', cForm: '未然形-一般', kana: 'マセ');
    final n = tok('ん', '助動詞', cType: '助動詞-ヌ', cForm: '終止形-撥音便', kana: 'ン');
    final mashi = tok(
      'まし',
      '助動詞',
      cType: '助動詞-マス',
      cForm: '連用形-一般',
      kana: 'マシ',
    );
    final rareru = tok(
      'られる',
      '助動詞',
      cType: '助動詞-レル',
      cForm: '終止形-一般',
      kana: 'ラレル',
    );
    final saseru = tok(
      'させる',
      '助動詞',
      cType: '下一段-サ行',
      cForm: '終止形-一般',
      kana: 'サセル',
    );

    expect(inflectedLabel([stem()]), 'たすけ[2]');
    expect(inflectedLabel([stem(), te]), 'たすけて[2]');
    expect(inflectedLabel([stem(), ta]), 'たすけた[2]');
    expect(inflectedLabel([stem(), nai]), 'たすけない[3]');
    expect(inflectedLabel([stem(), tai]), 'たすけたい[4]');
    expect(inflectedLabel([stem(), masu]), 'たすけます[4]');
    expect(inflectedLabel([stem(), masa, n]), 'たすけません[5]');
    expect(inflectedLabel([stem(), mashi, ta]), 'たすけました[4]');
    expect(inflectedLabel([stem(), rareru]), 'たすけられる[5]');
    expect(inflectedLabel([stem(), saseru]), 'たすけさせる[5]');
  });

  test('te chains and unit splitting at content heads', () {
    final tabe = tok(
      '食べ',
      '動詞',
      lemma: '食べる',
      cType: '下一段-バ行',
      cForm: '連用形-一般',
      kana: 'タベ',
      kanaBase: 'タベル',
      accent: '2',
    );
    final te = tok('て', '助詞', pos2: '接続助詞', kana: 'テ');
    final iru = tok(
      'いる',
      '動詞',
      lemma: 'いる',
      pos2: '非自立可能',
      cType: '上一段-ア行',
      cForm: '終止形-一般',
      kana: 'イル',
      kanaBase: 'イル',
      accent: '0',
    );
    expect(inflectedLabel([tabe, te, iru]), 'たべて[1]　いる[0]');

    final you = tok('よう', '形状詞', pos2: '助動詞語幹', kana: 'ヨウ', accent: '1');
    final ni = tok('に', '助動詞', cType: '助動詞-ダ', cForm: '連用形-ニ', kana: 'ニ');
    final nara = tok(
      'なら',
      '動詞',
      lemma: 'なる',
      pos2: '非自立可能',
      cType: '五段-ラ行',
      cForm: '未然形-一般',
      kana: 'ナラ',
      kanaBase: 'ナル',
      accent: '1',
    );
    final nai = tok('ない', '助動詞', cType: '助動詞-ナイ', cForm: '終止形-一般', kana: 'ナイ');
    expect(inflectedLabel([you, ni, nara, nai]), 'ように[1]　ならない[2]');

    final natt = tok(
      'なっ',
      '動詞',
      lemma: 'なる',
      pos2: '非自立可能',
      cType: '五段-ラ行',
      cForm: '連用形-促音便',
      kana: 'ナッ',
      kanaBase: 'ナル',
      accent: '1',
    );
    expect(inflectedLabel([natt, te, iru]), 'なって[1]　いる[0]');

    final neko = tok('猫', '名詞', pos2: '普通名詞', kana: 'ネコ', accent: '1');
    final wo = tok('を', '助詞', pos2: '格助詞', kana: 'ヲ');
    expect(inflectedLabel([neko, wo, neko, wo]), 'ねこを[1]　ねこを[1]');
    expect(
      buildPitchUnits([
        neko,
        wo,
        neko,
        wo,
      ]).where((u) => u.kind == 'pitch').length,
      2,
    );
  });

  test('known heiban shows [0], unknown omits the bracket', () {
    final gakko = tok('学校', '名詞', pos2: '普通名詞', kana: 'ガッコウ', accent: '0');
    final ni = tok('に', '助詞', pos2: '格助詞', kana: 'ニ');
    expect(inflectedLabel([gakko, ni]), 'がっこうに[0]');
    expect(labelText(labelParts([gakko])), 'がっこう[0]');
    expect(
      inflectedSegments([gakko, ni]).firstWhere((s) => s.content).accent,
      '0',
    );
    final unknown = tok('謎', '名詞', pos2: '普通名詞', kana: 'ナゾ');
    expect(inflectedLabel([unknown]), 'なぞ');
    final unknownSeg = inflectedSegments([
      unknown,
    ]).firstWhere((s) => s.content);
    expect(unknownSeg.accent, isNull);
  });

  test('punctuation is merged and never clickable', () {
    final morphemes = [
      tok('猫', '名詞', pos2: '普通名詞', kana: 'ネコ', accent: '1'),
      tok('が', '助詞', pos2: '格助詞', kana: 'ガ'),
      tok('、', '補助記号', pos2: '読点'),
      tok('好き', '形状詞', pos2: '一般', kana: 'スキ', accent: '2'),
      tok('。', '補助記号', pos2: '句点'),
      tok('「', '補助記号', pos2: '括弧開'),
    ];
    final segs = inflectedSegments(morphemes);
    expect(segs.where((s) => s.punct).map((s) => s.surface).toList(), [
      '、',
      '。「',
    ]);
    expect(segs.firstWhere((s) => s.punct).content, isFalse);
    expect(segs.firstWhere((s) => s.punct).reading, isEmpty);
    expect(inflectedLabel(morphemes), 'ねこが[1]　すき[2]');
    expect(labelText(labelParts(morphemes)), 'ねこ[1]　すき[2]');
    expect(
      tokenSegments(
        morphemes,
      ).where((s) => s.punct).map((s) => s.surface).toList(),
      ['、', '。「'],
    );
  });

  test('inflected capsule covers the 働く flat table', () {
    Morpheme ta() =>
        tok('た', '助動詞', cType: '助動詞-タ', cForm: '終止形-一般', kana: 'タ');
    Morpheme nakac() =>
        tok('なかっ', '助動詞', cType: '助動詞-ナイ', cForm: '連用形-促音便', kana: 'ナカッ');
    final ba = tok('ば', '助詞', pos2: '接続助詞', kana: 'バ');
    final tara = tok('たら', '助動詞', cType: '助動詞-タ', cForm: '仮定形-一般', kana: 'タラ');
    final masu = tok('ます', '助動詞', cType: '助動詞-マス', cForm: '終止形-一般', kana: 'マス');
    Morpheme stem(String surface, String cForm, String kana) => tok(
      surface,
      '動詞',
      lemma: '働く',
      cType: '五段-カ行',
      cForm: cForm,
      kana: kana,
      kanaBase: 'ハタラク',
      accent: '0',
    );

    expect(
      inflectedLabel([stem('働か', '未然形-一般', 'ハタラカ'), nakac(), ta()]),
      'はたらかなかった[5]',
    );
    expect(inflectedLabel([stem('働け', '仮定形-一般', 'ハタラケ'), ba]), 'はたらけば[4]');
    expect(inflectedLabel([stem('働い', '連用形-イ音便', 'ハタライ'), tara]), 'はたらいたら[5]');
    expect(inflectedLabel([stem('働き', '連用形-一般', 'ハタラキ'), masu]), 'はたらきます[5]');
  });

  test('inflected capsule walks causative/passive/tensed chains', () {
    Morpheme tabe(String cForm, [String? kana]) => tok(
      '食べ',
      '動詞',
      lemma: '食べる',
      cType: '下一段-バ行',
      cForm: cForm,
      kana: kana ?? 'タベ',
      kanaBase: 'タベル',
      accent: '2',
    );
    Morpheme sase(String cForm, [String? kana]) => tok(
      'させ',
      '助動詞',
      lemma: 'させる',
      cType: '下一段-サ行',
      cForm: cForm,
      kana: kana ?? 'サセ',
    );
    Morpheme rare(String cForm, [String? kana]) => tok(
      'られ',
      '助動詞',
      lemma: 'られる',
      cType: '助動詞-レル',
      cForm: cForm,
      kana: kana ?? 'ラレ',
    );
    Morpheme rareru() => tok(
      'られる',
      '助動詞',
      lemma: 'られる',
      cType: '助動詞-レル',
      cForm: '終止形-一般',
      kana: 'ラレル',
    );
    Morpheme ta() =>
        tok('た', '助動詞', cType: '助動詞-タ', cForm: '終止形-一般', kana: 'タ');
    Morpheme masu() =>
        tok('ます', '助動詞', cType: '助動詞-マス', cForm: '終止形-一般', kana: 'マス');
    Morpheme mashi() =>
        tok('まし', '助動詞', cType: '助動詞-マス', cForm: '連用形-一般', kana: 'マシ');
    final ba = tok('ば', '助詞', pos2: '接続助詞', kana: 'バ');
    final te = tok('て', '助詞', pos2: '接続助詞', kana: 'テ');
    final tara = tok('たら', '助動詞', cType: '助動詞-タ', cForm: '仮定形-一般', kana: 'タラ');
    final nai = tok('ない', '助動詞', cType: '助動詞-ナイ', cForm: '終止形-一般', kana: 'ナイ');
    final nakac = tok(
      'なかっ',
      '助動詞',
      cType: '助動詞-ナイ',
      cForm: '連用形-促音便',
      kana: 'ナカッ',
    );

    expect(
      inflectedLabel([tabe('未然形-一般'), sase('未然形-一般'), rare('連用形-一般'), ta()]),
      'たべさせられた[5]',
    );
    expect(inflectedLabel([tabe('未然形-一般'), sase('連用形-一般'), ta()]), 'たべさせた[3]');
    expect(inflectedLabel([tabe('未然形-一般'), sase('連用形-一般'), te]), 'たべさせて[3]');
    expect(
      inflectedLabel([tabe('未然形-一般'), sase('未然形-一般'), rare('連用形-一般'), te]),
      'たべさせられて[5]',
    );
    expect(
      inflectedLabel([tabe('未然形-一般'), sase('未然形-一般'), rare('連用形-一般'), tara]),
      'たべさせられたら[5]',
    );
    expect(inflectedLabel([tabe('未然形-一般'), rare('連用形-一般'), ta()]), 'たべられた[3]');
    expect(
      inflectedLabel([tabe('未然形-一般'), sase('未然形-一般'), rareru()]),
      'たべさせられる[6]',
    );
    expect(
      inflectedLabel([tabe('未然形-一般'), sase('連用形-一般'), rare('連用形-一般'), masu()]),
      'たべさせられます[7]',
    );
    expect(
      inflectedLabel([tabe('未然形-一般'), sase('連用形-一般'), mashi(), ta()]),
      'たべさせました[5]',
    );
    expect(
      inflectedLabel([
        tabe('未然形-一般'),
        sase('未然形-一般'),
        tok(
          'られれ',
          '助動詞',
          lemma: 'られる',
          cType: '助動詞-レル',
          cForm: '仮定形-一般',
          kana: 'ラレレ',
        ),
        ba,
      ]),
      'たべさせられれば[6]',
    );

    final hatarakasa = tok(
      '働かさ',
      '動詞',
      lemma: '働かす',
      cType: '五段-サ行',
      cForm: '未然形-一般',
      kana: 'ハタラカサ',
      accent: '0',
    );
    final re = tok(
      'れ',
      '助動詞',
      lemma: 'れる',
      cType: '助動詞-レル',
      cForm: '連用形-一般',
      kana: 'レ',
    );
    expect(inflectedLabel([hatarakasa, re, ta()]), 'はたらかされた[0]');
    final kakasa = tok(
      '書かさ',
      '動詞',
      lemma: '書かす',
      cType: '五段-サ行',
      cForm: '未然形-一般',
      kana: 'カカサ',
      accent: '2',
    );
    expect(inflectedLabel([kakasa, re, ta()]), 'かかされた[3]');

    expect(
      inflectedLabel([tabe('未然形-一般'), sase('未然形-一般'), rare('未然形-一般'), nai]),
      'たべさせられない[6]',
    );
    expect(
      inflectedLabel([
        tabe('未然形-一般'),
        sase('未然形-一般'),
        rare('未然形-一般'),
        nakac,
        ta(),
      ]),
      'たべさせられなかった[6]',
    );

    final taku = tok('たく', '助動詞', cType: '助動詞-タイ', cForm: '連用形-一般', kana: 'タク');
    expect(inflectedLabel([tabe('連用形-一般'), taku, nai]), 'たべたくない[3]');

    Morpheme iru(String cForm) => tok(
      'い',
      '動詞',
      lemma: 'いる',
      pos2: '非自立可能',
      cType: '上一段-ア行',
      cForm: cForm,
      kana: 'イ',
      kanaBase: 'イル',
      accent: '0',
    );
    expect(
      inflectedLabel([tabe('連用形-一般'), te, iru('終止形-一般'), nai]),
      'たべて[1]　いない[0]',
    );
    expect(
      inflectedLabel([tabe('連用形-一般'), te, iru('連用形-一般'), nakac, ta()]),
      'たべて[1]　いなかった[2]',
    );

    // The derived nucleus sits on the token that contains it, so the ribbon
    // can mark られ (relative [1]) rather than guessing from the whole unit.
    final derived = inflectedSegments([
      tabe('未然形-一般'),
      sase('未然形-一般'),
      rare('連用形-一般'),
      ta(),
    ]);
    expect(derived.map((s) => s.surface).toList(), ['食べ', 'させ', 'られ', 'た']);
    expect(derived.map((s) => s.accent).toList(), [null, null, '1', null]);
    final teIru = inflectedSegments([tabe('連用形-一般'), te, iru('終止形-一般')]);
    expect(teIru.map((s) => s.accent).toList(), ['1', null, '0']);
  });

  test('negative forms and 連母音 te/ta follow the surface rule', () {
    Morpheme nai() =>
        tok('ない', '助動詞', cType: '助動詞-ナイ', cForm: '終止形-一般', kana: 'ナイ');
    final te = tok('て', '助詞', pos2: '接続助詞', kana: 'テ');
    Morpheme ta() =>
        tok('た', '助動詞', cType: '助動詞-タ', cForm: '終止形-一般', kana: 'タ');
    final tara = tok('たら', '助動詞', cType: '助動詞-タ', cForm: '仮定形-一般', kana: 'タラ');

    final naru = tok(
      'なら',
      '動詞',
      lemma: 'なる',
      cType: '五段-ラ行',
      cForm: '未然形-一般',
      kana: 'ナラ',
      kanaBase: 'ナル',
      accent: '1',
    );
    expect(inflectedLabel([naru, nai()]), 'ならない[2]');

    final kaeru = tok(
      '帰ら',
      '動詞',
      lemma: '帰る',
      cType: '五段-ラ行',
      cForm: '未然形-一般',
      kana: 'カエラ',
      kanaBase: 'カエル',
      accent: '1',
    );
    expect(inflectedLabel([kaeru, nai()]), 'かえらない[3]');

    final deru = tok(
      '出',
      '動詞',
      lemma: '出る',
      cType: '下一段-ダ行',
      cForm: '未然形-一般',
      kana: 'デ',
      kanaBase: 'デル',
      accent: '1',
    );
    expect(inflectedLabel([deru, nai()]), 'でない[1]');

    final miru = tok(
      '見',
      '動詞',
      lemma: '見る',
      cType: '上一段-マ行',
      cForm: '未然形-一般',
      kana: 'ミ',
      kanaBase: 'ミル',
      accent: '1',
    );
    expect(inflectedLabel([miru, nai()]), 'みない[1]');

    final kuru = tok(
      '来',
      '動詞',
      lemma: '来る',
      cType: 'カ行変格',
      cForm: '未然形-一般',
      kana: 'コ',
      kanaBase: 'クル',
      accent: '1',
    );
    expect(inflectedLabel([kuru, nai()]), 'こない[1]');

    final taisuru = tok(
      '対し',
      '動詞',
      lemma: '対する',
      cType: 'サ行変格',
      cForm: '連用形-一般',
      kana: 'タイシ',
      kanaBase: 'タイスル',
      accent: '3',
    );
    expect(inflectedLabel([taisuru]), 'たいし[1]');
    expect(inflectedLabel([taisuru, te]), 'たいして[1]');
    expect(inflectedLabel([taisuru, ta()]), 'たいした[1]');
    expect(inflectedLabel([taisuru, tara]), 'たいしたら[1]');

    final aisuru = tok(
      '愛し',
      '動詞',
      lemma: '愛する',
      cType: 'サ行変格',
      cForm: '連用形-一般',
      kana: 'アイシ',
      kanaBase: 'アイスル',
      accent: '3',
    );
    expect(inflectedLabel([aisuru]), 'あいし[1]');
    expect(inflectedLabel([aisuru, te]), 'あいして[1]');

    final kaette = tok(
      '帰っ',
      '動詞',
      lemma: '帰る',
      cType: '五段-ラ行',
      cForm: '連用形-促音便',
      kana: 'カエッ',
      kanaBase: 'カエル',
      accent: '1',
    );
    expect(inflectedLabel([kaette, te]), 'かえって[1]');

    final kansuru = tok(
      '関し',
      '動詞',
      lemma: '関する',
      cType: 'サ行変格',
      cForm: '連用形-一般',
      kana: 'カンシ',
      kanaBase: 'カンスル',
      accent: '3',
    );
    expect(inflectedLabel([kansuru, te]), 'かんして[1]');

    final zokusuru = tok(
      '属し',
      '動詞',
      lemma: '属する',
      cType: 'サ行変格',
      cForm: '連用形-一般',
      kana: 'ゾクシ',
      kanaBase: 'ゾクスル',
      accent: '3',
    );
    expect(inflectedLabel([zokusuru, te]), 'ぞくして[2]');
  });

  test('three pitch units split at particles and dependent verbs', () {
    final you = tok('よう', '形状詞', pos2: '助動詞語幹', kana: 'ヨウ', accent: '1');
    final ni = tok('に', '助動詞', cType: '助動詞-ダ', cForm: '連用形-ニ', kana: 'ニ');
    final natt = tok(
      'なっ',
      '動詞',
      lemma: 'なる',
      pos2: '非自立可能',
      cType: '五段-ラ行',
      cForm: '連用形-促音便',
      kana: 'ナッ',
      kanaBase: 'ナル',
      accent: '1',
    );
    final te = tok('て', '助詞', pos2: '接続助詞', kana: 'テ');
    final iru = tok(
      'いる',
      '動詞',
      lemma: 'いる',
      pos2: '非自立可能',
      cType: '上一段-ア行',
      cForm: '終止形-一般',
      kana: 'イル',
      kanaBase: 'イル',
      accent: '0',
    );
    expect(inflectedLabel([you, ni, natt, te, iru]), 'ように[1]　なって[1]　いる[0]');
  });

  test('volitional forms use the penultimate mora', () {
    PitchSegment vol(
      String surface,
      String lemma,
      String cType,
      String kana,
      String kanaBase,
      String? accent,
    ) => PitchSegment(
      surface: surface,
      lemma: lemma,
      word: lemma,
      lookup: lemma,
      reading: kana.toLowerCase(),
      accent: accent,
      pos1: '動詞',
      pos2: '*',
      cForm: '意志推量形',
      content: true,
      inflected: true,
      punct: false,
    );
    expect(
      inflectedLabel([
        tok(
          'なしとげよう',
          '動詞',
          lemma: '成し遂げる',
          cType: '五段-ラ行',
          cForm: '意志推量形',
          kana: 'ナシトゲヨウ',
          kanaBase: 'ナシトゲル',
          accent: '4',
        ),
      ]),
      'なしとげよう[5]',
    );
    expect(
      inflectedLabel([
        tok(
          '書こう',
          '動詞',
          lemma: '書く',
          cType: '五段-カ行',
          cForm: '意志推量形',
          kana: 'カコウ',
          kanaBase: 'カク',
          accent: '1',
        ),
      ]),
      'かこう[2]',
    );
    expect(
      inflectedLabel([
        tok(
          '食べよう',
          '動詞',
          lemma: '食べる',
          cType: '下一段-バ行',
          cForm: '意志推量形',
          kana: 'タベヨウ',
          kanaBase: 'タベル',
          accent: '2',
        ),
      ]),
      'たべよう[3]',
    );
    expect(
      inflectedLabel([
        tok(
          'しよう',
          '動詞',
          lemma: '為る',
          cType: 'サ行変格',
          cForm: '意志推量形',
          kana: 'シヨウ',
          kanaBase: 'スル',
          accent: '0',
        ),
      ]),
      'しよう[2]',
    );
    expect(
      inflectedLabel([
        tok(
          '働こう',
          '動詞',
          lemma: '働く',
          cType: '五段-カ行',
          cForm: '意志推量形',
          kana: 'ハタラコウ',
          kanaBase: 'ハタラク',
          accent: '0',
        ),
      ]),
      'はたらこう[4]',
    );
    expect(
      inflectedLabel([
        tok(
          '浴びよう',
          '動詞',
          lemma: '浴びる',
          cType: '上一段-バ行',
          cForm: '意志推量形',
          kana: 'アビヨウ',
          kanaBase: 'アビル',
          accent: '0',
        ),
      ]),
      'あびよう[3]',
    );
    // Volitional N-1 is independent of aType, including a missing accent.
    expect(
      inflectedLabel([
        tok(
          'しよう',
          '動詞',
          lemma: '為る',
          cType: 'サ行変格',
          cForm: '意志推量形',
          kana: 'シヨウ',
          kanaBase: 'スル',
          accent: null,
        ),
      ]),
      'しよう[2]',
    );
    // `vol` keeps the test helper honest for accentless tokens.
    expect(vol('しよう', '為る', 'サ行変格', 'シヨウ', 'スル', null).lookup, '為る');
  });

  test('volitional stays N-1 through polite and derived chains', () {
    final tabe = tok(
      '食べ',
      '動詞',
      lemma: '食べる',
      cType: '下一段-バ行',
      cForm: '未然形-一般',
      kana: 'タベ',
      kanaBase: 'タベル',
      accent: '2',
    );
    final saseyo = tok(
      'させよう',
      '助動詞',
      lemma: 'させる',
      cType: '下一段-サ行',
      cForm: '意志推量形',
      kana: 'サセヨウ',
    );
    final rareyo = tok(
      'られよう',
      '助動詞',
      lemma: 'られる',
      cType: '助動詞-レル',
      cForm: '意志推量形',
      kana: 'ラレヨウ',
    );
    final sase = tok(
      'させ',
      '助動詞',
      lemma: 'させる',
      cType: '下一段-サ行',
      cForm: '未然形-一般',
      kana: 'サセ',
    );
    final masho = tok(
      'ましょう',
      '助動詞',
      lemma: 'ます',
      cType: '助動詞-マス',
      cForm: '意志推量形',
      kana: 'マショー',
    );
    expect(inflectedLabel([tabe, saseyo]), 'たべさせよう[5]');
    expect(inflectedLabel([tabe, sase, rareyo]), 'たべさせられよう[7]');
    final tasuke = tok(
      '助け',
      '動詞',
      lemma: '助ける',
      cType: '下一段-カ行',
      cForm: '連用形-一般',
      kana: 'タスケ',
      kanaBase: 'タスケル',
      accent: '3',
    );
    expect(inflectedLabel([tasuke, masho]), 'たすけましょー[5]');
  });
}

String toHiraganaForTest(String text) {
  // The engine keeps its own private helper; this mirrors the public rule.
  final out = StringBuffer();
  for (final rune in text.runes) {
    out.writeCharCode(rune >= 0x30a1 && rune <= 0x30f6 ? rune - 0x60 : rune);
  }
  return out.toString();
}

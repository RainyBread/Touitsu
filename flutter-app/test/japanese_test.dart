import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/japanese/japanese.dart';

void main() {
  test('katakana to hiragana', () {
    expect(katakanaToHiragana('ネコ'), 'ねこ');
    expect(katakanaToHiragana('テスト'), 'てすと');
    expect(katakanaToHiragana('引き上げる'), '引き上げる');
    expect(katakanaToHiragana('ヴァイオリン'), 'ゔぁいおりん');
  });

  test('normKey', () {
    expect(normKey('ネコ'), 'ねこ');
    expect(normKey('ＴＥＳＴ'), 'test');
    expect(normKey(' ABC '), 'abc');
    expect(normKey('ｶﾀｶﾅ'), 'かたかな');
  });

  test('deinflect ichidan', () {
    expect(_words('食べなかった'), contains('食べる'));
    expect(_words('食べます'), contains('食べる'));
    expect(_words('見て'), contains('見る'));
  });

  test('deinflect godan', () {
    expect(_words('書きました'), contains('書く'));
    expect(_words('買わない'), contains('買う'));
    expect(_words('泳いだ'), contains('泳ぐ'));
    expect(_words('話した'), contains('話す'));
    expect(_words('死んで'), contains('死ぬ'));
    expect(_words('呼ばれる'), contains('呼ぶ'));
    expect(_words('読ませる'), contains('読む'));
  });

  test('deinflect adjectives', () {
    expect(_words('高かった'), contains('高い'));
    expect(_words('高くない'), contains('高い'));
  });

  test('deinflect suru/kuru', () {
    expect(_words('勉強します'), contains('勉強する'));
    expect(_words('こなかった'), contains('くる'));
  });

  test('original is first with empty trace', () {
    final result = deinflect('猫');
    expect(result.first.word, '猫');
    expect(result.first.trace, isEmpty);
  });

  test('common forms', () {
    const cases = {
      '買って': '買う',
      '待って': '待つ',
      '取って': '取る',
      '書いて': '書く',
      '泳いで': '泳ぐ',
      '話して': '話す',
      '死んで': '死ぬ',
      '読んだ': '読む',
      '書きません': '書く',
      '書きませんでした': '書く',
      '食べさせる': '食べる',
      '食べさせられる': '食べる',
      '書かせる': '書く',
      '書かせられる': '書く',
      '話させる': '話す',
      '行かせる': '行く',
      '書ける': '書く',
      '食べれる': '食べる',
      '静かだった': '静か',
      '学生です': '学生',
      '猫じゃない': '猫',
      'よかった': 'いい',
      '高そう': '高い',
      '書きたい': '書く',
      '行っている': '行く',
    };
    for (final entry in cases.entries) {
      final words = _words(entry.key);
      expect(words, contains(entry.value), reason: '${entry.key} -> $words');
    }
  });

  test('false-positive ordering', () {
    expect(deinflect('行った')[1].word, '行く');
    expect(deinflect('した')[1].word, 'する');
    expect(deinflect('静かだった')[1].word, '静か');
    expect(deinflect('よかった')[1].word, 'いい');
  });

  test('batch parser', () {
    expect(parseBatch('猫 犬 鳥').words, ['猫', '犬', '鳥']);
    expect(parseBatch('猫　犬').words, ['猫', '犬']);
    expect(parseBatch(' 猫\t犬\r\n鳥 ').words, ['猫', '犬', '鳥']);
    expect(parseBatch('   ').words, isEmpty);
    expect(parseBatch('猫 猫 犬 猫').words, ['猫', '犬', '猫']);
    expect(parseBatch('猫 猫 犬').segments, 3);
    final quoted = parseBatch('"New York" 猫');
    expect(quoted.words, ['New York', '猫']);
    expect(quoted.quoted, [true, false]);
    expect(parseBatch('“New York” 猫').words, ['New York', '猫']);
    expect(parseBatch(' "New York" ').singleQuoted, isTrue);
    expect(parseBatch('“New York”').singleQuoted, isTrue);
    expect(parseBatch('"猫" "猫"').singleQuoted, isFalse);
    expect(parseBatch("don't stop").words, ["don't", 'stop']);
    expect(parseBatch('"New York 猫').words, ['New York 猫']);
    final eleven = List.generate(11, (i) => 'w$i').join(' ');
    expect(parseBatch(eleven).overLimit, isTrue);
    expect(parseBatch(eleven).words.length, 11);
    expect(parseBatch('w0 w0 w1 w2').overLimit, isFalse);
    expect(kBatchMaxWords, 10);
  });

  test('trim candidates', () {
    expect(trimCandidates('猫が好き', ['猫', 'が', '好き']), ['猫が好き', '猫が', '猫']);
    expect(trimCandidates('猫。', ['猫', '。']), ['猫。', '猫']);
    expect(trimCandidates('', []), isEmpty);
    expect(isPunctuationOnly('。、「」'), isTrue);
    expect(isPunctuationOnly('猫'), isFalse);
    expect(isPunctuationOnly('猫。'), isFalse);
  });
}

Set<String> _words(String input) =>
    deinflect(input).map((candidate) => candidate.word).toSet();

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/japanese/normalize.dart';
import 'package:touitsu/core/models/dictionary.dart';
import 'package:touitsu/core/recommend/recommend_service.dart';

/// One relation row for a synthetic `recommend.db`.
class _RelSpec {
  _RelSpec(
    this.word, {
    this.kind = 'compound',
    this.weight = 0.5,
    this.reading,
  });

  final String word;
  final String kind;
  final double weight;
  final String? reading;
}

/// One seed row plus its relations for a synthetic `recommend.db`.
class _SeedSpec {
  _SeedSpec(
    this.word,
    this.tag, {
    required this.relations,
    this.coverage = 0,
    this.reading,
  });

  final String word;
  final String tag;
  final List<_RelSpec> relations;
  final int coverage;
  final String? reading;
}

/// Six equal-weight relations, four compound + two thesaurus. Equal weights
/// make the per-day/per-rotation rank tie-breaker observable.
List<_RelSpec> _sixRelations(String prefix) {
  const tails = <String>['亜', '唖', '娃', '阿', '哀', '愛'];
  return <_RelSpec>[
    for (var i = 0; i < tails.length; i++)
      _RelSpec(
        '$prefix${tails[i]}',
        kind: i < 4 ? 'compound' : 'thesaurus',
        weight: 0.5,
        reading: '${prefix}reading$i',
      ),
  ];
}

List<_SeedSpec> _fourTypeSeeds() => <_SeedSpec>[
  _SeedSpec(
    '猫',
    'ja_ja',
    coverage: 5,
    reading: 'ねこ',
    relations: _sixRelations('猫'),
  ),
  _SeedSpec(
    '犬',
    'ja_zh',
    coverage: 4,
    reading: 'いぬ',
    relations: _sixRelations('犬'),
  ),
  _SeedSpec(
    '鳥',
    'thesaurus',
    coverage: 3,
    reading: 'とり',
    relations: _sixRelations('鳥'),
  ),
  _SeedSpec(
    '魚',
    'dual',
    coverage: 2,
    reading: 'さかな',
    relations: _sixRelations('魚'),
  ),
];

/// Creates a schema-compatible pool DB and returns its path.
String _writePool(
  Directory dataDir,
  List<_SeedSpec> seeds, {
  String signature = 'sig-1',
}) {
  dataDir.createSync(recursive: true);
  final path = '${dataDir.path}${Platform.pathSeparator}recommend.db';
  final db = sqlite3.open(path);
  var totalRelations = 0;
  try {
    db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
    db.execute(
      'CREATE TABLE seeds('
      'id INTEGER PRIMARY KEY, word TEXT, word_norm TEXT UNIQUE, '
      'dict_id TEXT, tag TEXT, grp TEXT, coverage INTEGER, reading TEXT, '
      'fanout INTEGER, relation_count INTEGER)',
    );
    db.execute(
      'CREATE TABLE relations('
      'src_norm TEXT, word TEXT, word_norm TEXT, kind TEXT, weight REAL, '
      'coverage INTEGER, reading TEXT, dict_id TEXT, key TEXT, '
      'PRIMARY KEY(src_norm, word_norm, kind))',
    );
    final insertSeed = db.prepare(
      'INSERT INTO seeds VALUES (?,?,?,?,?,?,?,?,?,?)',
    );
    final insertRelation = db.prepare(
      'INSERT INTO relations VALUES (?,?,?,?,?,?,?,?,?)',
    );
    try {
      for (var i = 0; i < seeds.length; i++) {
        final seed = seeds[i];
        final seedNorm = normKey(seed.word);
        insertSeed.execute(<Object?>[
          i + 1,
          seed.word,
          seedNorm,
          'seed-dict',
          seed.tag,
          'unit',
          seed.coverage,
          seed.reading,
          seed.relations.length,
          seed.relations.length,
        ]);
        for (final relation in seed.relations) {
          insertRelation.execute(<Object?>[
            seedNorm,
            relation.word,
            normKey(relation.word),
            relation.kind,
            relation.weight,
            2,
            relation.reading,
            'rel-dict',
            relation.word,
          ]);
          totalRelations++;
        }
      }
    } finally {
      insertSeed.close();
      insertRelation.close();
    }
    final meta = <String, String>{
      'built_at': '2026-01-02T03:04:05',
      'signature': signature,
      'pool_version': 'pv-test',
      'seeds': '${seeds.length}',
      'relations': '$totalRelations',
    };
    final insertMeta = db.prepare('INSERT INTO meta VALUES(?,?)');
    try {
      for (final entry in meta.entries) {
        insertMeta.execute(<Object?>[entry.key, entry.value]);
      }
    } finally {
      insertMeta.close();
    }
  } finally {
    db.close();
  }
  return path;
}

List<Map<String, Object?>> _clusters(Map<String, Object?> today) =>
    (today['clusters'] as List).cast<Map<String, Object?>>();

List<Map<String, Object?>> _rows(Map<String, Object?> result) =>
    (result['rows'] as List).cast<Map<String, Object?>>();

void main() {
  late Directory temp;
  late RecommendService service;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('touitsu_recommend_');
    service = RecommendService(
      dataDir: temp.path,
      indexDir: '${temp.path}${Platform.pathSeparator}index',
    );
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  group('selectToday', () {
    test('is deterministic and returns familiar + new 2x5 clusters', () {
      _writePool(temp, _fourTypeSeeds());

      final first = service.selectToday(day: '2026-03-04', rotation: 7);
      final second = service.selectToday(day: '2026-03-04', rotation: 7);

      expect(first['ready'], isTrue);
      expect(first['day'], '2026-03-04');
      expect(first['rotation'], 7);
      expect(first['built_at'], '2026-01-02T03:04:05');
      expect(first['pool_version'], 'pv-test');
      expect(jsonEncode(first['clusters']), jsonEncode(second['clusters']));

      final clusters = _clusters(first);
      expect(clusters, hasLength(2));
      expect(clusters[0]['kind'], 'familiar');
      expect(clusters[1]['kind'], 'new');
      for (final cluster in clusters) {
        final words = (cluster['words'] as List).cast<Map<String, Object?>>();
        expect(words, hasLength(5));
        final seed = cluster['seed'] as Map<String, Object?>;
        expect(
          seed.keys,
          containsAll(<String>[
            'word',
            'word_norm',
            'tag',
            'grp',
            'coverage',
            'reading',
          ]),
        );
        for (final word in words) {
          expect(
            word.keys,
            containsAll(<String>[
              'word',
              'key',
              'word_norm',
              'kind',
              'reading',
              'coverage',
              'dict_id',
              'source',
            ]),
          );
          expect(word['source'], 'dictionary');
        }
      }
    });

    test('rotation changes the cards', () {
      _writePool(temp, _fourTypeSeeds());

      final base = service.selectToday(day: '2026-03-04', rotation: 0);
      final rotated = service.selectToday(day: '2026-03-04', rotation: 1);

      expect(base['ready'], isTrue);
      expect(rotated['ready'], isTrue);
      expect(
        jsonEncode(rotated['clusters']),
        isNot(jsonEncode(base['clusters'])),
      );
    });

    test('familiar words pick the leading seed', () {
      _writePool(temp, _fourTypeSeeds());

      final result = service.selectToday(
        day: '2026-03-04',
        rotation: 3,
        familiar: '存在しない, 犬',
      );

      expect(result['ready'], isTrue);
      final clusters = _clusters(result);
      final seed = clusters.first['seed'] as Map<String, Object?>;
      expect(seed['word'], '犬');
    });

    test('an invalid day falls back to today and is clamped', () {
      _writePool(temp, _fourTypeSeeds());

      final result = service.selectToday(day: 'not-a-day', rotation: -3);

      expect(result['ready'], isTrue);
      expect(result['rotation'], 0);
      expect(
        RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(result['day'] as String),
        isTrue,
      );
    });

    test('degrades when no seed has five relations', () {
      _writePool(temp, <_SeedSpec>[
        _SeedSpec(
          '猫',
          'ja_ja',
          relations: <_RelSpec>[_RelSpec('猫背'), _RelSpec('猫耳'), _RelSpec('猫舌')],
        ),
      ]);

      final result = service.selectToday(day: '2026-03-04');

      expect(result['ready'], isFalse);
      expect(result['clusters'], isEmpty);
      expect(result['error'], isNotNull);
    });
  });

  group('explore', () {
    test('pages by seed rows and reports global type counts', () {
      _writePool(temp, _fourTypeSeeds());

      final pageOne = service.explore(limit: 2);
      expect(pageOne['ready'], isTrue);
      expect(pageOne['total'], 4);
      expect(pageOne['offset'], 0);
      expect(pageOne['limit'], 2);
      final rowsOne = _rows(pageOne);
      expect(rowsOne, hasLength(2));
      final types = pageOne['types'] as Map<String, Object?>;
      expect(types['dual'], 1);
      expect(types['ja_zh'], 1);
      expect(types['ja_ja'], 1);
      expect(types['thesaurus'], 1);

      final pageTwo = service.explore(offset: 2, limit: 2);
      final rowsTwo = _rows(pageTwo);
      expect(pageTwo['total'], 4);
      expect(rowsTwo, hasLength(2));
      final wordsOne = <String>{
        for (final row in rowsOne)
          (row['seed'] as Map<String, Object?>)['word'] as String,
      };
      final wordsTwo = <String>{
        for (final row in rowsTwo)
          (row['seed'] as Map<String, Object?>)['word'] as String,
      };
      expect(wordsOne.intersection(wordsTwo), isEmpty);
    });

    test('filters by source type while keeping type counts', () {
      _writePool(temp, _fourTypeSeeds());

      final filtered = service.explore(sourceType: 'thesaurus');
      expect(filtered['ready'], isTrue);
      expect(filtered['total'], 1);
      final rows = _rows(filtered);
      final seed = rows.first['seed'] as Map<String, Object?>;
      expect(seed['tag'], 'thesaurus');
      expect(seed['word'], '鳥');
      expect((filtered['types'] as Map<String, Object?>)['ja_ja'], 1);

      final empty = service.explore(sourceType: 'missing-type');
      expect(empty['total'], 0);
      expect(empty['rows'], isEmpty);
      // Type counts are collected before the filter, like the desktop code.
      expect((empty['types'] as Map<String, Object?>)['dual'], 1);
    });

    test('kana queries use words/readings; kanji queries use substrings', () {
      _writePool(temp, <_SeedSpec>[
        _SeedSpec(
          '切ない',
          'ja_ja',
          reading: 'せつない',
          coverage: 5,
          relations: <_RelSpec>[
            _RelSpec('儚い', kind: 'thesaurus', reading: 'はかない'),
            _RelSpec('恋しい', kind: 'thesaurus', reading: 'こいしい'),
            _RelSpec('悲しい', kind: 'compound', reading: 'かなしい'),
            _RelSpec('切実', kind: 'compound', reading: 'せつじつ'),
          ],
        ),
        _SeedSpec(
          '金が唸る',
          'ja_ja',
          reading: 'かねがうなる',
          coverage: 2,
          relations: <_RelSpec>[
            _RelSpec('成る', kind: 'thesaurus', reading: 'なる'),
            _RelSpec('大暑来る', kind: 'thesaurus', reading: 'たいしょくる'),
          ],
        ),
      ]);

      // A kana reading exact-matches the seed and shows its whole group.
      final readingHit = service.explore(query: 'せつない');
      expect(readingHit['total'], 1);
      final readingRows = _rows(readingHit);
      final readingSeed = readingRows.first['seed'] as Map<String, Object?>;
      expect(readingSeed['word'], '切ない');
      expect((readingRows.first['words'] as List), hasLength(4));

      // Three or more kana enable reading-prefix matching.
      final prefixHit = service.explore(query: 'せつな');
      expect(prefixHit['total'], 1);
      final prefixSeed =
          (_rows(prefixHit).first['seed'] as Map<String, Object?>)['word'];
      expect(prefixSeed, '切ない');

      // Two kana are an exact word/reading lookup, not a substring probe:
      // 成る is reached through its reading, 金が唸る itself is not.
      final shortKana = service.explore(query: 'なる');
      expect(shortKana['total'], 1);
      final shortRows = _rows(shortKana);
      final shortSeed = shortRows.first['seed'] as Map<String, Object?>;
      expect(shortSeed['word'], '金が唸る');
      final shortWords = (shortRows.first['words'] as List)
          .cast<Map<String, Object?>>();
      expect(shortWords, hasLength(1));
      expect(shortWords.first['word_norm'], '成る');

      // Kanji queries keep substring matching so 来 finds 大暑来る.
      final kanjiHit = service.explore(query: '来');
      expect(kanjiHit['total'], 1);
      final kanjiRows = _rows(kanjiHit);
      final kanjiWords = (kanjiRows.first['words'] as List)
          .cast<Map<String, Object?>>();
      expect(kanjiWords, hasLength(1));
      expect(kanjiWords.first['word_norm'], '大暑来る');
    });

    test('a query outside the pool yields no rows (live is separate)', () {
      _writePool(temp, _fourTypeSeeds());

      final result = service.explore(query: '全く存在しない語');

      expect(result['ready'], isTrue);
      expect(result['total'], 0);
      expect(result['rows'], isEmpty);
    });
  });

  group('status and signature', () {
    test('reports ready/built/stale from meta', () {
      _writePool(temp, _fourTypeSeeds(), signature: 'sig-1');

      final status = service.poolStatus();
      expect(status['ready'], isTrue);
      expect(status['built'], isTrue);
      expect(status['stale'], isFalse);
      expect(status['seeds'], 4);
      expect(status['relations'], 24);
      expect(status['built_at'], '2026-01-02T03:04:05');
      expect(status['pool_version'], 'pv-test');

      expect(service.poolStatus(signature: 'sig-1')['stale'], isFalse);
      expect(service.poolStatus(signature: 'sig-2')['stale'], isTrue);
      // An empty signature means "do not check", like the Python bool().
      expect(service.poolStatus(signature: '')['stale'], isFalse);
    });

    test('missing and unreadable pools are reported, not thrown', () async {
      final missing = service.poolStatus();
      expect(missing['ready'], isFalse);
      expect(missing['built'], isFalse);
      expect(missing['stale'], isFalse);
      expect(missing['seeds'], 0);

      await File(service.databasePath).writeAsString('not a database');
      final corrupt = service.poolStatus();
      expect(corrupt['ready'], isFalse);
      expect(corrupt['built'], isFalse);
      // Like Python, a readable file with an unreadable meta table is not
      // stale by itself; a supplied signature makes it stale.
      expect(service.poolStatus(signature: 'sig-1')['stale'], isTrue);
    });

    test('dictSignature tracks source and index file changes', () async {
      final sep = Platform.pathSeparator;
      final mdx = File('${temp.path}${sep}sample.mdx');
      await mdx.writeAsString('mdx');
      final indexDir = '${temp.path}${sep}index';
      await Directory(indexDir).create(recursive: true);
      final dictionary = Dictionary(
        id: 'dict-1',
        name: 'Sample',
        dir: temp.path,
        mdxPath: mdx.path,
        mddPaths: const <String>[],
        cssPaths: const <String>[],
        tags: const <String>['ja_ja', 'thesaurus'],
        groups: const <String>['unit'],
        enabled: true,
        userModified: false,
        priority: 0,
        allowScripts: null,
        available: true,
      );
      final signatureService = RecommendService(
        dataDir: temp.path,
        indexDir: indexDir,
      );

      final first = signatureService.dictSignature(<Dictionary>[dictionary]);
      final second = signatureService.dictSignature(<Dictionary>[dictionary]);
      expect(second, first);

      // A new key index changes the fingerprint.
      await File(keyIndexPath(indexDir, mdx.path)).writeAsString('index');
      final withIndex = signatureService.dictSignature(<Dictionary>[
        dictionary,
      ]);
      expect(withIndex, isNot(first));

      // An MDX mtime change changes it again.
      await mdx.setLastModified(DateTime(2020, 1, 1));
      final withNewMtime = signatureService.dictSignature(<Dictionary>[
        dictionary,
      ]);
      expect(withNewMtime, isNot(withIndex));

      // Disabled dictionaries are excluded from the fingerprint.
      final disabled = signatureService.dictSignature(<Dictionary>[
        dictionary.copyWith(enabled: false),
      ]);
      expect(disabled, isNot(first));
    });
  });

  group('public helper behaviours', () {
    test('targetsFromHtml mirrors the desktop entry link extraction', () {
      const html =
          '<a href="entry://%E7%8C%AB#top">猫</a>'
          "<A HREF='entry://犬'>犬</A>"
          '<a href="entry://猫">duplicate</a>'
          '<a href="entry://鳥#section">鳥</a>';

      expect(RecommendService.targetsFromHtml(html, '猫'), <String>['犬', '鳥']);
      // The seed is compared after normalization.
      expect(
        RecommendService.targetsFromHtml(
          '<a href="entry://ゼロ">zero</a>',
          normKey('ゼロ'),
        ),
        isEmpty,
      );
    });

    test('isUsableWord enforces length and character rules', () {
      expect(RecommendService.isUsableWord('猫'), isFalse);
      expect(RecommendService.isUsableWord('猫犬'), isTrue);
      expect(RecommendService.isUsableWord('カタカナ'), isTrue);
      expect(RecommendService.isUsableWord('あいうえおかきくけこ'), isFalse);
      expect(RecommendService.isUsableWord('猫 犬'), isFalse);
      expect(RecommendService.isUsableWord('猫/犬'), isFalse);
      expect(RecommendService.isUsableWord('猫#犬'), isFalse);
      expect(RecommendService.isUsableWord('猫<犬'), isFalse);
      expect(RecommendService.isUsableWord('123'), isFalse);
      expect(RecommendService.isUsableWord('abc'), isFalse);
      expect(RecommendService.isUsableWord(' 猫犬 '), isTrue);
    });

    test('relationWeight rewards coverage and penalizes fanout/length', () {
      final base = RecommendService.relationWeight(0, 0, '猫犬');
      expect(base, closeTo(1.0, 1e-12));

      final fanout = RecommendService.relationWeight(9, 0, '猫犬');
      expect(fanout, lessThan(base));

      final coverage = RecommendService.relationWeight(0, 20, '猫犬');
      // min(coverage, 8) * 0.08 == 0.64.
      expect(coverage, closeTo(1.64, 1e-9));

      final longer = RecommendService.relationWeight(0, 0, '猫犬鳥');
      expect(longer, closeTo(1 / 1.12, 1e-6));
    });
  });

  group('build and live entry points', () {
    test(
      'buildPool rejects a catalogue without thesaurus dictionaries',
      () async {
        await expectLater(
          service.buildPool(dictionaries: const <Dictionary>[]),
          throwsStateError,
        );
      },
    );

    test('liveExplore returns an empty result without dictionaries', () async {
      final result = await service.liveExplore(query: '猫');

      expect(result['query'], '猫');
      expect(result['rows'], isEmpty);
      expect(result['live'], isFalse);
    });
  });
}

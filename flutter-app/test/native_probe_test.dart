import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mecab/mecab.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('sqlite3 native asset has FTS5 trigram', () {
    final db = sqlite3.openInMemory();
    try {
      final version = db.select('SELECT sqlite_version() AS v').first['v'];
      expect(version, isA<String>());
      db.execute(
        "CREATE VIRTUAL TABLE docs USING fts5(body, tokenize='trigram')",
      );
      db.execute("INSERT INTO docs(body) VALUES ('日本語の辞書です')");
      // Trigram FTS needs 3+ characters; short queries use the LIKE fallback.
      final rows = db.select(
        "SELECT body FROM docs WHERE docs MATCH '\"日本語\"'",
      );
      expect(rows, hasLength(1));
    } finally {
      db.close();
    }
  });

  test('mecab native asset tokenizes UniDic', () {
    if (!Platform.isAndroid) {
      markTestSkipped('MeCab native asset is Android-only in this build');
      return;
    }
    final env = Platform.environment['TOUITSU_UNIDIC'];
    final candidates = <String>[
      if (env != null && env.isNotEmpty) env,
      'E:/MyStorage/JapaneseDicts/unidic-cwj-202512',
    ];
    final dir = candidates.where(
      (p) => File('$p${Platform.pathSeparator}sys.dic').existsSync(),
    );
    if (dir.isEmpty) {
      markTestSkipped('UniDic not available; set TOUITSU_UNIDIC');
      return;
    }
    final mecab = Mecab.init(dir.first);
    try {
      final raw = mecab.rawParse('食べさせられた');
      final lines = raw.trim().split('\n').where((l) => l != 'EOS' && l.isNotEmpty);
      expect(lines, isNotEmpty);
      final surfaces = lines.map((l) => l.split('\t').first).toList();
      expect(surfaces, ['食べ', 'させ', 'られ', 'た']);
      final firstFeatures = lines.first.split('\t').last;
      expect(firstFeatures, contains('食べる'));
      // Quoted comma inside aType must survive in the raw feature string.
      final quoted = mecab.rawParse('取り扱う');
      expect(quoted, contains('"0,5"'));
    } finally {
      mecab.dispose();
    }
  });
}

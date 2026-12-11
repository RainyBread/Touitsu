import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mecab/mecab.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

void main() => runApp(const ProbeApp());

class ProbeApp extends StatelessWidget {
  const ProbeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Touitsu native probe',
      home: const ProbePage(),
    );
  }
}

class ProbePage extends StatefulWidget {
  const ProbePage({super.key});

  @override
  State<ProbePage> createState() => _ProbePageState();
}

class _ProbePageState extends State<ProbePage> {
  String _output = '尚未运行';
  bool _running = false;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _output = '运行中…';
    });
    final buffer = StringBuffer();
    try {
      final db = sqlite3.openInMemory();
      final version = db.select('SELECT sqlite_version() AS v').first['v'];
      db.execute(
        "CREATE VIRTUAL TABLE docs USING fts5(body, tokenize='trigram')",
      );
      db.execute("INSERT INTO docs(body) VALUES ('日本語の辞書です')");
      final hits = db.select(
        "SELECT body FROM docs WHERE docs MATCH '\"日本語\"'",
      );
      db.close();
      buffer.writeln('SQLite: $version');
      buffer.writeln('FTS5 trigram hits: ${hits.length}');

      final candidates = <String>[];
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        // Create the directory as the app UID; an adb-created sibling is
        // shell-owned and Android's scoped storage refuses to traverse it.
        await Directory('${ext.path}/unidic').create(recursive: true);
        candidates.add('${ext.path}/unidic');
      }
      candidates.add('/sdcard/Download/unidic-cwj-202512');
      String? unidic;
      for (final candidate in candidates) {
        if (File('$candidate/sys.dic').existsSync()) {
          unidic = candidate;
          break;
        }
      }
      buffer.writeln('UniDic candidates: ${candidates.join(', ')}');
      if (unidic == null) {
        buffer.writeln('未找到 UniDic（adb push 到 app 外部目录后重试）');
      } else {
        buffer.writeln('UniDic: $unidic');
        final tagger = Mecab.init(unidic);
        try {
          buffer.writeln('MeCab version: ${Mecab.version()}');
          final raw = tagger.rawParse('食べさせられた');
          buffer.writeln('--- raw ---');
          buffer.writeln(raw);
          final quoted = tagger.rawParse('取り扱う');
          buffer.writeln('--- quoted aType ---');
          buffer.writeln(quoted);
        } finally {
          tagger.dispose();
        }
      }
    } catch (error, stack) {
      buffer.writeln('ERROR: $error');
      buffer.writeln(stack);
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _output = buffer.toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Touitsu native probe')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton(
              onPressed: _running ? null : _run,
              child: Text(_running ? '运行中…' : '运行探测'),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: SingleChildScrollView(
                child: SelectableText(
                  _output,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

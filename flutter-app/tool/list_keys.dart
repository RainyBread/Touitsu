import 'dart:io';

import 'package:touitsu/core/mdict/mdict_reader.dart';

Future<void> main(List<String> args) async {
  final paths = args.isEmpty
      ? [
          'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx',
          'E:/MyStorage/JapaneseDicts/mdicts/日本語NET　JLPT文法解説まとめ/日本語NET　JLPT文法解説まとめ.mdx',
        ]
      : args;
  for (final path in paths) {
    if (!File(path).existsSync()) {
      stdout.writeln('missing: $path');
      continue;
    }
    final reader = MdictReader(path);
    await reader.open();
    try {
      final keys = reader.keySpans;
      stdout.writeln('=== ${File(path).parent.path.split(Platform.pathSeparator).last} (${keys.length}) ===');
      final samples = <String>[
        for (final span in keys.take(30)) span.key,
      ];
      stdout.writeln(samples.join(' / '));
      final filtered = [
        for (final span in keys)
          if (span.key.contains('取') || span.key.contains('打') || span.key.contains('話') || span.key.contains('ない'))
            span.key,
      ].take(30);
      stdout.writeln('matches: ${filtered.join(' / ')}');
      if (keys.isNotEmpty) {
        final first = keys.first;
        final html = reader.getHtml(first.key);
        stdout.writeln('first html: ${html.isEmpty ? '' : html.first.substring(0, html.first.length.clamp(0, 200))}');
      }
    } finally {
      await reader.close();
    }
  }
}

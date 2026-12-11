import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:touitsu/core/content/bridge_script.dart';
import 'package:touitsu/core/content/content_server.dart';
import 'package:touitsu/core/content/css_rewriter.dart';
import 'package:touitsu/core/content/html_rewriter.dart';
import 'package:touitsu/core/content/sanitizer.dart';
import 'package:touitsu/core/index/key_index.dart';
import 'package:touitsu/core/models/dictionary.dart';

const _vv =
    'E:/MyStorage/JapaneseDicts/mdicts/Japanese 複合動詞レキシコン〔NINJAL〕/vvlexicon.mdx';

void main() {
  test('strict sanitizer removes active content and keeps styles', () {
    final html = '''
<html><head><title>x</title><meta http-equiv="refresh" content="0">
<style>body{color:red}</style><script>alert(1)</script></head>
<body onload="evil()"><p onclick="x()">猫</p>
<a href="javascript:alert(1)">x</a><iframe src="https://e"></iframe>
<object data="x"></object><embed src="x"></body></html>''';
    final out = sanitizeStrict(html);
    expect(out, isNot(contains('<script')));
    expect(out, isNot(contains('onload')));
    expect(out, isNot(contains('onclick')));
    expect(out, isNot(contains('javascript:')));
    expect(out, isNot(contains('<iframe')));
    expect(out, isNot(contains('<object')));
    expect(out, isNot(contains('<embed')));
    expect(out, contains('<style>body{color:red}</style>'));
    expect(out, contains('猫'));
  });

  test('unclosed script/style tails are cut', () {
    expect(sanitizeStrict('<p>a</p><script>bad'), '<p>a</p>');
    expect(sanitizeStrict('<p>a</p><style>.x{'), '<p>a</p>');
  });

  test('compat mode keeps scripts', () {
    expect(sanitizeCompat('<script>x()</script>猫'), contains('<script>'));
  });

  test('rewrites entry, sound, images, css and injects stylesheet', () {
    String resource(String name) => '/r?name=$name';
    final html =
        '<link rel="stylesheet" href="style.css">'
        '<a href="entry://猫">猫</a>'
        '<a href="sound://audio/猫.mp3">play</a>'
        '<img src="img/a.png"><img src="https://x/y.png">'
        '<audio src="a.mp3"></audio>'
        '<div style="background:url(bg.png)"></div>'
        '<style>@font-face{src:url(font.woff2)}</style>';
    final out = rewriteHtml(
      html,
      dictId: 'd',
      cssNames: const [],
      resourceUrl: resource,
    );
    expect(out, contains('href="#" data-entry="猫"'));
    expect(out, contains('/r?name=audio/猫.mp3'));
    expect(out, contains('/r?name=img/a.png'));
    expect(out, contains('https://x/y.png'));
    expect(out, contains('/r?name=a.mp3'));
    expect(out, contains('/r?name=bg.png'));
    expect(out, contains('/r?name=font.woff2'));
    expect(out, contains('href="/r?name=style.css"'));
  });

  test('injects sibling css when the entry has no stylesheet', () {
    final out = rewriteHtml(
      '<p>猫</p>',
      dictId: 'd',
      cssNames: const ['/dicts/a/style.css', 'other.css'],
      resourceUrl: (name) => '/r?name=$name',
    );
    expect(out, contains('href="/r?name=style.css"'));
    expect(out, contains('href="/r?name=other.css"'));
  });

  test('css rewriter skips external refs and rewrites relative ones', () {
    final css =
        'a{background:url(../img/a.png)}'
        'b{background:url(https://x/y.png)}'
        '@import "sub.css";';
    final out = rewriteCssUrls(css, (name) => '/r?name=$name');
    // The desktop preserves the relative prefix; the resource resolver later
    // rejects `..` segments, so this cannot traverse outside the dictionary.
    expect(out, contains('url(/r?name=../img/a.png)'));
    expect(out, contains('https://x/y.png'));
    expect(out, contains('@import url(/r?name=sub.css)'));
  });

  test('CSP strict uses a nonce and forbids connect/objects', () {
    final csp = buildCsp(
      origin: 'http://127.0.0.1:1',
      strict: true,
      allowExternal: false,
      nonce: 'abc',
    );
    expect(csp, contains("script-src 'nonce-abc'"));
    expect(csp, contains("connect-src 'none'"));
    expect(csp, contains("default-src 'none'"));
    expect(csp, contains("object-src 'none'"));
  });

  test('loopback server enforces token and serves entries/resources', () async {
    if (!File(_vv).existsSync()) {
      markTestSkipped('real asset not available');
      return;
    }
    final temp = await Directory.systemTemp.createTemp('touitsu_content_');
    final db = keyIndexPath(temp.path, _vv);
    await buildKeyIndex(mdxPath: _vv, dbPath: db);
    final index = KeyIndexReader.open(db);
    final sample = index.prefixKeys('', limit: 1).first;
    index.close();
    final dictionary = Dictionary(
      id: dictIdFor(_vv),
      name: 'vvlexicon',
      dir: File(_vv).parent.path,
      mdxPath: _vv,
      mddPaths: const [],
      cssPaths: const [],
      tags: const ['grammar'],
      groups: const ['mdicts'],
      enabled: true,
      userModified: false,
      priority: 0,
      allowScripts: null,
      available: true,
    );
    final server = ContentServer(
      indexDir: temp.path,
      dictionariesProvider: () => [dictionary],
      allowScriptsFor: (_) => false,
      allowExternalResources: () => false,
    );
    await server.start();
    final client = HttpClient();
    try {
      final entryUrl = server.entryUrl(dictionary.id, sample);
      expect(entryUrl.queryParameters['host'], 'flutter');
      final good = await client.getUrl(entryUrl);
      final response = await good.close();
      expect(response.statusCode, 200);
      final body = await response.transform(utf8.decoder).join();
      expect(body, contains('TouitsuBridge'));

      final wrong = await client.getUrl(
        Uri.parse('${server.baseUri}e?t=wrong&d=${dictionary.id}&k=x'),
      );
      final wrongResponse = await wrong.close();
      expect(wrongResponse.statusCode, 403);
      await wrongResponse.drain<void>();

      final missing = await client.getUrl(server.entryUrl('nope', 'x'));
      final missingResponse = await missing.close();
      expect(missingResponse.statusCode, 404);
      await missingResponse.drain<void>();
    } finally {
      client.close(force: true);
      await server.stop();
      await temp.delete(recursive: true);
    }
  });
}

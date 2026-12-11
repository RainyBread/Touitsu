import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../mdict/mdict_reader.dart';
import '../models/dictionary.dart';
import '../search/lookup_service.dart';
import 'bridge_script.dart';
import 'css_rewriter.dart';
import 'html_rewriter.dart';

/// Read-only loopback HTTP server for MDX entry HTML and MDD resources.
///
/// Bound to 127.0.0.1 with a per-launch random token, it exists only so the
/// WebView can render dictionary-relative CSS/images/audio with the same
/// fidelity as the desktop iframe sandbox. There are no write endpoints and
/// no LAN listener.
class ContentServer {
  ContentServer({
    required this.indexDir,
    required this.dictionariesProvider,
    required this.allowScriptsFor,
    required this.allowExternalResources,
  });

  final String indexDir;
  final List<Dictionary> Function() dictionariesProvider;
  final bool Function(Dictionary) allowScriptsFor;
  final bool Function() allowExternalResources;

  HttpServer? _server;
  String _token = '';
  Uri? _base;
  LookupService? _lookup;
  final Map<String, MdictReader> _mddReaders = {};

  static const Set<String> _blockedExtensions = {
    '.mdx',
    '.mdd',
    '.db',
    '.json',
    '.html',
    '.htm',
    '.xhtml',
    '.xml',
    '.xsl',
    '.xslt',
    '.js',
    '.mjs',
    '.pdf',
  };

  static const Map<String, String> _contentTypes = {
    '.css': 'text/css; charset=utf-8',
    '.png': 'image/png',
    '.jpg': 'image/jpeg',
    '.jpeg': 'image/jpeg',
    '.gif': 'image/gif',
    '.svg': 'image/svg+xml',
    '.webp': 'image/webp',
    '.bmp': 'image/bmp',
    '.ico': 'image/x-icon',
    '.mp3': 'audio/mpeg',
    '.wav': 'audio/wav',
    '.ogg': 'audio/ogg',
    '.m4a': 'audio/mp4',
    '.spx': 'audio/ogg',
    '.aac': 'audio/aac',
    '.opus': 'audio/ogg',
    '.flac': 'audio/flac',
    '.mp4': 'video/mp4',
    '.webm': 'video/webm',
    '.woff': 'font/woff',
    '.woff2': 'font/woff2',
    '.ttf': 'font/ttf',
    '.otf': 'font/otf',
    '.txt': 'text/plain; charset=utf-8',
  };

  Uri get baseUri {
    final base = _base;
    if (base == null) throw StateError('content server not started');
    return base;
  }

  Future<void> start() async {
    if (_server != null) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    _token = _randomHex(16);
    _base = Uri.parse('http://127.0.0.1:${server.port}/');
    _lookup = LookupService(indexDir: indexDir);
    server.listen(_handle, onError: (Object _, StackTrace _) {});
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    await _lookup?.dispose();
    _lookup = null;
    for (final reader in _mddReaders.values) {
      await reader.close();
    }
    _mddReaders.clear();
  }

  Uri entryUrl(String dictId, String key) {
    return Uri.parse(
      '${baseUri}e?t=$_token&d=${Uri.encodeQueryComponent(dictId)}'
      '&k=${Uri.encodeQueryComponent(key)}&host=flutter',
    );
  }

  Uri resourceUrl(String dictId, String name) {
    return Uri.parse(
      '${baseUri}r?t=$_token&d=${Uri.encodeQueryComponent(dictId)}'
      '&n=${Uri.encodeQueryComponent(name)}',
    );
  }

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.method != 'GET' && request.method != 'HEAD') {
        response.statusCode = HttpStatus.methodNotAllowed;
        await response.close();
        return;
      }
      final token = request.uri.queryParameters['t'] ?? '';
      if (!_sameToken(token)) {
        response.statusCode = HttpStatus.forbidden;
        await response.close();
        return;
      }
      switch (request.uri.path) {
        case '/e':
          await _serveEntry(request);
        case '/r':
          await _serveResource(request);
        default:
          response.statusCode = HttpStatus.notFound;
          await response.close();
      }
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _serveEntry(HttpRequest request) async {
    final response = request.response;
    final dictId = request.uri.queryParameters['d'] ?? '';
    final key = request.uri.queryParameters['k'] ?? '';
    final dictionary = _find(dictId);
    if (dictionary == null || key.isEmpty) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final payloads =
        await (_lookup?.payloadsFor(dictionary, key) ??
            Future.value(const <String>[]));
    if (payloads.isEmpty) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final nonce = _randomHex(16);
    final strict = !allowScriptsFor(dictionary);
    String resourceBuilder(String name) =>
        resourceUrl(dictionary.id, name).toString();
    final raw = payloads.join('<hr>');
    final rewritten = rewriteHtml(
      raw,
      dictId: dictionary.id,
      cssNames: [for (final css in dictionary.cssPaths) p.basename(css)],
      resourceUrl: resourceBuilder,
    );
    final document = buildFrameDocument(
      html: rewritten,
      origin: 'http://127.0.0.1:${baseUri.port}',
      nonce: nonce,
      strict: strict,
      allowExternal: allowExternalResources(),
    );
    response.headers
      ..set(HttpHeaders.contentTypeHeader, 'text/html; charset=utf-8')
      ..set(
        'Content-Security-Policy',
        buildCsp(
          origin: 'http://127.0.0.1:${baseUri.port}',
          strict: strict,
          allowExternal: allowExternalResources(),
          nonce: nonce,
        ),
      )
      ..set('Referrer-Policy', 'no-referrer')
      ..set(HttpHeaders.cacheControlHeader, 'no-store')
      ..set('X-Content-Type-Options', 'nosniff');
    if (request.method == 'HEAD') {
      response.statusCode = HttpStatus.ok;
      await response.close();
      return;
    }
    response.write(document);
    await response.close();
  }

  Future<void> _serveResource(HttpRequest request) async {
    final response = request.response;
    final dictId = request.uri.queryParameters['d'] ?? '';
    final rawName = request.uri.queryParameters['n'] ?? '';
    final dictionary = _find(dictId);
    final name = _safeResourceName(rawName);
    if (dictionary == null || name == null) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final resolved = await _resolveResource(dictionary, name);
    if (resolved == null) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    final (bytes, isCss) = resolved;
    final ext = p.extension(name).toLowerCase();
    var body = bytes;
    if (isCss) {
      final css = utf8.decode(bytes, allowMalformed: true);
      body = Uint8List.fromList(
        utf8.encode(
          rewriteCssUrls(
            css,
            (ref) => resourceUrl(dictionary.id, ref).toString(),
          ),
        ),
      );
    }
    final range = _parseRange(
      request.headers.value(HttpHeaders.rangeHeader),
      body.length,
    );
    response.headers
      ..set(
        HttpHeaders.contentTypeHeader,
        _contentTypes[ext] ?? 'application/octet-stream',
      )
      ..set(HttpHeaders.cacheControlHeader, 'public, max-age=86400')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Cross-Origin-Resource-Policy', 'same-origin')
      ..set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (ext == '.svg') {
      response.headers.set(
        'Content-Security-Policy',
        "sandbox; default-src 'none'; style-src 'unsafe-inline'",
      );
    }
    if (range != null) {
      final (start, end) = range;
      response.statusCode = HttpStatus.partialContent;
      response.headers
        ..set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${body.length}',
        )
        ..set(HttpHeaders.contentLengthHeader, '${end - start + 1}');
      if (request.method != 'HEAD') {
        response.add(Uint8List.sublistView(body, start, end + 1));
      }
    } else {
      response.statusCode = HttpStatus.ok;
      response.headers.set(HttpHeaders.contentLengthHeader, '${body.length}');
      if (request.method != 'HEAD') response.add(body);
    }
    await response.close();
  }

  Future<(Uint8List, bool)?> _resolveResource(
    Dictionary dictionary,
    String name,
  ) async {
    final lower = name.toLowerCase();
    final isCss = lower.endsWith('.css');
    if (isCss) {
      final disk = _readDiskResource(dictionary, name);
      if (disk != null) return (disk, true);
    }
    for (final mddPath in dictionary.mddPaths) {
      final reader = await _mddReader(mddPath);
      if (reader == null) continue;
      final data = reader.getResource(name);
      if (data != null) return (data, isCss);
    }
    final disk = _readDiskResource(dictionary, name);
    if (disk != null) return (disk, isCss);
    return null;
  }

  Uint8List? _readDiskResource(Dictionary dictionary, String name) {
    try {
      final base = Directory(dictionary.dir).resolveSymbolicLinksSync();
      final file = File(p.joinAll([base, ...name.split('/')]));
      if (!file.existsSync()) return null;
      final resolved = file.resolveSymbolicLinksSync();
      final prefix = base.endsWith(Platform.pathSeparator)
          ? base
          : '$base${Platform.pathSeparator}';
      if (!resolved.startsWith(prefix)) return null;
      return file.readAsBytesSync();
    } on FileSystemException {
      return null;
    } on ArgumentError {
      return null;
    }
  }

  Future<MdictReader?> _mddReader(String mddPath) async {
    final cached = _mddReaders[mddPath];
    if (cached != null) return cached;
    final reader = MdictReader(mddPath);
    try {
      await reader.open();
    } catch (_) {
      try {
        await reader.close();
      } catch (_) {}
      return null;
    }
    _mddReaders[mddPath] = reader;
    if (_mddReaders.length > 4) {
      final oldest = _mddReaders.keys.first;
      final evicted = _mddReaders.remove(oldest);
      await evicted?.close();
    }
    return reader;
  }

  Dictionary? _find(String id) {
    for (final dictionary in dictionariesProvider()) {
      if (dictionary.id == id) return dictionary;
    }
    return null;
  }

  String? _safeResourceName(String raw) {
    var name = raw.replaceAll('\\', '/');
    name = name.replaceFirst(RegExp(r'^/+'), '');
    final parts = <String>[];
    for (final part in name.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..' || part.startsWith('.')) return null;
      parts.add(part);
    }
    if (parts.isEmpty) return null;
    final safe = parts.join('/');
    final ext = p.extension(safe).toLowerCase();
    if (_blockedExtensions.contains(ext)) return null;
    return safe;
  }

  (int, int)? _parseRange(String? header, int length) {
    if (header == null || !header.startsWith('bytes=') || length <= 0) {
      return null;
    }
    final spec = header.substring(6).split(',').first.trim();
    final dash = spec.indexOf('-');
    if (dash < 0) return null;
    final startText = spec.substring(0, dash);
    final endText = spec.substring(dash + 1);
    int start;
    int end;
    try {
      if (startText.isEmpty) {
        final suffix = int.parse(endText);
        start = max(0, length - suffix);
        end = length - 1;
      } else {
        start = int.parse(startText);
        end = endText.isEmpty ? length - 1 : int.parse(endText);
      }
    } on FormatException {
      return null;
    }
    if (start < 0 || start >= length) return null;
    if (end < start) return null;
    if (end >= length) end = length - 1;
    return (start, end);
  }

  bool _sameToken(String value) {
    if (value.length != _token.length) return false;
    var diff = 0;
    for (var i = 0; i < value.length; i++) {
      diff |= value.codeUnitAt(i) ^ _token.codeUnitAt(i);
    }
    return diff == 0;
  }

  static String _randomHex(int bytes) {
    final random = Random.secure();
    final buffer = StringBuffer();
    for (var i = 0; i < bytes; i++) {
      buffer.write(random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }
}

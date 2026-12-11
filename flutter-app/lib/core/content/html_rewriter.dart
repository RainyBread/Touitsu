import 'css_rewriter.dart';
import 'sanitizer.dart';

final RegExp _soundRe = RegExp(r'''sound://([^"'\s>]+)''', caseSensitive: false);
final RegExp _entryRe = RegExp(
  r'''(href=["'])entry://([^"']+)(["'])''',
  caseSensitive: false,
);
final RegExp _imgRe = RegExp(
  r'''(<img\b[^>]*?\bsrc=["'])(?!https?:|data:|/api/)([^"']+)(["'])''',
  caseSensitive: false,
);
final RegExp _srcRe = RegExp(
  r'''(<(audio|video|source)\b[^>]*?\bsrc=(["']))'''
  r'''(?!https?:|data:|blob:|/api/)([^"']+)(\3)''',
  caseSensitive: false,
);
final RegExp _posterRe = RegExp(
  r'''\bposter=(["'])(?!https?:|data:|blob:|/api/)([^"']+)\1''',
  caseSensitive: false,
);
final RegExp _srcsetRe = RegExp(
  r'''\bsrcset=(["'])([^"']*)\1''',
  caseSensitive: false,
);
final RegExp _styleAttrRe = RegExp(
  r'''\bstyle=(["'])(.*?)\1''',
  caseSensitive: false,
  dotAll: true,
);
final RegExp _styleBlockRe = RegExp(
  r'''(<style\b[^>]*>)(.*?)(</style\s*>)''',
  caseSensitive: false,
  dotAll: true,
);
final RegExp _linkRe = RegExp(r'<link\b[^>]*>', caseSensitive: false);
final RegExp _linkHrefRe = RegExp(
  r'''\bhref\s*=\s*(["'])(.*?)\1''',
  caseSensitive: false,
);
final RegExp _stylesheetRelRe = RegExp(
  r'''\brel\s*=\s*["']?[^"'>]*stylesheet''',
  caseSensitive: false,
);

bool _isExternalUrl(String ref) {
  final lower = ref.toLowerCase();
  return lower.startsWith('http:') ||
      lower.startsWith('https:') ||
      lower.startsWith('data:') ||
      lower.startsWith('blob:') ||
      lower.startsWith('/api/');
}

/// Rewrite dictionary-relative links/assets to loopback resource URLs and
/// entry:// links to bridge-clickable anchors. Mirrors server.rewrite_html.
String rewriteHtml(
  String html, {
  required String dictId,
  required List<String> cssNames,
  required String Function(String name) resourceUrl,
}) {
  var out = html.replaceAllMapped(
    _soundRe,
    (match) => resourceUrl(resourceName(match.group(1) ?? '')),
  );
  out = out.replaceAllMapped(_entryRe, (match) {
    final raw = (match.group(2) ?? '').split('#').first;
    final word = _unescapeHtml(_decode(raw));
    return '${match.group(1)}#${match.group(3)} '
        'data-entry="${escapeAttr(word)}"';
  });
  out = out.replaceAllMapped(
    _imgRe,
    (match) =>
        '${match.group(1)}${resourceUrl(resourceName(match.group(2) ?? ''))}'
        '${match.group(3)}',
  );
  out = out.replaceAllMapped(
    _srcRe,
    (match) =>
        '${match.group(1)}${resourceUrl(resourceName(match.group(4) ?? ''))}'
        '${match.group(5)}',
  );
  out = out.replaceAllMapped(
    _posterRe,
    (match) => 'poster="${resourceUrl(resourceName(match.group(2) ?? ''))}"',
  );
  out = out.replaceAllMapped(_srcsetRe, (match) {
    final parts = <String>[];
    for (final part in (match.group(2) ?? '').split(',')) {
      final bits = part.trim().split(RegExp(r'\s+'));
      if (bits.isEmpty || bits.first.isEmpty) continue;
      var url = bits.first;
      if (!_isExternalUrl(url)) {
        url = resourceUrl(resourceName(url));
      }
      parts.add([url, ...bits.skip(1)].join(' '));
    }
    return 'srcset="${parts.join(', ')}"';
  });
  out = out.replaceAllMapped(
    _styleAttrRe,
    (match) =>
        'style="${rewriteCssUrls(match.group(2) ?? '', resourceUrl)}"',
  );
  out = out.replaceAllMapped(
    _styleBlockRe,
    (match) =>
        '${match.group(1)}${rewriteCssUrls(match.group(2) ?? '', resourceUrl)}'
        '${match.group(3)}',
  );

  var hasStylesheet = false;
  out = out.replaceAllMapped(_linkRe, (match) {
    final tag = match.group(0)!;
    if (!_stylesheetRelRe.hasMatch(tag)) return '';
    final hrefMatch = _linkHrefRe.firstMatch(tag);
    if (hrefMatch == null) return '';
    final href = _unescapeHtml(hrefMatch.group(2) ?? '');
    if (_isExternalUrl(href) || href.toLowerCase().startsWith('/api/')) {
      hasStylesheet = true;
      return tag;
    }
    hasStylesheet = true;
    return '<link rel="stylesheet" href="'
        '${resourceUrl(resourceName(href))}">';
  });

  if (!hasStylesheet && cssNames.isNotEmpty) {
    final seen = <String>{};
    final links = StringBuffer();
    for (final name in cssNames) {
      final base = _basename(name);
      if (base.isEmpty || !seen.add(base)) continue;
      links.write(
        '<link rel="stylesheet" href="${resourceUrl(base)}">',
      );
    }
    out = '${links.toString()}$out';
  }
  return out;
}

String _basename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final index = normalized.lastIndexOf('/');
  return index < 0 ? normalized : normalized.substring(index + 1);
}

String _decode(String value) {
  try {
    return Uri.decodeComponent(value);
  } on ArgumentError {
    return value;
  }
}

String _unescapeHtml(String value) {
  return value
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&#x27;', "'")
      .replaceAll('&amp;', '&');
}

/// Dictionary HTML sanitization, ported from `web/lib/frame.js`.
///
/// This is a defense-in-depth regex sanitizer on top of the WebView sandbox,
/// CSP and JS-channel design. Complete `<style>` blocks are kept because they
/// are the dictionary's actual styling; an unclosed one must not swallow the
/// rest of the entry as CSS text.
String stripDocumentWrappers(String html) {
  return html
      .replaceAll(RegExp(r'<!doctype[^>]*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'</?html\b[^>]*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'</?head\b[^>]*>', caseSensitive: false), '')
      .replaceAll(RegExp(r'</?body\b[^>]*>', caseSensitive: false), '');
}

String _stripElement(String input, String tag) {
  var out = input.replaceAll(
    RegExp('<$tag\\b[^>]*>[\\s\\S]*?</$tag\\s*>', caseSensitive: false),
    '',
  );
  out = out.replaceAll(
    RegExp('<$tag\\b[^>]*?/\\s*>', caseSensitive: false),
    '',
  );
  final open = RegExp('<$tag\\b', caseSensitive: false).firstMatch(out);
  if (open != null) out = out.substring(0, open.start);
  return out;
}

String _stripUnclosedStyleTail(String input) {
  final lower = input.toLowerCase();
  final close = lower.lastIndexOf('</style');
  final open = lower.lastIndexOf('<style');
  return open > close ? input.substring(0, open) : input;
}

/// Strict mode: strip executable/active markup while keeping normal HTML/CSS.
String sanitizeStrict(String html) {
  var out = stripDocumentWrappers(html);
  out = _stripElement(out, 'script');
  out = _stripUnclosedStyleTail(out);
  out = out.replaceAll(
    RegExp(r'<title\b[^>]*>[\s\S]*?</title\s*>', caseSensitive: false),
    '',
  );
  out = out.replaceAll(RegExp(r'<meta\b[^>]*?/?\s*>', caseSensitive: false), '');
  out = out.replaceAll(
    RegExp(r'<iframe\b[^>]*>[\s\S]*?</iframe\s*>', caseSensitive: false),
    '',
  );
  out = out.replaceAll(
    RegExp(r'<(iframe|object|embed)\b[^>]*?/?\s*>', caseSensitive: false),
    '',
  );
  out = out.replaceAll(
    RegExp(
      r'''\son[a-z0-9_-]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)''',
      caseSensitive: false,
    ),
    '',
  );
  out = out.replaceAll(
    RegExp(
      r'''(href|src|action)\s*=\s*(["'])\s*javascript:[^"']*\2''',
      caseSensitive: false,
    ),
    r'$1=$2#$2',
  );
  out = out.replaceAll(
    RegExp(r'(href|src|action)\s*=\s*javascript:[^\s>]+', caseSensitive: false),
    r'$1="#"',
  );
  return out;
}

/// Compatibility mode: dictionary scripts are kept; only wrappers are removed.
String sanitizeCompat(String html) => stripDocumentWrappers(html);

String escapeAttr(String? text) {
  return (text ?? '')
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

const String kNormalizeCss = '''
html{color-scheme:light}
img,svg,video,canvas{max-width:100%;height:auto}
audio{max-width:100%;width:280px;height:32px}
table{max-width:100%}
body{overflow-wrap:break-word}
''';

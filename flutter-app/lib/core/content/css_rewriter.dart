/// Normalize a dictionary resource reference (URL decode, file:// strip,
/// backslashes to slashes, leading slash removal). Mirrors `_resource_name`.
String resourceName(String ref) {
  var name = ref.trim();
  try {
    name = Uri.decodeComponent(name);
  } on ArgumentError {
    // Leave malformed escapes untouched; the resource lookup will 404.
  }
  final lower = name.toLowerCase();
  if (lower.startsWith('file://')) {
    name = name.substring(7);
  } else if (lower.startsWith('file:')) {
    name = name.substring(5);
  }
  return name.replaceAll('\\', '/').replaceFirst(RegExp(r'^/+'), '');
}

bool _isExternalRef(String ref) {
  final lower = ref.toLowerCase();
  return lower.startsWith('http:') ||
      lower.startsWith('https:') ||
      lower.startsWith('data:') ||
      lower.startsWith('blob:') ||
      lower.startsWith('/api/') ||
      ref.startsWith('#') ||
      ref.startsWith('//');
}

final RegExp _cssUrlRe = RegExp(
  r'''url\(\s*(['"]?)([^'")]+)\1\s*\)''',
  caseSensitive: false,
);
final RegExp _cssImportRe = RegExp(
  r'''@import\s+(['"])([^'"]+)\1''',
  caseSensitive: false,
);

/// Rewrite relative `url(...)` and `@import` references to resource URLs.
String rewriteCssUrls(
  String css,
  String Function(String name) resourceUrl,
) {
  var out = css.replaceAllMapped(_cssUrlRe, (match) {
    final ref = match.group(2) ?? '';
    if (_isExternalRef(ref)) return match.group(0)!;
    final name = resourceName(ref);
    return 'url(${resourceUrl(name)})';
  });
  out = out.replaceAllMapped(_cssImportRe, (match) {
    final ref = match.group(2) ?? '';
    if (_isExternalRef(ref)) return match.group(0)!;
    return '@import url(${resourceUrl(resourceName(ref))})';
  });
  return out;
}

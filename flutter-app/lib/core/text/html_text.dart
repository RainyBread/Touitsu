import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

const Set<String> _blockTags = {
  'address', 'article', 'aside', 'blockquote', 'dd', 'div', 'dl', 'dt',
  'fieldset', 'figcaption', 'figure', 'footer', 'form', 'h1', 'h2', 'h3',
  'h4', 'h5', 'h6', 'header', 'hr', 'li', 'main', 'nav', 'ol', 'p', 'pre',
  'section', 'table', 'tbody', 'td', 'tfoot', 'th', 'thead', 'tr', 'ul',
};

final RegExp _spaces = RegExp(r'[ \t ]+');
final RegExp _manyNewlines = RegExp(r'\n{3,}');

/// Extract readable text from dictionary HTML, preserving block boundaries.
/// Used by Peek, Anki and the content index (never rendered as HTML).
String htmlToText(String html, {int maxChars = 0}) {
  final source = html.trim();
  if (source.isEmpty) return '';
  final document = html_parser.parse(source);
  for (final element in document.querySelectorAll(
    'script, style, noscript, template',
  )) {
    element.remove();
  }
  final body = document.body ?? document.documentElement;
  if (body == null) return '';
  final buffer = StringBuffer();
  _walk(body, buffer);
  var text = buffer.toString();
  text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  text = text.replaceAll(_spaces, ' ');
  text = text
      .split('\n')
      .map((line) => line.trim())
      .join('\n');
  text = text.replaceAll(_manyNewlines, '\n\n').trim();
  if (maxChars > 0 && text.length > maxChars) {
    text = '${text.substring(0, maxChars).trimRight()}…';
  }
  return text;
}

void _walk(Node node, StringBuffer out) {
  if (node is Text) {
    out.write(node.text);
    return;
  }
  if (node is! Element) return;
  final tag = node.localName ?? '';
  if (tag == 'script' || tag == 'style' || tag == 'noscript' || tag == 'template') {
    return;
  }
  if (tag == 'br') {
    out.write('\n');
    return;
  }
  final block = _blockTags.contains(tag);
  if (block) out.write('\n');
  for (final child in node.nodes) {
    _walk(child, out);
  }
  if (block) out.write('\n');
}

/// Plain-text snippet around a literal query hit. No HTML escaping: Peek
/// renders this as text, not markup.
String snippetFor(String text, String query, {int radius = 48}) {
  final source = text;
  final needle = query.trim();
  if (source.isEmpty) return '';
  final index = needle.isEmpty
      ? -1
      : source.toLowerCase().indexOf(needle.toLowerCase());
  if (index < 0) {
    final body = source.length > radius * 2
        ? source.substring(0, radius * 2).trim()
        : source.trim();
    return source.length > radius * 2 ? '$body…' : body;
  }
  final start = index - radius < 0 ? 0 : index - radius;
  final end = index + needle.length + radius > source.length
      ? source.length
      : index + needle.length + radius;
  final prefix = start > 0 ? '…' : '';
  final suffix = end < source.length ? '…' : '';
  return '$prefix${source.substring(start, end)}$suffix';
}

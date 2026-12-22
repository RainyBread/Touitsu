import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/services.dart';

import '../../core/catalog/tags.dart';
import '../../core/export/anki_export.dart';
import '../../core/models/dictionary.dart';
import '../../core/models/search_models.dart';
import '../../core/text/html_text.dart';
import '../../platform/storage_bridge.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../selection/selection_controller.dart';
import '../theme/tokens.dart';
import 'entry_webview.dart';

class DictionaryCard extends StatefulWidget {
  const DictionaryCard({
    super.key,
    required this.entry,
    required this.dictionary,
    required this.app,
    required this.search,
    required this.selection,
    this.collapsed = false,
    this.foldEpoch = 0,
  });

  final LookupEntry entry;
  final Dictionary? dictionary;
  final AppState app;
  final SearchController search;
  final SelectionController selection;

  /// Global fold state; [foldEpoch] increments on every 全部收起/展开 press so
  /// cards with local state can follow the toggle.
  final bool collapsed;
  final int foldEpoch;

  @override
  State<DictionaryCard> createState() => _DictionaryCardState();
}

class _DictionaryCardState extends State<DictionaryCard> {
  bool _expanded = true;
  bool _contentExpanded = false;
  double _contentHeight = 0;

  @override
  void didUpdateWidget(DictionaryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.foldEpoch != widget.foldEpoch) {
      _expanded = !widget.collapsed;
    }
    if (oldWidget.entry.dictId != widget.entry.dictId ||
        oldWidget.entry.key != widget.entry.key) {
      _contentHeight = 0;
      _contentExpanded = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final dictionary = widget.dictionary;
    final tag = dictionary?.tags.isNotEmpty == true
        ? dictionary!.tags.first
        : null;
    final tagDisplay = tag == null ? null : displayFor(tag);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.75;
    final contentOverflows = _contentHeight > maxHeight + 2;
    final url = dictionary == null
        ? null
        : widget.app.contentServer?.entryUrl(dictionary.id, widget.entry.key);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        side: BorderSide(color: palette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.entry.dictName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (tagDisplay != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Color(tagDisplay.bg),
                        borderRadius: BorderRadius.circular(
                          TouitsuTokens.radiusFull,
                        ),
                      ),
                      child: Text(
                        tagDisplay.label,
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(tagDisplay.color),
                        ),
                      ),
                    ),
                  ],
                  if (widget.entry.matchedVia != null) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '活用还原：${widget.entry.matchedVia!.word}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  const Spacer(),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: '复制',
                    icon: const Icon(Icons.copy_all_outlined, size: 20),
                    onPressed: () => _copy(context),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Anki 导出',
                    icon: const Icon(Icons.download_outlined, size: 20),
                    onPressed: () => _anki(context),
                  ),
                  Icon(
                    _expanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                ],
              ),
            ),
          ),
          if (_expanded && widget.entry.contentSnippet != null)
            _ContentSnippet(snippet: widget.entry.contentSnippet!),
          if (_expanded)
            if (url == null || url.toString().isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('内容服务尚未就绪'),
              )
            else ...[
              // A WebView inside the results ListView does not reliably get
              // inner vertical drags on Android, so a capped entry could not
              // be scrolled to its tail. Put the expand control above the
              // document (not below the capped 75% viewport) so it is visible
              // as soon as the card is.
              if (contentOverflows)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () =>
                        setState(() => _contentExpanded = !_contentExpanded),
                    icon: Icon(
                      _contentExpanded ? Icons.unfold_less : Icons.unfold_more,
                      size: 16,
                    ),
                    label: Text(_contentExpanded ? '收起词条' : '展开完整词条'),
                  ),
                ),
              EntryWebView(
                url: url.toString(),
                maxHeight: _contentExpanded ? double.infinity : maxHeight,
                selectionController: widget.selection,
                onContentHeight: (height) {
                  if (!mounted || (_contentHeight - height).abs() <= 2) return;
                  setState(() => _contentHeight = height);
                },
                onSelection: (selection) {
                  widget.selection.show(
                    selectionText: selection.text,
                    rect: selection.rect,
                  );
                },
                onEntry: (word) {
                  widget.selection.hide();
                  widget.search.search(word, record: true);
                },
                onScroll: widget.selection.hide,
              ),
            ],
        ],
      ),
    );
  }

  Future<void> _copy(BuildContext context) async {
    final dictionary = widget.dictionary;
    if (dictionary == null) return;
    final payloads = await widget.app.lookup.payloadsFor(
      dictionary,
      widget.entry.key,
    );
    final text = htmlToText(payloads.join('\n'));
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已复制词条文本')));
  }

  Future<void> _anki(BuildContext context) async {
    // Exports exactly the card's entry; the native SAF picker chooses a
    // destination without granting broad storage access.
    final dictionary = widget.dictionary;
    if (dictionary == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final result = await exportAnki(
        items: [AnkiExportItem(dictionary.id, widget.entry.key)],
        dictionaries: widget.app.dictionaries,
        indexDir: widget.app.paths.indexDir,
        includeAudio: widget.app.ui.ankiAudio,
      );
      final saved = await const StorageBridge().saveFile(
        result.filename,
        result.mimeType,
        result.bytes,
      );
      if (!context.mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(saved == null ? '已取消保存 Anki 导出' : '已导出：$saved')),
      );
    } catch (error) {
      if (!context.mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('Anki 导出失败：$error')));
    }
  }
}

class _ContentSnippet extends StatelessWidget {
  const _ContentSnippet({required this.snippet});

  final String snippet;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      color: palette.subtle,
      child: Text.rich(
        TextSpan(
          style: TextStyle(fontSize: 12.5, color: palette.textPrimary),
          children: _markedSpans(snippet, palette),
        ),
      ),
    );
  }

  List<TextSpan> _markedSpans(String value, TouitsuPalette palette) {
    final spans = <TextSpan>[];
    var cursor = 0;
    var marked = false;
    final marker = RegExp(r'</?mark>');
    final highlight = TextStyle(
      backgroundColor: palette.selected,
      color: palette.textPrimary,
      fontWeight: FontWeight.w600,
    );
    for (final match in marker.allMatches(value)) {
      if (match.start > cursor) {
        final text = _unescape(value.substring(cursor, match.start));
        if (text.isNotEmpty) {
          spans.add(TextSpan(text: text, style: marked ? highlight : null));
        }
      }
      marked = !match.group(0)!.startsWith('</');
      cursor = match.end;
    }
    if (cursor < value.length) {
      final text = _unescape(value.substring(cursor));
      if (text.isNotEmpty) {
        spans.add(TextSpan(text: text, style: marked ? highlight : null));
      }
    }
    return spans;
  }

  String _unescape(String text) {
    return text
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
  }
}

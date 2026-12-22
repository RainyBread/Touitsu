import 'dart:async';

import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/models/morpheme.dart';
import '../../core/models/search_models.dart';
import '../../core/pitch/pitch_engine.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../theme/tokens.dart';
import 'selection_controller.dart';

/// Native selection stack over WebView text selections:
/// Peek (top) → pitch capsule/word band (middle) → "查…" bubble (bottom).
/// The pitch parts are pure Dart (pitch_engine.dart); MeCab runs in the app's
/// worker isolate and fills the morphemes asynchronously.
class SelectionLayer extends StatefulWidget {
  const SelectionLayer({super.key});

  @override
  State<SelectionLayer> createState() => _SelectionLayerState();
}

class _SelectionLayerState extends State<SelectionLayer> {
  TouitsuPalette get _palette => Theme.of(context).brightness == Brightness.dark
      ? TouitsuPalette.dark
      : TouitsuPalette.light;
  SelectionController? _selectionController;

  String? _activeText;
  String? _loadAttemptedFor;
  List<Morpheme>? _morphemes;
  bool _loadingPitch = false;
  int _pitchSeq = 0;
  bool _expanded = false;

  PitchSegment? _peekSegment;
  PeekResult? _peek;
  bool _peekLoading = false;
  String? _peekError;
  int _peekIndex = 0;
  int _peekSeq = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = context.read<SelectionController>();
    if (!identical(controller, _selectionController)) {
      _selectionController?.escapeHandler = null;
      _selectionController = controller;
      controller.escapeHandler = _handleEscapeKey;
    }
  }

  @override
  void dispose() {
    if (_selectionController?.escapeHandler == _handleEscapeKey) {
      _selectionController?.escapeHandler = null;
    }
    super.dispose();
  }

  bool _handleEscapeKey() {
    if (!mounted) return false;
    if (_peek != null || _peekLoading) {
      setState(() {
        _peek = null;
        _peekSegment = null;
        _peekLoading = false;
      });
      return true;
    }
    if (_expanded) {
      setState(() => _expanded = false);
      return true;
    }
    return false;
  }

  String get _mode {
    final app = context.read<AppState>();
    return app.ui.pitchMode == 'lemma' ? 'lemma' : 'inflected';
  }

  Future<void> _loadPitch(String text, AppState app) async {
    if (_activeText != text || !mounted) return;
    final seq = ++_pitchSeq;
    setState(() {
      _loadingPitch = true;
      _morphemes = null;
    });
    List<Morpheme> tokens = const [];
    try {
      final mecab = app.mecab;
      if (mecab != null) tokens = await mecab.tokenize(text);
    } catch (_) {
      tokens = const [];
    }
    if (!mounted || seq != _pitchSeq || _activeText != text) return;
    setState(() {
      _morphemes = tokens;
      _loadingPitch = false;
    });
  }

  List<LabelPart> _labels() {
    final tokens = _morphemes;
    if (tokens == null || tokens.isEmpty) return const [];
    return _mode == 'lemma' ? labelParts(tokens) : labelPartsInflected(tokens);
  }

  List<PitchSegment> _segments() {
    final tokens = _morphemes;
    if (tokens == null || tokens.isEmpty) return const [];
    return _mode == 'lemma' ? tokenSegments(tokens) : inflectedSegments(tokens);
  }

  int _contentCount(List<Morpheme> tokens) {
    if (_mode == 'lemma') {
      return tokenSegments(tokens).where((segment) => segment.content).length;
    }
    return buildPitchUnits(tokens).where((unit) => unit.kind == 'pitch').length;
  }

  Future<void> _openPeek(PitchSegment segment) async {
    final queries = peekQueries(segment);
    if (queries.isEmpty) return;
    final app = context.read<AppState>();
    final search = context.read<SearchController>();
    final seq = ++_peekSeq;
    setState(() {
      _peekSegment = segment;
      _peek = null;
      _peekLoading = true;
      _peekError = null;
      _peekIndex = 0;
    });
    PeekResult? result;
    for (final query in queries) {
      try {
        result = await app.lookup
            .peek(
              query: query,
              dictionaries: search.filteredDictionaries,
              limit: 220,
            )
            .timeout(const Duration(seconds: 12));
      } on TimeoutException {
        _peekError = '预览加载超时：本地词典可能仍在建立索引或刚载入，请稍后重试。';
        result = null;
        break;
      } catch (_) {
        _peekError = '预览加载失败：无法读取词典预览。';
        result = null;
        break;
      }
      if (!mounted || seq != _peekSeq) return;
      // A transport/error result stops here; only a successful miss falls
      // through to the surface-matched query.
      if (result.found) break;
    }
    if (!mounted || seq != _peekSeq) return;
    setState(() {
      _peek = result;
      _peekLoading = false;
      final defaultId = result?.defaultDictId;
      if (defaultId != null && result != null) {
        final index = result.results.indexWhere(
          (entry) => entry.dictId == defaultId,
        );
        _peekIndex = index < 0 ? 0 : index;
      }
    });
  }

  void _openFullEntry() {
    final segment = _peekSegment;
    if (segment == null) return;
    final result = _peek;
    final word = result?.found == true
        ? (result!.results.isEmpty
              ? result.key ?? segment.word
              : result
                    .results[_peekIndex.clamp(0, result.results.length - 1)]
                    .key)
        : (segment.lookup.isNotEmpty ? segment.lookup : segment.word);
    final selection = context.read<SelectionController>();
    final search = context.read<SearchController>();
    selection.hide();
    search.search(word, record: true);
  }

  void _copyReading(PitchSegment segment) {
    final reading = segment.accent == null
        ? segment.reading
        : '${segment.reading}[${segment.accent}]';
    Clipboard.setData(ClipboardData(text: reading));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已复制读音：$reading')));
  }

  @override
  Widget build(BuildContext context) {
    final selection = context.watch<SelectionController>();
    final app = context.watch<AppState>();
    final text = selection.text;
    final rect = selection.globalRect;
    if (!selection.visible || text == null || rect == null) {
      _activeText = null;
      _morphemes = null;
      _loadAttemptedFor = null;
      _expanded = false;
      _peek = null;
      _peekSegment = null;
      return const SizedBox.shrink();
    }
    if (_activeText != text) {
      _activeText = text;
      _morphemes = null;
      _loadAttemptedFor = null;
      _expanded = false;
      _peek = null;
      _peekSegment = null;
    }
    if (app.ui.selectionReading &&
        _morphemes == null &&
        !_loadingPitch &&
        _loadAttemptedFor != text) {
      _loadAttemptedFor = text;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadPitch(text, app);
      });
    }

    final labels = app.ui.selectionReading ? _labels() : const <LabelPart>[];
    final segments = app.ui.selectionReading
        ? _segments()
        : const <PitchSegment>[];
    final preview = text.length > 12 ? text.substring(0, 12) : text;
    final children = <Widget>[];
    final peek = _peek;
    final peekSegment = _peekSegment;
    if (_peekLoading) {
      children.add(
        _peekCard(
          segment: peekSegment,
          result: null,
          loading: true,
          error: _peekError,
          child: null,
        ),
      );
    } else if (peek != null && peekSegment != null) {
      children.add(
        _peekCard(
          segment: peekSegment,
          result: peek,
          loading: false,
          error: _peekError,
          child: _peekBody(peek, peekSegment),
        ),
      );
    } else if (_peekError != null && peekSegment != null) {
      children.add(
        _peekCard(
          segment: peekSegment,
          result: null,
          loading: false,
          error: _peekError,
          child: null,
        ),
      );
    }
    if (_expanded && segments.isNotEmpty) {
      children.add(_ribbon(segments, app));
    }
    if (labels.isNotEmpty) {
      final tokens = _morphemes;
      final more = tokens != null && _contentCount(tokens) > labels.length;
      children.add(_capsule(labels, more));
    }
    children.add(_bubble(preview, text));

    final screen = MediaQuery.sizeOf(context);
    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: selection.hide,
            ),
          ),
          CustomSingleChildLayout(
            delegate: _StackLayout(rect),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: (screen.width - 16).clamp(240, 640),
                maxHeight: screen.height - 16,
              ),
              child: Material(
                color: Colors.transparent,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < children.length; i++) ...[
                        if (i > 0) const SizedBox(height: 6),
                        children[i],
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bubble(String preview, String fullText) {
    return Align(
      alignment: Alignment.center,
      child: Material(
        color: _palette.brand,
        elevation: 8,
        shape: StadiumBorder(side: BorderSide(color: _palette.borderStrong)),
        child: InkWell(
          customBorder: StadiumBorder(
            side: BorderSide(color: _palette.borderStrong),
          ),
          onTap: () {
            final selection = context.read<SelectionController>();
            final search = context.read<SearchController>();
            selection.hide();
            search.search(fullText, record: true, trim: true);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.search, size: 16, color: Colors.white),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '查 「$preview」',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _capsule(List<LabelPart> parts, bool more) {
    return Align(
      alignment: Alignment.center,
      child: Material(
        color: _palette.surface,
        elevation: 8,
        shape: StadiumBorder(side: BorderSide(color: _palette.borderStrong)),
        child: InkWell(
          customBorder: StadiumBorder(
            side: BorderSide(color: _palette.borderStrong),
          ),
          onTap: () {
            if (_expanded) {
              setState(() => _expanded = false);
            } else {
              setState(() {
                _expanded = true;
                _peek = null;
                _peekSegment = null;
              });
            }
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        color: _palette.textPrimary,
                        fontSize: 14,
                        height: 1.5,
                      ),
                      children: _labelSpans(parts, more),
                    ),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: _palette.textPrimary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<TextSpan> _labelSpans(List<LabelPart> parts, bool more) {
    final spans = <TextSpan>[];
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) spans.add(const TextSpan(text: '　'));
      final part = parts[i];
      for (final mora in part.segments) {
        spans.add(
          TextSpan(
            text: mora.text,
            style: mora.hit ? TextStyle(color: _palette.accentPitch) : null,
          ),
        );
      }
      if (part.accent != null) {
        spans.add(TextSpan(text: '[${part.accent}]'));
      }
    }
    if (more) spans.add(const TextSpan(text: '…'));
    return spans;
  }

  Widget _ribbon(List<PitchSegment> segments, AppState app) {
    final mode = app.ui.pitchMode == 'lemma' ? 'lemma' : 'inflected';
    final screen = MediaQuery.sizeOf(context);
    return Material(
      color: _palette.surface,
      elevation: 10,
      borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: screen.height * 0.26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
              child: Row(
                children: [
                  Text(
                    '音调',
                    style: TextStyle(
                      color: _palette.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  SegmentedButton<String>(
                    showSelectedIcon: false,
                    style: const ButtonStyle(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    segments: const [
                      ButtonSegment(value: 'lemma', label: Text('原形')),
                      ButtonSegment(value: 'inflected', label: Text('变形')),
                    ],
                    selected: {mode},
                    onSelectionChanged: (value) {
                      app.updateUi(app.ui.copyWith(pitchMode: value.first));
                      setState(() {
                        _peek = null;
                        _peekSegment = null;
                      });
                    },
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final segment in segments) _segmentChip(segment),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentChip(PitchSegment segment) {
    if (segment.punct) {
      return Text(
        segment.surface,
        style: TextStyle(color: _palette.textPlaceholder, fontSize: 15),
      );
    }
    if (!segment.content) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 6),
        child: Text.rich(
          _readingSpan(
            segment.surface,
            segment.reading,
            segment.accent,
            showNumber: false,
            color: _palette.textSecondary,
            fontSize: 13,
          ),
        ),
      );
    }
    return Material(
      color: _palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(6),
        side: BorderSide(
          color: segment.inflected
              ? _palette.accentInflect.withValues(alpha: 0.6)
              : _palette.borderStrong,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => _openPeek(segment),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (segment.surface.isNotEmpty &&
                  segment.surface != segment.reading)
                Text(
                  segment.surface,
                  style: TextStyle(
                    color: _palette.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Text.rich(
                _readingSpan(
                  segment.surface,
                  segment.reading,
                  segment.accent,
                  showNumber: true,
                  color: _palette.textPrimary,
                  fontSize: 13,
                ),
              ),
              if (segment.inflected)
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 0,
                  ),
                  decoration: BoxDecoration(
                    border: Border.all(color: _palette.accentInflect),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    '活',
                    style: TextStyle(
                      fontSize: 9,
                      color: _palette.accentInflect,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  TextSpan _readingSpan(
    String surface,
    String reading,
    String? accent, {
    required bool showNumber,
    required Color color,
    required double fontSize,
  }) {
    final text = reading.isNotEmpty ? reading : surface;
    final morae = accentSegments(reading, accent);
    final spans = <TextSpan>[];
    if (reading.isNotEmpty) {
      for (final mora in morae) {
        spans.add(
          TextSpan(
            text: mora.text,
            style: mora.hit ? TextStyle(color: _palette.accentPitch) : null,
          ),
        );
      }
    } else {
      spans.add(TextSpan(text: text));
    }
    if (showNumber && accent != null) {
      spans.add(TextSpan(text: '[$accent]'));
    }
    return TextSpan(
      style: TextStyle(color: color, fontSize: fontSize),
      children: spans,
    );
  }

  Widget _peekCard({
    required PitchSegment? segment,
    required PeekResult? result,
    required bool loading,
    required String? error,
    required Widget? child,
  }) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final screen = MediaQuery.sizeOf(context);
    final word = result?.key ?? segment?.word ?? '';
    final found = result?.found == true;
    final dictName = found ? (result?.dictName ?? '') : '';
    return Align(
      alignment: Alignment.center,
      child: Material(
        color: _palette.surface,
        elevation: 12,
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 420,
            maxHeight: screen.height * 0.42,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        word,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _palette.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      constraints: const BoxConstraints.tightFor(
                        width: 32,
                        height: 32,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () => setState(() {
                        _peek = null;
                        _peekSegment = null;
                        _peekLoading = false;
                        _peekError = null;
                      }),
                      icon: const Icon(Icons.close, size: 18),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (segment != null && segment.reading.isNotEmpty)
                        Text.rich(
                          _readingSpan(
                            segment.surface,
                            segment.reading,
                            segment.accent,
                            showNumber: true,
                            color: _palette.textPrimary,
                            fontSize: 12,
                          ),
                        ),
                      if (loading)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '载入预览…',
                                style: TextStyle(
                                  color: palette.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (child != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: child,
                        )
                      else if (error != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            error,
                            style: TextStyle(
                              color: palette.danger,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                        )
                      else
                        const SizedBox.shrink(),
                      // With several hits the body already shows a dictionary
                      // dropdown; avoid printing the same name twice.
                      if (dictName.isNotEmpty &&
                          (result?.results.length ?? 0) <= 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            dictName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Keep the actions visible on short (landscape) screens while
              // the snippet above scrolls.
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (error != null && !loading)
                      OutlinedButton(
                        onPressed: () {
                          final retry = _peekSegment;
                          if (retry != null) _openPeek(retry);
                        },
                        child: const Text('重试'),
                      ),
                    FilledButton(
                      onPressed: _openFullEntry,
                      child: Text(found ? '打开完整词条' : '直接查询'),
                    ),
                    if (segment != null && segment.reading.isNotEmpty)
                      TextButton(
                        onPressed: () => _copyReading(segment),
                        child: const Text('复制读音'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _peekBody(PeekResult result, PitchSegment segment) {
    if (!result.found || result.results.isEmpty) {
      final shown = segment.word.isNotEmpty ? segment.word : result.query;
      return Text(
        '未在已启用词典中找到「$shown」。',
        style: TextStyle(color: _palette.textPrimary, fontSize: 12),
      );
    }
    final index = _peekIndex.clamp(0, result.results.length - 1);
    final entry = result.results[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          entry.snippet,
          style: TextStyle(
            color: _palette.textPrimary,
            fontSize: 12.5,
            height: 1.5,
          ),
        ),
        if (result.results.length > 1) ...[
          const SizedBox(height: 8),
          DropdownButton<String>(
            value: entry.dictId,
            isExpanded: true,
            items: [
              for (final item in result.results)
                DropdownMenuItem(
                  value: item.dictId,
                  child: Text(
                    item.dictName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              final next = result.results.indexWhere(
                (item) => item.dictId == value,
              );
              if (next >= 0) setState(() => _peekIndex = next);
            },
          ),
        ],
      ],
    );
  }
}

class _StackLayout extends SingleChildLayoutDelegate {
  _StackLayout(this.rect);

  final Rect rect;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    return BoxConstraints(
      maxWidth: (constraints.maxWidth - 16).clamp(240, 640),
      maxHeight: constraints.maxHeight - 16,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (rect.center.dx - childSize.width / 2).clamp(
      8.0,
      (size.width - childSize.width - 8).clamp(8.0, size.width),
    );
    var top = rect.top - childSize.height - 8;
    if (top < 8) top = rect.bottom + 8;
    top = top.clamp(
      8.0,
      (size.height - childSize.height - 8).clamp(8.0, size.height),
    );
    return Offset(left.toDouble(), top.toDouble());
  }

  @override
  bool shouldRelayout(_StackLayout oldDelegate) => oldDelegate.rect != rect;
}

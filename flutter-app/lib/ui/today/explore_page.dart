import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide SearchController;

import '../../core/models/morpheme.dart';
import '../../core/pitch/pitch_engine.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../theme/tokens.dart';
import 'writing_reading.dart';

/// Read-only thesaurus/word-cluster explorer. Paged by seed rows, reusing the
/// same pool as the daily shelf plus the live thesaurus fallback.
class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, required this.app, required this.search});

  final AppState app;
  final SearchController search;

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  static const int _limit = 12;

  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  Map<String, Object?>? _result;
  Map<String, Object?> _types = const {};
  bool _loading = false;
  String? _message;
  int _offset = 0;
  String _type = '';
  int _seq = 0;
  bool _enriching = false;
  final Map<String, List<Morpheme>> _morphemes = {};

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onAppChanged);
    _load();
  }

  @override
  void dispose() {
    widget.app.removeListener(_onAppChanged);
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onAppChanged() {
    if (!mounted || !widget.app.mecabReady || _enriching) return;
    if (_needsReadings()) _enrichReadings();
  }

  bool _needsReadings() {
    for (final word in _exploreWords()) {
      if (!_morphemes.containsKey(word)) return true;
    }
    return false;
  }

  Set<String> _exploreWords() {
    final words = <String>{};
    for (final row in (_result?['rows'] as List?) ?? const []) {
      if (row is! Map) continue;
      for (final word in (row['words'] as List?) ?? const []) {
        if (word is Map) {
          final text = '${word['word'] ?? ''}';
          if (text.isNotEmpty) words.add(text);
        }
      }
    }
    return words;
  }

  Future<void> _enrichReadings() async {
    if (_enriching) return;
    final mecab = widget.app.mecab;
    if (mecab == null) return;
    final missing = [
      for (final word in _exploreWords())
        if (!_morphemes.containsKey(word)) word,
    ];
    if (missing.isEmpty) return;
    _enriching = true;
    var changed = false;
    try {
      for (final word in missing) {
        try {
          final tokens = await mecab.tokenize(word);
          if (!mounted) return;
          _morphemes[word] = tokens;
          changed = true;
        } catch (_) {
          _morphemes[word] = const [];
          changed = true;
        }
      }
    } finally {
      _enriching = false;
    }
    if (mounted && changed) setState(() {});
  }

  Future<void> _load() async {
    final seq = ++_seq;
    setState(() {
      _loading = true;
      _message = null;
    });
    final result = await widget.app.recommendExplore(
      sourceType: _type,
      query: _query.text,
      offset: _offset,
      limit: _limit,
    );
    if (!mounted || seq != _seq) return;
    setState(() {
      _loading = false;
      _result = result;
      if (result['types'] is Map) {
        _types = (result['types'] as Map).cast<String, Object?>();
      }
      if (result['ready'] != true) {
        _message = result['error']?.toString() ?? '词群池尚未准备';
      } else if (((result['rows'] as List?) ?? const []).isEmpty) {
        _message = _query.text.trim().isEmpty ? '词群池中没有可展示的关系' : '没有找到匹配的词群';
      }
    });
    if (result['ready'] == true) unawaited(_enrichReadings());
  }

  void _scheduleLoad() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _offset = 0;
      _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final screen = MediaQuery.sizeOf(context);
    final rows = (_result?['rows'] as List?) ?? const [];
    final total = (_result?['total'] as num?)?.toInt() ?? 0;
    final types = <String>{
      for (final entry in _types.entries)
        if ((entry.value as num?) != null) entry.key,
    }.toList()..sort();
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(1100, screen.width - 32),
          maxHeight: math.min(780, screen.height - 48),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
              child: Row(
                children: [
                  const Text(
                    '类语探索',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    widget.app.recommendStatus()['ready'] == true
                        ? '${widget.app.recommendStatus()['seeds'] ?? 0} 个种子'
                        : '池未准备',
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: TextField(
                      controller: _query,
                      decoration: const InputDecoration(
                        hintText: '关键词 / 假名 / 词形',
                        isDense: true,
                      ),
                      onChanged: (_) => _scheduleLoad(),
                    ),
                  ),
                  DropdownButton<String>(
                    value: _type,
                    items: [
                      const DropdownMenuItem(value: '', child: Text('全部类型')),
                      for (final type in types)
                        DropdownMenuItem(value: type, child: Text(type)),
                    ],
                    onChanged: (value) {
                      setState(() {
                        _type = value ?? '';
                        _offset = 0;
                      });
                      _load();
                    },
                  ),
                  OutlinedButton(
                    onPressed: _offset <= 0
                        ? null
                        : () {
                            setState(
                              () => _offset = math.max(0, _offset - _limit),
                            );
                            _load();
                          },
                    child: const Text('上一页'),
                  ),
                  OutlinedButton(
                    onPressed: _offset + _limit >= total
                        ? null
                        : () {
                            setState(() => _offset += _limit);
                            _load();
                          },
                    child: const Text('下一页'),
                  ),
                  Text(
                    total == 0
                        ? ''
                        : '${_offset + 1}-${math.min(_offset + _limit, total)} / $total',
                    style: TextStyle(
                      fontSize: 11,
                      color: palette.textSecondary,
                    ),
                  ),
                  if (_result?['live'] == true)
                    Text(
                      '实时',
                      style: TextStyle(fontSize: 11, color: palette.success),
                    ),
                ],
              ),
            ),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (rows.isEmpty)
              Expanded(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      _message ?? '没有可展示的词群',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: palette.textSecondary),
                    ),
                  ),
                ),
              )
            else
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  children: [
                    for (final row in rows)
                      if (row is Map) _row(row, palette),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _row(Map row, TouitsuPalette palette) {
    final seed = row['seed'];
    final seedWord = seed is Map ? '${seed['word'] ?? ''}' : '';
    final seedReading = seed is Map ? '${seed['reading'] ?? ''}' : '';
    final words = (row['words'] as List?) ?? const [];
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                seedWord,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (seedReading.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  seedReading,
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final word in words)
                if (word is Map) _wordChip(word.cast<String, Object?>()),
            ],
          ),
        ],
      ),
    );
  }

  Widget _wordChip(Map<String, Object?> word) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final text = '${word['word'] ?? ''}';
    final reading = '${word['reading'] ?? ''}';
    final tokens = _morphemes[text];
    final parts = tokens == null ? const <WritingPart>[] : writingParts(tokens);
    return ActionChip(
      label: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: const TextStyle(fontSize: 13)),
          if (parts.isNotEmpty || reading.isNotEmpty)
            WritingReadingText(
              parts: parts,
              fallback: reading,
              maxLines: 1,
              style: TextStyle(fontSize: 10, color: palette.textSecondary),
            ),
        ],
      ),
      onPressed: () {
        Navigator.of(context).pop();
        widget.search.search(text, record: true);
      },
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart' hide SearchController;

import '../../core/export/anki_export.dart';
import '../../core/models/morpheme.dart';
import '../../core/pitch/pitch_engine.dart';
import '../../platform/storage_bridge.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../theme/tokens.dart';
import 'explore_page.dart';
import 'writing_reading.dart';

/// Daily 2×5 word shelf shown on the empty search page. Degrades explicitly
/// when the user has no thesaurus dictionary / pool.
class TodayShelf extends StatefulWidget {
  const TodayShelf({
    super.key,
    required this.app,
    required this.search,
    this.onClose,
    this.onWordTap,
  });

  final AppState app;
  final SearchController search;

  /// When set, the header's 关闭 button calls this instead of collapsing the
  /// inline shelf (used by the 今日词单 dialog).
  final VoidCallback? onClose;

  /// Called after a card starts a lookup (the dialog uses it to dismiss).
  final VoidCallback? onWordTap;

  @override
  State<TodayShelf> createState() => _TodayShelfState();
}

class _TodayShelfState extends State<TodayShelf> {
  Map<String, Object?>? _today;
  String? _message;
  bool _loading = false;
  bool _closed = false;
  bool _autoTried = false;
  bool _sawBuild = false;
  bool _enriching = false;
  final Map<String, List<Morpheme>> _morphemes = {};

  @override
  void initState() {
    super.initState();
    widget.app.addListener(_onAppChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    widget.app.removeListener(_onAppChanged);
    super.dispose();
  }

  void _onAppChanged() {
    final running =
        widget.app.recommendBuilding || widget.app.job?.running == true;
    if (running) {
      _sawBuild = true;
      return;
    }
    if (_sawBuild && _today == null && !_loading && mounted) {
      _sawBuild = false;
      unawaited(_loadToday());
      return;
    }
    // MeCab starts asynchronously after the first frame; the shelf may load
    // before UniDic is ready. Retry once it becomes available (and whenever a
    // newly rotated set adds words) so every card gets its kana/pitch line.
    if (mounted &&
        _today != null &&
        widget.app.mecabReady &&
        !_enriching &&
        _needsReadings()) {
      unawaited(_enrichReadings());
    }
  }

  bool _needsReadings() {
    for (final card in _cards()) {
      final word = '${card['word'] ?? ''}';
      if (word.isNotEmpty && !_morphemes.containsKey(word)) return true;
    }
    return false;
  }

  String get _day => DateTime.now().toIso8601String().substring(0, 10);

  Future<void> _bootstrap() async {
    if (_autoTried) return;
    _autoTried = true;
    final status = widget.app.recommendStatus();
    if (status['ready'] == true && status['stale'] != true) {
      _loadToday();
      return;
    }
    if (widget.app.recommendBuilding) {
      _message = '正在生成今日词单…';
      return;
    }
    await widget.app.buildRecommendPool();
    if (!mounted) return;
    _loadToday();
  }

  Future<void> _loadToday({bool next = false}) async {
    if (!mounted) return;
    final app = widget.app;
    final rotation = next
        ? app.ui.recommendRotation + 1
        : app.ui.recommendRotation;
    if (next) {
      await app.updateUi(
        app.ui.copyWith(recommendRotation: rotation, recommendDay: _day),
      );
    } else if (app.ui.recommendDay != _day) {
      await app.updateUi(
        app.ui.copyWith(recommendDay: _day, recommendRotation: 0),
      );
    }
    setState(() {
      _loading = true;
      _message = null;
    });
    final result = app.recommendToday(
      day: _day,
      rotation: next ? app.ui.recommendRotation : rotation,
      familiar: app.ui.recommendFamiliar,
    );
    if (!mounted) return;
    setState(() {
      _loading = false;
      if (result['ready'] == true) {
        _today = result;
      } else {
        _today = null;
        _message =
            result['error']?.toString() ??
            (app.recommendStatus()['ready'] == true
                ? '今日词单没有足够的词群关系'
                : '今日词单尚未准备');
      }
    });
    if (result['ready'] == true) {
      unawaited(_enrichReadings());
    }
  }

  Future<void> _enrichReadings() async {
    if (_enriching) return;
    final mecab = widget.app.mecab;
    if (mecab == null) return;
    final words = <String>{
      for (final card in _cards())
        if ('${card['word'] ?? ''}'.isNotEmpty) '${card['word']}',
    };
    final missing = [
      for (final word in words)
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
          // Remember the failure so the listener does not retry in a loop.
          _morphemes[word] = const [];
          changed = true;
        }
      }
    } finally {
      _enriching = false;
    }
    if (mounted && changed) setState(() {});
  }

  Future<void> _rebuild() async {
    setState(() {
      _loading = true;
      _message = null;
    });
    await widget.app.buildRecommendPool();
    if (!mounted) return;
    _loadToday();
  }

  List<Map<String, Object?>> _cards() {
    final clusters = (_today?['clusters'] as List?) ?? const [];
    final cards = <Map<String, Object?>>[];
    for (final cluster in clusters) {
      if (cluster is! Map) continue;
      for (final word in (cluster['words'] as List?) ?? const []) {
        if (word is Map) cards.add(word.cast<String, Object?>());
      }
    }
    return cards;
  }

  Future<void> _exportAnki() async {
    final cards = _cards();
    if (cards.isEmpty) return;
    final items = <AnkiExportItem>[];
    for (final card in cards) {
      final dictId = card['dict_id'] as String?;
      final key = card['key'] as String? ?? card['word'] as String?;
      if (dictId != null && key != null && key.isNotEmpty) {
        items.add(AnkiExportItem(dictId, key));
      }
    }
    if (items.isEmpty) {
      _snack('今日词单卡片缺少导出词典');
      return;
    }
    try {
      final result = await exportAnki(
        items: items,
        dictionaries: widget.app.dictionaries,
        indexDir: widget.app.paths.indexDir,
        includeAudio: widget.app.ui.ankiAudio,
      );
      final saved = await const StorageBridge().saveFile(
        result.filename,
        result.mimeType,
        result.bytes,
      );
      _snack(saved == null ? '已取消保存' : '已导出今日词单：$saved');
    } catch (error) {
      _snack('Anki 导出失败：$error');
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _openExplore() {
    showDialog<void>(
      context: context,
      builder: (_) => ExplorePage(app: widget.app, search: widget.search),
    );
  }

  void _close() {
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      setState(() => _closed = true);
    }
  }

  void _reopen() {
    setState(() {
      _closed = false;
      _autoTried = false;
    });
    if (_today == null) _bootstrap();
  }

  @override
  Widget build(BuildContext context) {
    if (_closed) {
      return _ClosedShelf(onReopen: _reopen, onExplore: _openExplore);
    }
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final clusters = (_today?['clusters'] as List?) ?? const [];
    final job = widget.app.job;
    final stale = widget.app.recommendStatus()['stale'] == true;
    final canRebuild =
        _today != null && stale && !_loading && job?.running != true;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              '今日词单',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
            ),
            TextButton(
              onPressed: _loading ? null : () => _loadToday(next: true),
              child: const Text('换一批'),
            ),
            TextButton(onPressed: _openExplore, child: const Text('类语探索')),
            TextButton(onPressed: _exportAnki, child: const Text('导出 Anki')),
            if (canRebuild)
              TextButton(onPressed: _rebuild, child: const Text('重建')),
            TextButton(onPressed: _close, child: const Text('关闭')),
          ],
        ),
        if (job?.running == true) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(value: job?.percent, minHeight: 3),
          const SizedBox(height: 4),
          Text(
            job?.percent == null
                ? (job?.label ?? '')
                : '${job?.label ?? ''} ${(job!.percent! * 100).toStringAsFixed(0)}%',
            style: TextStyle(fontSize: 12, color: palette.textSecondary),
          ),
        ],
        if (_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (clusters.isEmpty) ...[
          const SizedBox(height: 32),
          Icon(
            Icons.auto_stories_outlined,
            size: 52,
            color: palette.textPlaceholder,
          ),
          const SizedBox(height: 12),
          Text(
            _message ?? '今日词单尚未准备',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.textSecondary),
          ),
          const SizedBox(height: 8),
          Text(
            '今日词单需要导入并启用至少一部带「类语」标签的词典。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: palette.textPlaceholder),
          ),
          const SizedBox(height: 16),
          Center(
            child: FilledButton(
              onPressed: job?.running == true ? null : _rebuild,
              child: const Text('生成今日词单'),
            ),
          ),
          if (job?.error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                job!.error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.danger),
              ),
            ),
        ] else ...[
          for (final cluster in clusters)
            if (cluster is Map) _clusterRow(cluster, palette),
        ],
      ],
    );
  }

  Widget _clusterRow(Map cluster, TouitsuPalette palette) {
    final kind = '${cluster['kind'] ?? ''}';
    final seed = cluster['seed'];
    final seedWord = seed is Map ? '${seed['word'] ?? ''}' : '';
    final title = kind == 'familiar' ? '熟悉词群' : '新词群';
    final words = (cluster['words'] as List?) ?? const [];
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (seedWord.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '· $seedWord',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 1000
                  ? 5
                  : constraints.maxWidth >= 720
                  ? 3
                  : 2;
              const gap = 10.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final word in words)
                    if (word is Map)
                      SizedBox(
                        width: width,
                        child: _TodayCard(
                          word: word.cast<String, Object?>(),
                          morphemes: _morphemes['${word['word'] ?? ''}'],
                          onTap: () {
                            final value = '${word['word'] ?? ''}';
                            if (value.isNotEmpty) {
                              widget.search.search(value, record: true);
                              widget.onWordTap?.call();
                            }
                          },
                        ),
                      ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.word, required this.onTap, this.morphemes});

  final Map<String, Object?> word;
  final List<Morpheme>? morphemes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final text = '${word['word'] ?? ''}';
    final reading = '${word['reading'] ?? ''}';
    final writing = morphemes == null ? null : writingParts(morphemes!);
    return Material(
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        side: BorderSide(color: palette.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if ((writing != null && writing.isNotEmpty) ||
                  reading.isNotEmpty) ...[
                const SizedBox(height: 4),
                WritingReadingText(
                  parts: writing ?? const [],
                  fallback: reading,
                  maxLines: 2,
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ClosedShelf extends StatelessWidget {
  const _ClosedShelf({required this.onReopen, required this.onExplore});

  final VoidCallback onReopen;
  final VoidCallback onExplore;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.menu_book_outlined,
            size: 48,
            color: palette.textPlaceholder,
          ),
          const SizedBox(height: 12),
          Text(
            '输入单词 / 活用形 / 假名开始查词',
            style: TextStyle(color: palette.textSecondary),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: onReopen,
                icon: const Icon(Icons.menu_book_outlined, size: 18),
                label: const Text('展开今日词单'),
              ),
              TextButton.icon(
                onPressed: onExplore,
                icon: const Icon(Icons.hub_outlined, size: 18),
                label: const Text('类语探索'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

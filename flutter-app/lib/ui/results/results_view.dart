import 'dart:async';

import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:provider/provider.dart';

import '../../core/models/dictionary.dart';
import '../../core/models/search_models.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../pitch/pitch_strip.dart';
import '../selection/selection_controller.dart';
import '../theme/tokens.dart';
import '../today/today_shelf.dart';
import 'dictionary_card.dart';

class ResultsView extends StatefulWidget {
  const ResultsView({super.key});

  @override
  State<ResultsView> createState() => _ResultsViewState();
}

class _ResultsViewState extends State<ResultsView> {
  final Map<String, GlobalKey> _clusterKeys = {};
  final ScrollController _clusterScroll = ScrollController();
  bool _allCollapsed = false;
  int _foldEpoch = 0;

  /// Keep the side-index target pinned while lazy WebViews above/below report
  /// their real heights. Without this, the first jump lands correctly and then
  /// the target drifts as earlier cards expand.
  String? _pinnedWord;
  Timer? _pinIdleTimer;
  bool _jumping = false;
  bool _realigning = false;
  List<String> _currentWords = const [];

  @override
  void dispose() {
    _pinIdleTimer?.cancel();
    _clusterScroll.dispose();
    super.dispose();
  }

  void _toggleFoldAll() {
    setState(() {
      _allCollapsed = !_allCollapsed;
      _foldEpoch++;
    });
  }

  Future<void> _jumpToWord(String word) async {
    _pinIdleTimer?.cancel();
    _pinnedWord = word;
    _jumping = true;
    try {
      await _jumpToCluster(
        word: word,
        words: _currentWords,
        clusterKeys: _clusterKeys,
        controller: _clusterScroll,
      );
    } finally {
      _jumping = false;
    }
    if (!mounted) return;
    _armPinIdle();
    _realignPinned();
  }

  void _armPinIdle() {
    _pinIdleTimer?.cancel();
    _pinIdleTimer = Timer(const Duration(seconds: 8), () {
      _pinnedWord = null;
    });
  }

  void _cancelPin() {
    _pinnedWord = null;
    _pinIdleTimer?.cancel();
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _cancelPin();
    } else if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _cancelPin();
    }
    return false;
  }

  bool _onScrollMetricsNotification(ScrollMetricsNotification notification) {
    if (_pinnedWord != null) {
      // Content height changed without a scroll: re-align after layout.
      _armPinIdle();
      if (!_jumping) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _realignPinned());
      }
    }
    return false;
  }

  void _realignPinned() {
    final word = _pinnedWord;
    if (word == null || _jumping || _realigning) return;
    if (!mounted || !_clusterScroll.hasClients) return;
    final target = _clusterKeys[word]?.currentContext;
    if (target == null || !target.mounted) return;
    _realigning = true;
    unawaited(
      Scrollable.ensureVisible(
        target,
        duration: Duration.zero,
        alignment: 0.02,
      ).whenComplete(() {
        _realigning = false;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final search = context.watch<SearchController>();
    final app = context.watch<AppState>();
    final selection = context.watch<SelectionController>();
    final response = search.response;
    if (response == null) {
      return TodayShelf(app: app, search: search);
    }
    if (response.results.isEmpty) {
      return _NoResult(search: search, response: response);
    }
    if (app.ui.resultView == 'list') {
      return _ListView(
        response: response,
        app: app,
        search: search,
        selection: selection,
        collapsed: _allCollapsed,
        foldEpoch: _foldEpoch,
        onToggleFold: _toggleFoldAll,
      );
    }
    final words = <String>[];
    for (final entry in response.results) {
      if (!words.contains(entry.key)) words.add(entry.key);
    }
    _currentWords = words;
    _clusterKeys.removeWhere((key, _) => !words.contains(key));
    return _ClusterView(
      response: response,
      app: app,
      search: search,
      selection: selection,
      clusterKeys: _clusterKeys,
      scrollController: _clusterScroll,
      collapsed: _allCollapsed,
      foldEpoch: _foldEpoch,
      onToggleFold: _toggleFoldAll,
      onJump: _jumpToWord,
      onScrollNotification: _onScrollNotification,
      onScrollMetricsNotification: _onScrollMetricsNotification,
    );
  }
}

class _FoldBar extends StatelessWidget {
  const _FoldBar({required this.collapsed, required this.onToggle});

  final bool collapsed;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerRight,
      child: TextButton.icon(
        style: const ButtonStyle(
          visualDensity: VisualDensity.compact,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: onToggle,
        icon: Icon(collapsed ? Icons.unfold_more : Icons.unfold_less, size: 16),
        label: Text(collapsed ? '全部展开' : '全部收起'),
      ),
    );
  }
}

class _ClusterView extends StatelessWidget {
  const _ClusterView({
    required this.response,
    required this.app,
    required this.search,
    required this.selection,
    required this.clusterKeys,
    required this.scrollController,
    required this.collapsed,
    required this.foldEpoch,
    required this.onToggleFold,
    required this.onJump,
    required this.onScrollNotification,
    required this.onScrollMetricsNotification,
  });

  final LookupResponse response;
  final AppState app;
  final SearchController search;
  final SelectionController selection;
  final Map<String, GlobalKey> clusterKeys;
  final ScrollController scrollController;
  final bool collapsed;
  final int foldEpoch;
  final VoidCallback onToggleFold;
  final ValueChanged<String> onJump;
  final bool Function(ScrollNotification) onScrollNotification;
  final bool Function(ScrollMetricsNotification) onScrollMetricsNotification;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final clusters = <String, List<LookupEntry>>{};
    for (final entry in response.results) {
      (clusters[entry.key] ??= <LookupEntry>[]).add(entry);
    }
    final showIndex = clusters.length >= 2;
    final sideIndexCollapsed = app.ui.sideIndexCollapsed;
    final list = NotificationListener<ScrollMetricsNotification>(
      onNotification: onScrollMetricsNotification,
      child: NotificationListener<ScrollNotification>(
        onNotification: onScrollNotification,
        child: ListView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(16, 8, showIndex ? 52 : 16, 96),
          children: [
            if (response.results.isNotEmpty) ...[
              _FoldBar(collapsed: collapsed, onToggle: onToggleFold),
              PitchStrip(app: app, query: response.usedQuery),
            ],
            for (final cluster in clusters.entries)
              KeyedSubtree(
                key: clusterKeys.putIfAbsent(cluster.key, GlobalKey.new),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 18),
                  padding: const EdgeInsets.only(left: 12),
                  decoration: BoxDecoration(
                    border: Border(
                      left: BorderSide(color: palette.brand, width: 3),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ClusterHead(
                        word: cluster.key,
                        count: cluster.value.length,
                        dictionaries: {
                          for (final entry in cluster.value) entry.dictId,
                        }.length,
                      ),
                      const SizedBox(height: 8),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final columns = constraints.maxWidth >= 1100
                              ? 3
                              : constraints.maxWidth >= 720
                              ? 2
                              : 1;
                          const gap = 12.0;
                          final width =
                              (constraints.maxWidth - gap * (columns - 1)) /
                              columns;
                          return Wrap(
                            spacing: gap,
                            runSpacing: gap,
                            crossAxisAlignment: WrapCrossAlignment.start,
                            children: [
                              for (final entry in cluster.value)
                                SizedBox(
                                  width: width,
                                  child: DictionaryCard(
                                    key: ValueKey(
                                      '${entry.dictId}\u0000${entry.key}',
                                    ),
                                    entry: entry,
                                    dictionary: _findDictionary(
                                      app,
                                      entry.dictId,
                                    ),
                                    app: app,
                                    search: search,
                                    selection: selection,
                                    collapsed: collapsed,
                                    foldEpoch: foldEpoch,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (!showIndex) return list;
    return Stack(
      children: [
        list,
        Positioned(
          right: 4,
          top: 8,
          child: _SideIndex(
            words: clusters.keys.toList(),
            clusterKeys: clusterKeys,
            scrollController: scrollController,
            collapsed: sideIndexCollapsed,
            onJump: onJump,
            onToggle: () {
              app.updateUi(
                app.ui.copyWith(sideIndexCollapsed: !sideIndexCollapsed),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SideIndex extends StatelessWidget {
  const _SideIndex({
    required this.words,
    required this.clusterKeys,
    required this.scrollController,
    required this.collapsed,
    required this.onJump,
    required this.onToggle,
  });

  final List<String> words;
  final Map<String, GlobalKey> clusterKeys;
  final ScrollController scrollController;
  final bool collapsed;
  final ValueChanged<String> onJump;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    if (collapsed) {
      return Material(
        color: palette.surface.withValues(alpha: 0.9),
        elevation: 2,
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusFull),
        child: InkWell(
          borderRadius: BorderRadius.circular(TouitsuTokens.radiusFull),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Text(
              '索引 ${words.length}',
              style: TextStyle(fontSize: 11, color: palette.textSecondary),
            ),
          ),
        ),
      );
    }
    final maxHeight = MediaQuery.sizeOf(context).height * 0.56;
    return Material(
      color: palette.surface.withValues(alpha: 0.94),
      elevation: 2,
      borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 190, maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                child: Text(
                  '索引 ${words.length} ×',
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 11, color: palette.textSecondary),
                ),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  for (final word in words)
                    InkWell(
                      onTap: () => onJump(word),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Text(
                          '$word-',
                          textAlign: TextAlign.right,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Jump to a cluster that may not have been built yet.
///
/// `Scrollable.ensureVisible` can only work once the target's GlobalKey has a
/// context. A lazily built `ListView` does not create off-screen clusters, so
/// the old index tap silently did nothing for anything far down the list.
/// Estimate the offset, then walk the viewport until the target is mounted and
/// finish with an exact `ensureVisible`.
Future<void> _jumpToCluster({
  required String word,
  required List<String> words,
  required Map<String, GlobalKey> clusterKeys,
  required ScrollController controller,
}) async {
  final targetIndex = words.indexOf(word);
  if (targetIndex < 0) return;
  final targetKey = clusterKeys[word];
  if (targetKey == null) return;
  var target = targetKey.currentContext;
  if (!controller.hasClients) return;
  if (target == null) {
    final position = controller.position;
    final ratio = words.length <= 1 ? 0.0 : targetIndex / (words.length - 1);
    controller.jumpTo(
      (position.minScrollExtent +
              (position.maxScrollExtent - position.minScrollExtent) * ratio)
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble(),
    );
    await WidgetsBinding.instance.endOfFrame;
    target = targetKey.currentContext;
    var guard = 0;
    // Overlapping viewports: a 1.5-viewport jump could skip the target item
    // entirely, leaving its GlobalKey unbuilt and ping-ponging around it.
    while (target == null && guard++ < 160 && controller.hasClients) {
      final mounted = <int>[];
      for (var i = 0; i < words.length; i++) {
        if (clusterKeys[words[i]]?.currentContext != null) mounted.add(i);
      }
      if (mounted.isEmpty) break;
      final first = mounted.first;
      final last = mounted.last;
      final position = controller.position;
      final step = position.viewportDimension * 0.75;
      double next = controller.offset;
      if (targetIndex < first) {
        next -= step;
      } else if (targetIndex > last) {
        next += step;
      } else {
        break;
      }
      next = next
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      if ((next - controller.offset).abs() < 1) break;
      controller.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
      target = targetKey.currentContext;
    }
  }
  if (target != null && target.mounted) {
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 260),
      alignment: 0.02,
    );
  }
}

class _ListView extends StatelessWidget {
  const _ListView({
    required this.response,
    required this.app,
    required this.search,
    required this.selection,
    required this.collapsed,
    required this.foldEpoch,
    required this.onToggleFold,
  });

  final LookupResponse response;
  final AppState app;
  final SearchController search;
  final SelectionController selection;
  final bool collapsed;
  final int foldEpoch;
  final VoidCallback onToggleFold;

  @override
  Widget build(BuildContext context) {
    final byDict = <String, List<LookupEntry>>{};
    for (final entry in response.results) {
      (byDict[entry.dictId] ??= <LookupEntry>[]).add(entry);
    }
    final orderedIds = <String>{
      for (final dictionary in app.dictionaries) dictionary.id,
    };
    final ids = [
      ...orderedIds.where(byDict.containsKey),
      ...byDict.keys.where((id) => !orderedIds.contains(id)),
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        if (response.results.isNotEmpty) ...[
          _FoldBar(collapsed: collapsed, onToggle: onToggleFold),
          PitchStrip(app: app, query: response.usedQuery),
        ],
        for (final id in ids)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  byDict[id]!.first.dictName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                for (final entry in byDict[id]!)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: DictionaryCard(
                      key: ValueKey('${entry.dictId}\u0000${entry.key}'),
                      entry: entry,
                      dictionary: _findDictionary(app, entry.dictId),
                      app: app,
                      search: search,
                      selection: selection,
                      collapsed: collapsed,
                      foldEpoch: foldEpoch,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _ClusterHead extends StatelessWidget {
  const _ClusterHead({
    required this.word,
    required this.count,
    required this.dictionaries,
  });

  final String word;
  final int count;
  final int dictionaries;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return Row(
      children: [
        Text(
          word,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w600,
            fontFamilyFallback: [
              'Hiragino Mincho ProN',
              'Yu Mincho',
              'Noto Serif JP',
            ],
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: palette.surfaceHover,
            borderRadius: BorderRadius.circular(TouitsuTokens.radiusFull),
          ),
          child: Text(
            '$count 条 / $dictionaries 部',
            style: TextStyle(fontSize: 11, color: palette.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _NoResult extends StatelessWidget {
  const _NoResult({required this.search, required this.response});

  final SearchController search;
  final LookupResponse response;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 40),
        Icon(Icons.search_off, size: 48, color: palette.textPlaceholder),
        const SizedBox(height: 12),
        Text(
          '未找到「${response.query}」',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        if (response.trimmedFrom != null) ...[
          const SizedBox(height: 6),
          Text(
            '已尝试缩减为「${response.usedQuery}」',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: palette.textSecondary),
          ),
        ],
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (search.app.ui.selectedTags.isNotEmpty)
              OutlinedButton(
                onPressed: () => search.app
                    .updateUi(search.app.ui.copyWith(selectedTags: const []))
                    .then((_) => search.search(response.query, record: false)),
                child: const Text('清除标签过滤'),
              ),
            if (search.app.ui.matchMode != 'full')
              OutlinedButton(
                onPressed: () => search.setMatchMode('full'),
                child: const Text('切换到智能匹配'),
              ),
            if (response.query.length >= 2)
              OutlinedButton(
                onPressed: () => search.search(
                  response.query.substring(0, 2),
                  record: false,
                ),
                child: Text('按前 2 字「${response.query.substring(0, 2)}」查'),
              ),
          ],
        ),
      ],
    );
  }
}

Dictionary? _findDictionary(AppState app, String id) {
  for (final dictionary in app.dictionaries) {
    if (dictionary.id == id) return dictionary;
  }
  return null;
}

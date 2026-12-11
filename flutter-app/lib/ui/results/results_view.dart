import 'package:flutter/material.dart' hide SearchController;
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
  bool _allCollapsed = false;
  int _foldEpoch = 0;

  void _toggleFoldAll() {
    setState(() {
      _allCollapsed = !_allCollapsed;
      _foldEpoch++;
    });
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
    _clusterKeys.removeWhere((key, _) => !words.contains(key));
    return _ClusterView(
      response: response,
      app: app,
      search: search,
      selection: selection,
      clusterKeys: _clusterKeys,
      collapsed: _allCollapsed,
      foldEpoch: _foldEpoch,
      onToggleFold: _toggleFoldAll,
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
    required this.collapsed,
    required this.foldEpoch,
    required this.onToggleFold,
  });

  final LookupResponse response;
  final AppState app;
  final SearchController search;
  final SelectionController selection;
  final Map<String, GlobalKey> clusterKeys;
  final bool collapsed;
  final int foldEpoch;
  final VoidCallback onToggleFold;

  @override
  Widget build(BuildContext context) {
    final clusters = <String, List<LookupEntry>>{};
    for (final entry in response.results) {
      (clusters[entry.key] ??= <LookupEntry>[]).add(entry);
    }
    final showIndex = clusters.length >= 2;
    final collapsed = app.ui.sideIndexCollapsed;
    final list = ListView(
      padding: EdgeInsets.fromLTRB(16, 8, showIndex ? 52 : 16, 96),
      children: [
        if (response.results.isNotEmpty) ...[
          _FoldBar(collapsed: collapsed, onToggle: onToggleFold),
          PitchStrip(app: app, query: response.usedQuery),
        ],
        for (final cluster in clusters.entries)
          KeyedSubtree(
            key: clusterKeys.putIfAbsent(cluster.key, GlobalKey.new),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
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
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
      ],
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
            collapsed: collapsed,
            onToggle: () {
              app.updateUi(app.ui.copyWith(sideIndexCollapsed: !collapsed));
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
    required this.collapsed,
    required this.onToggle,
  });

  final List<String> words;
  final Map<String, GlobalKey> clusterKeys;
  final bool collapsed;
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
                      onTap: () {
                        final target = clusterKeys[word]?.currentContext;
                        if (target != null) {
                          Scrollable.ensureVisible(
                            target,
                            duration: const Duration(milliseconds: 280),
                            alignment: 0.02,
                          );
                        }
                      },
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
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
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

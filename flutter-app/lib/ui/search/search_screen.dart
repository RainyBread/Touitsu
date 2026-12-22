import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart' hide SearchController;
import 'package:provider/provider.dart';

import '../../core/catalog/tags.dart';
import '../../core/models/search_models.dart';
import '../../core/state/ui_state.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../results/results_view.dart';
import '../theme/tokens.dart';
import '../today/today_shelf.dart';
import 'advanced_panel.dart';
import 'candidate_panel.dart';

/// Counts the non-default search filters, mirroring web/app.js activeFilterCount.
int activeFilterCount(UiState ui) {
  var count = ui.selectedTags.length;
  if (ui.matchMode.isNotEmpty && ui.matchMode != 'full') count++;
  if (ui.group.isNotEmpty || ui.dictFilter.isNotEmpty) count++;
  if (!ui.useDeinflect) count++;
  return count;
}

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _text = TextEditingController();
  final FocusNode _focus = FocusNode();
  Timer? _autoTimer;
  bool _advancedOpen = true;
  bool _advancedInitialized = false;
  int _lastFocusRequest = 0;

  @override
  void initState() {
    super.initState();
    final search = context.read<SearchController>();
    _text.text = search.query;
    search.addListener(_syncText);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_advancedInitialized) {
      _advancedInitialized = true;
      final app = context.read<AppState>();
      _advancedOpen = app.ui.advancedOpen ?? false;
    }
  }

  void _syncText() {
    if (!mounted) return;
    final search = context.read<SearchController>();
    if (_lastFocusRequest != search.focusRequest) {
      _lastFocusRequest = search.focusRequest;
      _focus.requestFocus();
    }
    if (_text.text == search.query) return;
    _text.value = TextEditingValue(
      text: search.query,
      selection: TextSelection.collapsed(offset: search.query.length),
    );
  }

  @override
  void dispose() {
    final search = context.read<SearchController>();
    search.removeListener(_syncText);
    _autoTimer?.cancel();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    final search = context.read<SearchController>();
    final app = context.read<AppState>();
    search.scheduleSuggest(value);
    _autoTimer?.cancel();
    if (value.trim().isEmpty) {
      search.clearResults();
      return;
    }
    if (app.ui.autoSearch && value.trim().length >= 2) {
      _autoTimer = Timer(const Duration(milliseconds: 400), () {
        search.search(value, record: false, auto: true);
      });
    }
  }

  void _submit() {
    _autoTimer?.cancel();
    final search = context.read<SearchController>();
    final text = _text.text.trim();
    if (text.isEmpty) return;
    search.dismissSuggestions();
    _focus.unfocus();
    search.search(text, record: true);
  }

  void _pickCandidate(SuggestItem item) {
    _autoTimer?.cancel();
    final search = context.read<SearchController>();
    _text.value = TextEditingValue(
      text: item.key,
      selection: TextSelection.collapsed(offset: item.key.length),
    );
    search.setQuery(item.key);
    search.dismissSuggestions();
    _focus.unfocus();
    search.search(item.key, record: true);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final search = context.watch<SearchController>();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final filterCount = activeFilterCount(app.ui);
    final filterLabel = filterCount > 0 ? '筛选 ($filterCount)' : '筛选';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: palette.page,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final input = TextField(
                    controller: _text,
                    focusNode: _focus,
                    textInputAction: TextInputAction.search,
                    style: const TextStyle(fontSize: 16),
                    decoration: InputDecoration(
                      hintText: '输入单词 / 活用形 / 假名…',
                      suffixIcon: _text.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear, size: 20),
                              onPressed: () {
                                _text.clear();
                                _onChanged('');
                                search.dismissSuggestions();
                              },
                            ),
                    ),
                    onChanged: _onChanged,
                    onSubmitted: (_) => _submit(),
                  );
                  if (constraints.maxWidth < 720) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        input,
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton(
                                onPressed: _submit,
                                child: const Text('查询'),
                              ),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: _showToday,
                              child: const Text('今日词单'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton(
                              onPressed: () => setState(
                                () => _advancedOpen = !_advancedOpen,
                              ),
                              child: Text(filterLabel),
                            ),
                          ],
                        ),
                      ],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: input),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: _submit, child: const Text('查询')),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _showToday,
                        child: const Text('今日词单'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () =>
                            setState(() => _advancedOpen = !_advancedOpen),
                        child: Text(filterLabel),
                      ),
                    ],
                  );
                },
              ),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: math.min(
                    MediaQuery.sizeOf(context).height * 0.34,
                    280,
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Keep the console reachable even while automatic
                      // lookup is showing suggestions; previously the
                      // `suggestions.isEmpty` guard made the 高级 button a
                      // no-op in exactly that state.
                      if (_advancedOpen) ...[
                        const SizedBox(height: 8),
                        const AdvancedPanel(),
                      ],
                      if (app.ui.selectedTags.isNotEmpty &&
                          search.suggestions.isEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 34,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            children: [
                              Center(
                                child: Text(
                                  '已选标签',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                              for (final tag in app.ui.selectedTags) ...[
                                const SizedBox(width: 6),
                                ActionChip(
                                  label: Text(
                                    '${displayFor(tag).label} ×',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () => search.selectTag(tag),
                                ),
                              ],
                              const SizedBox(width: 6),
                              TextButton(
                                onPressed: () => search.clearTags(),
                                child: const Text('清空'),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (app.ui.recents.isNotEmpty &&
                          search.suggestions.isEmpty) ...[
                        const SizedBox(height: 8),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              Center(
                                child: Text(
                                  '最近查询',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: palette.textSecondary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              for (final recent in app.ui.recents)
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ActionChip(
                                    label: Text(recent),
                                    onPressed: () {
                                      _text.text = recent;
                                      search.search(recent, record: true);
                                    },
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                      if (search.history.isNotEmpty &&
                          search.suggestions.isEmpty)
                        SizedBox(
                          height: 34,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: search.history.length,
                            separatorBuilder: (_, _) => Center(
                              child: Text(
                                '›',
                                style: TextStyle(
                                  color: palette.textPlaceholder,
                                ),
                              ),
                            ),
                            itemBuilder: (context, index) {
                              final current = index == search.historyIndex;
                              return TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  minimumSize: const Size(32, 30),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  foregroundColor: current
                                      ? palette.brand
                                      : palette.textSecondary,
                                ),
                                onPressed: current
                                    ? null
                                    : () => search.jumpToHistory(index),
                                child: Text(
                                  search.history[index],
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: current
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (search.searching)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: LinearProgressIndicator(minHeight: 2),
          ),
        if (app.job?.running == true)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    app.job!.percent == null
                        ? app.job!.label
                        : '${app.job!.label} ${(app.job!.percent! * 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (search.status != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
            child: Text(
              search.status!,
              style: TextStyle(fontSize: 12, color: palette.textSecondary),
            ),
          ),
        if (search.contentIndexMissing.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '正文索引未建立：${search.contentIndexMissing.map((d) => d.name).join('、')}',
                    style: TextStyle(fontSize: 12, color: palette.warning),
                  ),
                ),
                TextButton(
                  onPressed: app.maintenanceBusy
                      ? null
                      : () => search.buildContentIndexes(),
                  child: const Text('建立正文索引'),
                ),
              ],
            ),
          ),
        Expanded(
          child: app.ui.inlineSuggest
              ? Column(
                  children: [
                    if (search.suggestions.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                        child: CandidatePanel(
                          items: search.suggestions,
                          onPick: _pickCandidate,
                          expanded: app.ui.suggestExpanded,
                          onToggle: () => app.updateUi(
                            app.ui.copyWith(
                              suggestExpanded: !app.ui.suggestExpanded,
                            ),
                          ),
                          maxHeight: math.min(
                            320,
                            MediaQuery.sizeOf(context).height * 0.32,
                          ),
                        ),
                      ),
                    const Expanded(child: ResultsView()),
                  ],
                )
              : LayoutBuilder(
                  builder: (context, constraints) => Stack(
                    children: [
                      const ResultsView(),
                      if (search.suggestions.isNotEmpty)
                        Positioned(
                          top: 8,
                          left: 16,
                          right: 16,
                          child: CandidatePanel(
                            items: search.suggestions,
                            onPick: _pickCandidate,
                            expanded: app.ui.suggestExpanded,
                            onToggle: () => app.updateUi(
                              app.ui.copyWith(
                                suggestExpanded: !app.ui.suggestExpanded,
                              ),
                            ),
                            maxHeight: math.max(
                              80,
                              math.min(320, constraints.maxHeight - 16),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
        Container(
          height: 48,
          decoration: BoxDecoration(
            color: palette.surface,
            border: Border(top: BorderSide(color: palette.border)),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: search.canBack ? search.back : null,
                tooltip: search.previousWord == null
                    ? '上一条'
                    : '上一条：${search.previousWord}',
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                onPressed: search.canForward ? search.forward : null,
                tooltip: search.nextWord == null
                    ? '下一条'
                    : '下一条：${search.nextWord}',
                icon: const Icon(Icons.arrow_forward),
              ),
              const Spacer(),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(value: 'list', label: Text('列表')),
                  ButtonSegment(value: 'cluster', label: Text('并置')),
                ],
                selected: {app.ui.resultView},
                onSelectionChanged: (value) {
                  app.updateUi(app.ui.copyWith(resultView: value.first));
                },
              ),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ],
    );
  }

  void _showToday() {
    final app = context.read<AppState>();
    final search = context.read<SearchController>();
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final screen = MediaQuery.sizeOf(dialogContext);
        return Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.min(1100, screen.width - 32),
              maxHeight: math.min(900, screen.height - 48),
            ),
            child: TodayShelf(
              app: app,
              search: search,
              onClose: () => Navigator.of(dialogContext).pop(),
              onWordTap: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        );
      },
    );
  }
}

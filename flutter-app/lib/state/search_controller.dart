import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/index/content_index.dart';
import '../core/japanese/batch.dart';
import '../core/japanese/normalize.dart';
import '../core/models/dictionary.dart';
import '../core/models/search_models.dart';
import '../core/state/ui_state.dart';
import 'app_state.dart';

class SearchController extends ChangeNotifier {
  SearchController(this.app);

  final AppState app;

  String query = '';
  List<SuggestItem> suggestions = const [];
  LookupResponse? response;
  bool searching = false;
  bool suggesting = false;
  String? status;
  bool trimUsed = false;
  String? tokenSource;
  List<Dictionary> contentIndexMissing = const [];

  List<String> history = const [];
  int historyIndex = -1;
  List<String> batchWords = const [];
  int batchIndex = 0;
  int _searchSeq = 0;
  int _suggestSeq = 0;
  int focusRequest = 0;
  Timer? _suggestTimer;

  /// Asks the mounted SearchScreen to focus its query field (keyboard `/`).
  void requestSearchFocus() {
    focusRequest++;
    notifyListeners();
  }

  List<Dictionary> get filteredDictionaries {
    final selected = app.ui.selectedTags;
    final scope = app.ui.group;
    return [
      for (final dictionary in app.dictionaries)
        if (dictionary.enabled &&
            dictionary.available &&
            (selected.isEmpty || dictionary.tags.any(selected.contains)) &&
            _scopeMatches(dictionary, scope))
          dictionary,
    ];
  }

  bool _scopeMatches(Dictionary dictionary, String scope) {
    if (scope.isEmpty) return true;
    if (scope.startsWith('group:')) {
      return dictionary.groups.contains(scope.substring(6));
    }
    if (scope.startsWith('dict:')) {
      return dictionary.id == scope.substring(5);
    }
    return true;
  }

  void setQuery(String value) {
    if (query == value) return;
    query = value;
    notifyListeners();
  }

  void scheduleSuggest(String value) {
    setQuery(value);
    _suggestTimer?.cancel();
    if (value.trim().isEmpty) {
      suggestions = const [];
      suggesting = false;
      notifyListeners();
      return;
    }
    _suggestTimer = Timer(const Duration(milliseconds: 250), () {
      unawaited(fetchSuggest(value));
    });
  }

  Future<void> fetchSuggest([String? value]) async {
    final q = (value ?? query).trim();
    if (q.isEmpty) {
      suggestions = const [];
      notifyListeners();
      return;
    }
    final seq = ++_suggestSeq;
    suggesting = true;
    notifyListeners();
    try {
      final items = await app.lookup.suggest(
        query: q,
        dictionaries: filteredDictionaries,
        limit: 20,
      );
      if (seq != _suggestSeq || q != query.trim()) return;
      if (app.config.coverageEnabled && items.isNotEmpty) {
        final coverage = app.coverageFor([for (final item in items) item.key]);
        suggestions = [
          for (final item in items)
            SuggestItem(
              key: item.key,
              kind: item.kind,
              trace: item.trace,
              dictName: item.dictName,
              dictId: item.dictId,
              dictCount: item.dictCount,
              priority: item.priority,
              coverage: coverage[normKey(item.key)] ?? 0,
              totalDictionaries: filteredDictionaries.length,
            ),
        ];
      } else {
        suggestions = items;
      }
    } catch (_) {
      if (seq == _suggestSeq) suggestions = const [];
    } finally {
      if (seq == _suggestSeq) {
        suggesting = false;
        notifyListeners();
      }
    }
  }

  Future<void> search(
    String value, {
    bool record = true,
    bool trim = false,
    bool auto = false,
  }) async {
    final q = value.trim();
    if (q.isEmpty) {
      response = null;
      status = null;
      searching = false;
      notifyListeners();
      return;
    }
    query = q;
    if (record) {
      batchWords = const [];
      batchIndex = 0;
    } else if (batchWords.isNotEmpty && !batchWords.contains(q)) {
      batchWords = const [];
      batchIndex = 0;
    }
    final seq = ++_searchSeq;
    searching = true;
    status = auto ? '自动查询中…' : null;
    notifyListeners();
    if (app.ui.matchMode == 'content') {
      await _searchContent(q, seq, record: record, auto: auto);
      return;
    }
    contentIndexMissing = const [];
    List<String>? tokens;
    String? source;
    if (trim) {
      if (app.mecabReady && app.mecab != null) {
        try {
          final parsed = await app.mecab!.tokenize(q);
          tokens = app.mecab!.shortUnits(parsed);
          source = 'unidic';
        } catch (_) {
          tokens = null;
        }
      }
      if (tokens == null) {
        tokens = q.split('');
        source = 'fallback';
      }
    }
    try {
      final result = await app.lookup.lookup(
        query: q,
        dictionaries: filteredDictionaries,
        mode: _modeFor(app.ui.matchMode),
        useDeinflect: app.ui.useDeinflect,
        trim: trim,
        trimTokens: tokens,
        tokenSource: source,
      );
      if (seq != _searchSeq) return;
      response = result;
      trimUsed = result.trimmedFrom != null;
      tokenSource = result.tokenSource;
      status = _statusFor(result, auto);
      if (result.results.isEmpty &&
          record &&
          !auto &&
          !trim &&
          result.missingIndex.isEmpty) {
        final parsed = parseBatch(q);
        if (parsed.singleQuoted && parsed.words.length == 1) {
          await search(parsed.words.first, record: true);
          return;
        }
        if (parsed.words.length >= 2 && !parsed.overLimit) {
          searching = false;
          notifyListeners();
          await startBatch(parsed.words);
          return;
        }
        if (parsed.overLimit) {
          status = '检测到 ${parsed.words.length} 个词，超过 10 个上限，请分批';
        }
      } else if (batchWords.contains(q)) {
        status = _withBatchStatus(status ?? '', q, result.results.isEmpty);
      }
      searching = false;
      notifyListeners();
      if (result.missingIndex.isNotEmpty) {
        unawaited(_rebuildMissing(result, q, trim, auto));
      }
      if (record && !auto && result.results.isNotEmpty) {
        _record(q, result.usedQuery);
      }
    } catch (error) {
      if (seq != _searchSeq) return;
      searching = false;
      status = '查询失败：$error';
      notifyListeners();
    }
  }

  Future<void> _searchContent(
    String q,
    int seq, {
    required bool record,
    required bool auto,
  }) async {
    final results = <LookupEntry>[];
    final errors = <LookupError>[];
    final missing = <Dictionary>[];
    for (final dictionary in filteredDictionaries) {
      try {
        final hits = await searchContentIndex(
          mdxPath: dictionary.mdxPath,
          indexDir: app.paths.indexDir,
          query: q,
          limit: 5,
        );
        for (final hit in hits.items) {
          results.add(
            LookupEntry(
              dictId: dictionary.id,
              dictName: dictionary.name,
              tags: dictionary.tags,
              key: hit.key,
              snippet: hit.snippet.replaceAll(RegExp(r'</?mark>'), ''),
              contentSnippet: hit.snippet,
            ),
          );
        }
      } on ContentIndexMissing {
        missing.add(dictionary);
      } catch (error) {
        errors.add(LookupError(dictionary.id, dictionary.name, '$error'));
      }
    }
    if (seq != _searchSeq) return;
    final response = LookupResponse(
      query: q,
      usedQuery: q,
      results: results,
      tried: [q],
      errors: errors,
    );
    this.response = response;
    contentIndexMissing = missing;
    searching = false;
    status = results.isEmpty
        ? (missing.isNotEmpty
              ? '正文索引未建立：${missing.map((d) => d.name).join('、')}'
              : '正文未找到「$q」')
        : '正文命中 ${results.length} 条，来自 ${results.map((r) => r.dictId).toSet().length} 部词典';
    notifyListeners();
    if (record && !auto && results.isNotEmpty) {
      _record(q, q);
    }
  }

  Future<void> buildContentIndexes() async {
    await app.buildAllContentIndexes();
    if (query.trim().isNotEmpty) {
      await search(query, record: false);
    }
  }

  Future<void> _rebuildMissing(
    LookupResponse result,
    String q,
    bool trim,
    bool auto,
  ) async {
    final ids = {for (final missing in result.missingIndex) missing.dictId};
    final targets = [
      for (final dictionary in app.dictionaries)
        if (ids.contains(dictionary.id)) dictionary,
    ];
    if (targets.isEmpty) return;
    status = '正在建立缺失索引（${targets.length} 部词典）…';
    notifyListeners();
    await app.buildKeyIndexes(targets);
    if (query != q) return;
    await search(q, record: false, trim: trim, auto: auto);
  }

  String _statusFor(LookupResponse result, bool auto) {
    if (result.results.isEmpty) {
      if (result.missingIndex.isNotEmpty) {
        return '有 ${result.missingIndex.length} 部词典正在建立索引，请稍后重试';
      }
      return result.query == result.usedQuery
          ? '未找到「${result.query}」'
          : '未找到「${result.query}」（已尝试「${result.usedQuery}」）';
    }
    final dictCount = {for (final entry in result.results) entry.dictId}.length;
    final buffer = StringBuffer(
      '共 ${result.results.length} 条结果，来自 $dictCount 部词典',
    );
    if (result.trimmedFrom != null) {
      buffer.write('；已按短单位缩减为「${result.usedQuery}」');
    }
    if (result.errors.isNotEmpty) {
      buffer.write('；${result.errors.length} 部词典出错');
    }
    if (auto) buffer.write('（自动查询）');
    return buffer.toString();
  }

  SearchMode _modeFor(String mode) {
    return switch (mode) {
      'prefix' => SearchMode.prefix,
      'suffix' => SearchMode.suffix,
      'content' => SearchMode.content,
      _ => SearchMode.full,
    };
  }

  Future<void> startBatch(List<String> words) async {
    if (words.length < 2) return;
    batchWords = words;
    batchIndex = 0;
    _pushHistoryMany(words);
    notifyListeners();
    await search(words.first, record: false);
    unawaited(
      app.updateUi(
        app.ui.copyWith(
          recents: UiState.pushRecent(app.ui.recents, words.first),
        ),
      ),
    );
  }

  void _pushHistoryMany(List<String> words) {
    final stack = history.take(historyIndex + 1).toList();
    final first = stack.length;
    stack.addAll(words);
    var dropped = 0;
    if (stack.length > 50) {
      dropped = stack.length - 50;
      stack.removeRange(0, dropped);
    }
    history = stack;
    historyIndex = first - dropped;
    if (historyIndex < 0) historyIndex = 0;
  }

  String _withBatchStatus(String base, String q, bool missing) {
    final index = batchWords.indexOf(q);
    if (index < 0) return base;
    batchIndex = index;
    final head = '连续查词 ${index + 1}/${batchWords.length}「$q」';
    if (missing) {
      if (index >= batchWords.length - 1) {
        return '$head 未找到；本批结束，按 ← 回看';
      }
      return '$head 未找到；按 → 查看「${batchWords[index + 1]}」';
    }
    return base.isEmpty ? head : '$head · $base';
  }

  void _record(String original, String used) {
    final word = used.isEmpty ? original : used;
    final stack = history.take(historyIndex + 1).toList();
    if (stack.isEmpty || stack.last != word) {
      stack.add(word);
      if (stack.length > 50) stack.removeAt(0);
    }
    history = stack;
    historyIndex = stack.length - 1;
    final recents = UiState.pushRecent(app.ui.recents, word);
    unawaited(app.updateUi(app.ui.copyWith(recents: recents)));
    notifyListeners();
  }

  Future<void> jumpToHistory(int index) async {
    if (index < 0 || index >= history.length) return;
    historyIndex = index;
    await search(history[index], record: false);
  }

  void clearResults() {
    response = null;
    status = null;
    trimUsed = false;
    notifyListeners();
  }

  void dismissSuggestions() {
    if (suggestions.isEmpty) return;
    suggestions = const [];
    notifyListeners();
  }

  Future<void> back() async {
    if (historyIndex <= 0) return;
    historyIndex--;
    await search(history[historyIndex], record: false);
  }

  Future<void> forward() async {
    if (historyIndex >= history.length - 1) return;
    historyIndex++;
    await search(history[historyIndex], record: false);
  }

  bool get canBack => historyIndex > 0;
  bool get canForward => historyIndex < history.length - 1;

  String? get previousWord =>
      historyIndex > 0 ? history[historyIndex - 1] : null;
  String? get nextWord =>
      historyIndex < history.length - 1 ? history[historyIndex + 1] : null;

  Future<void> selectTag(String tag) async {
    final mode = app.ui.tagSelectMode;
    var tags = List<String>.of(app.ui.selectedTags);
    if (mode == 'single') {
      tags = tags.contains(tag) ? <String>[] : [tag];
    } else if (tags.contains(tag)) {
      tags.remove(tag);
    } else {
      tags.add(tag);
    }
    await app.updateUi(app.ui.copyWith(selectedTags: tags));
    suggestions = const [];
    if (query.trim().isNotEmpty) {
      await search(query, record: false);
    }
  }

  Future<void> setTagMode(String mode) async {
    await app.updateUi(
      app.ui.copyWith(
        tagSelectMode: mode,
        selectedTags: mode == 'single'
            ? app.ui.selectedTags.take(1).toList()
            : app.ui.selectedTags,
      ),
    );
  }

  /// Select all known tags (the web 全选 action). Single-select mode keeps
  /// only the first tag so the mode invariant is preserved.
  Future<void> selectAllTags() async {
    final all = app.allTags;
    final tags = app.ui.tagSelectMode == 'single'
        ? (all.isEmpty ? <String>[] : [all.first])
        : all;
    await app.updateUi(app.ui.copyWith(selectedTags: tags));
    suggestions = const [];
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  /// Invert the current tag selection (multi-select only).
  Future<void> invertTags() async {
    if (app.ui.tagSelectMode == 'single') return;
    final tags = <String>[
      for (final tag in app.allTags)
        if (!app.ui.selectedTags.contains(tag)) tag,
    ];
    await app.updateUi(app.ui.copyWith(selectedTags: tags));
    suggestions = const [];
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  Future<void> clearTags() async {
    if (app.ui.selectedTags.isEmpty) return;
    await app.updateUi(app.ui.copyWith(selectedTags: <String>[]));
    suggestions = const [];
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  Future<void> resetMatchMode() => setMatchMode('full');

  Future<void> setMatchMode(String mode) async {
    await app.updateUi(app.ui.copyWith(matchMode: mode));
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  Future<void> setUseDeinflect(bool enabled) async {
    await app.updateUi(app.ui.copyWith(useDeinflect: enabled));
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  Future<void> setScope(String scope) async {
    await app.updateUi(app.ui.copyWith(group: scope));
    if (query.trim().isNotEmpty) await search(query, record: false);
  }

  /// Batch parse for the continuous-lookup trigger.
  BatchParse parseBatchFor(String value) => parseBatch(value);

  @override
  void dispose() {
    _suggestTimer?.cancel();
    super.dispose();
  }
}

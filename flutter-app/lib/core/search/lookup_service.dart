import 'dart:collection';
import 'dart:io';

import '../index/key_index.dart';
import '../japanese/japanese.dart';
import '../mdict/mdict_reader.dart';
import '../models/dictionary.dart';
import '../models/search_models.dart';
import '../text/html_text.dart';

/// Headword search over the enabled dictionaries' SQLite indexes.
///
/// The service is deliberately stateless with respect to UI: callers pass the
/// already filtered dictionary list. Index files must exist; missing/stale
/// indexes are reported so the controller can queue a build and rerun.
class LookupService {
  LookupService({required this.indexDir});

  final String indexDir;

  final LinkedHashMap<String, MdictReader> _readers = LinkedHashMap();
  static const int _readerCacheFloor = 40;
  int _readerCacheSize = _readerCacheFloor;

  int get readerCacheCapacity => _readerCacheSize;

  /// Keep the LRU large enough for every enabled dictionary (plus working
  /// headroom), mirroring the web backend's dynamic reader cache. A fixed 40
  /// thrashes when the user enables more than 40 dictionaries: each sequential
  /// lookup evicts readers that are needed again on the very next query.
  void ensureReaderCacheCapacity(int dictionaryCount) {
    final wanted = dictionaryCount + 8;
    if (wanted > _readerCacheSize) _readerCacheSize = wanted;
  }

  Future<LookupResponse> lookup({
    required String query,
    required List<Dictionary> dictionaries,
    SearchMode mode = SearchMode.full,
    bool useDeinflect = true,
    bool trim = false,
    List<String>? trimTokens,
    String? tokenSource,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const LookupResponse(
        query: '',
        usedQuery: '',
        results: [],
        tried: [],
      );
    }
    ensureReaderCacheCapacity(dictionaries.length);
    if (trim) {
      final attempts = trimCandidates(q, trimTokens ?? const []);
      LookupResponse? last;
      for (final attempt in attempts) {
        final response = await _lookupOnce(
          query: attempt,
          dictionaries: dictionaries,
          mode: mode,
          useDeinflect: useDeinflect,
        );
        last = response;
        if (response.results.isNotEmpty) {
          return LookupResponse(
            query: q,
            usedQuery: attempt,
            trimmedFrom: attempt == q ? null : q,
            trimAttempts: attempts,
            tokenSource: tokenSource,
            tried: response.tried,
            results: response.results,
            errors: response.errors,
            missingIndex: response.missingIndex,
          );
        }
      }
      final fallback =
          last ??
          await _lookupOnce(
            query: q,
            dictionaries: dictionaries,
            mode: mode,
            useDeinflect: useDeinflect,
          );
      return LookupResponse(
        query: q,
        usedQuery: q,
        trimAttempts: attempts,
        tokenSource: tokenSource,
        tried: fallback.tried,
        results: fallback.results,
        errors: fallback.errors,
        missingIndex: fallback.missingIndex,
      );
    }
    return _lookupOnce(
      query: q,
      dictionaries: dictionaries,
      mode: mode,
      useDeinflect: useDeinflect,
    );
  }

  Future<LookupResponse> _lookupOnce({
    required String query,
    required List<Dictionary> dictionaries,
    required SearchMode mode,
    required bool useDeinflect,
  }) async {
    final results = <LookupEntry>[];
    final errors = <LookupError>[];
    final missing = <MissingIndex>[];
    final tried = <String>[query];
    final deinflectCandidates = mode == SearchMode.full && useDeinflect
        ? deinflect(query).skip(1)
        : const <DeinflectCandidate>[];
    for (final dictionary in dictionaries) {
      final indexPath = keyIndexPath(indexDir, dictionary.mdxPath);
      if (!File(indexPath).existsSync()) {
        missing.add(MissingIndex(dictionary.id, dictionary.name));
        continue;
      }
      KeyIndexReader? index;
      try {
        index = KeyIndexReader.open(indexPath);
        final entries = mode == SearchMode.prefix
            ? await _entriesForKeys(
                dictionary,
                index,
                index.prefixKeys(query, limit: 20),
                null,
              )
            : mode == SearchMode.suffix
            ? await _entriesForKeys(
                dictionary,
                index,
                index.suffixKeys(query, limit: 20),
                null,
              )
            : await _exactEntries(
                dictionary,
                index,
                query,
                deinflectCandidates,
                tried,
              );
        results.addAll(entries);
      } catch (error) {
        errors.add(LookupError(dictionary.id, dictionary.name, '$error'));
      } finally {
        index?.close();
      }
    }
    return LookupResponse(
      query: query,
      usedQuery: query,
      results: results,
      tried: tried,
      errors: errors,
      missingIndex: missing,
    );
  }

  Future<List<LookupEntry>> _exactEntries(
    Dictionary dictionary,
    KeyIndexReader index,
    String query,
    Iterable<DeinflectCandidate> deinflectCandidates,
    List<String> tried,
  ) async {
    final keys = <String>[];
    void addKeys(Iterable<String> values) {
      for (final key in values) {
        if (!keys.contains(key)) keys.add(key);
      }
    }

    addKeys(index.exactKeys(query));
    addKeys(index.readingMatches(normKey(query)));
    MatchedVia? matchedVia;
    if (keys.isEmpty) {
      for (final candidate in deinflectCandidates) {
        final candidateKeys = <String>[
          ...index.exactKeys(candidate.word),
          ...index.readingMatches(normKey(candidate.word)),
        ];
        if (candidateKeys.isEmpty) continue;
        addKeys(candidateKeys);
        matchedVia = MatchedVia(candidate.word, candidate.trace);
        if (!tried.contains(candidate.word)) tried.add(candidate.word);
        break;
      }
    }
    return _entriesForKeys(dictionary, index, keys, matchedVia);
  }

  Future<List<LookupEntry>> _entriesForKeys(
    Dictionary dictionary,
    KeyIndexReader index,
    Iterable<String> keys,
    MatchedVia? matchedVia,
  ) async {
    final out = <LookupEntry>[];
    for (final key in keys) {
      final payloads = await _payloads(index, dictionary, key);
      if (payloads.isEmpty) continue;
      out.add(
        LookupEntry(
          dictId: dictionary.id,
          dictName: dictionary.name,
          tags: dictionary.tags,
          key: key,
          snippet: snippetFor(htmlToText(payloads.join('\n')), key),
          matchedVia: matchedVia,
        ),
      );
    }
    return out;
  }

  /// All HTML payloads for a key, with `@@@LINK=` aliases resolved.
  Future<List<String>> payloadsFor(Dictionary dictionary, String key) async {
    final indexPath = keyIndexPath(indexDir, dictionary.mdxPath);
    if (!File(indexPath).existsSync()) return const [];
    final index = KeyIndexReader.open(indexPath);
    try {
      return await _payloads(index, dictionary, key);
    } finally {
      index.close();
    }
  }

  Future<List<String>> _payloads(
    KeyIndexReader index,
    Dictionary dictionary,
    String key,
  ) async {
    final spans = index.spansForKey(key);
    if (spans.isEmpty) return const [];
    final reader = await _readerFor(dictionary.mdxPath);
    final out = <String>[];
    for (final span in spans) {
      var text = reader.header.encoding
          .decode(reader.readRecord(span.recordStart, span.recordEnd))
          .replaceAll('\x00', '');
      text = _resolveAlias(reader, index, text, key, 0);
      out.add(text);
    }
    return out;
  }

  String _resolveAlias(
    MdictReader reader,
    KeyIndexReader index,
    String html,
    String key,
    int depth,
  ) {
    final trimmed = html.replaceAll('\x00', '').trim();
    if (depth >= 5 || !trimmed.startsWith('@@@LINK=')) return trimmed;
    final target = trimmed
        .substring('@@@LINK='.length)
        .replaceAll('\x00', '')
        .trim();
    if (target.isEmpty) return trimmed;
    final spans = index.spansForKey(target);
    if (spans.isEmpty) return html;
    final span = spans.first;
    final next = reader.header.encoding.decode(
      reader.readRecord(span.recordStart, span.recordEnd),
    );
    return _resolveAlias(reader, index, next, target, depth + 1);
  }

  Future<MdictReader> _readerFor(String mdxPath) async {
    final cached = _readers.remove(mdxPath);
    if (cached != null) {
      _readers[mdxPath] = cached;
      return cached;
    }
    final reader = MdictReader(mdxPath);
    await reader.open(readKeys: false);
    _readers[mdxPath] = reader;
    if (_readers.length > _readerCacheSize) {
      final oldest = _readers.keys.first;
      final evicted = _readers.remove(oldest);
      await evicted?.close();
    }
    return reader;
  }

  Future<List<SuggestItem>> suggest({
    required String query,
    required List<Dictionary> dictionaries,
    int limit = 20,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    ensureReaderCacheCapacity(dictionaries.length);
    final qNorm = normKey(q);
    final candidates = deinflect(q).skip(1).toList();
    final merged = <String, _MutableSuggest>{};
    for (final dictionary in dictionaries) {
      final indexPath = keyIndexPath(indexDir, dictionary.mdxPath);
      if (!File(indexPath).existsSync()) continue;
      KeyIndexReader? index;
      try {
        index = KeyIndexReader.open(indexPath);
        for (final key in index.exactKeys(q, limit: 8)) {
          _mergeSuggest(merged, key, SuggestKind.exact, const [], dictionary);
        }
        for (final key in index.readingMatches(qNorm)) {
          _mergeSuggest(merged, key, SuggestKind.reading, const [], dictionary);
        }
        for (final key in index.readingPrefixMatches(qNorm)) {
          _mergeSuggest(merged, key, SuggestKind.reading, const [], dictionary);
        }
        if (candidates.isNotEmpty) {
          final words = [for (final candidate in candidates) candidate.word];
          final keys = index.exactKeysMany(
            words,
            limit: words.length * 8 > 200 ? words.length * 8 : 200,
          );
          for (final key in keys) {
            final keyNorm = normKey(key);
            DeinflectCandidate? matched;
            for (final candidate in candidates) {
              if (normKey(candidate.word) == keyNorm) {
                matched = candidate;
                break;
              }
            }
            if (matched == null) continue;
            _mergeSuggest(
              merged,
              key,
              SuggestKind.deinflect,
              matched.trace,
              dictionary,
            );
          }
        }
        for (final key in index.prefixKeys(q, limit: 8)) {
          _mergeSuggest(merged, key, SuggestKind.prefix, const [], dictionary);
        }
      } catch (_) {
        // A broken dictionary must not hide candidates from the others.
      } finally {
        index?.close();
      }
    }
    final items = [for (final item in merged.values) item.freeze()];
    items.sort((a, b) {
      var c = a.kindRank.compareTo(b.kindRank);
      if (c != 0) return c;
      c = a.key.length.compareTo(b.key.length);
      if (c != 0) return c;
      c = a.priority.compareTo(b.priority);
      if (c != 0) return c;
      return a.key.compareTo(b.key);
    });
    return items.take(limit).toList();
  }

  void _mergeSuggest(
    Map<String, _MutableSuggest> merged,
    String key,
    SuggestKind kind,
    List<String> trace,
    Dictionary dictionary,
  ) {
    final existing = merged[key];
    if (existing == null) {
      merged[key] = _MutableSuggest(
        key: key,
        kind: kind,
        trace: trace,
        dictName: dictionary.name,
        dictId: dictionary.id,
        priority: dictionary.priority,
        dictIds: {dictionary.id},
      );
      return;
    }
    existing.dictIds.add(dictionary.id);
    if (kind.index < existing.kind.index) {
      existing
        ..kind = kind
        ..trace = trace
        ..dictName = dictionary.name;
    }
  }

  Future<PeekResult> peek({
    required String query,
    required List<Dictionary> dictionaries,
    int limit = 220,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return const PeekResult(query: '', found: false, results: []);
    }
    ensureReaderCacheCapacity(dictionaries.length);
    final qNorm = normKey(q);
    final results = <PeekEntry>[];
    for (final dictionary in dictionaries) {
      if (results.length >= 30) break;
      final indexPath = keyIndexPath(indexDir, dictionary.mdxPath);
      if (!File(indexPath).existsSync()) continue;
      KeyIndexReader? index;
      try {
        index = KeyIndexReader.open(indexPath);
        final keys = <String>[
          ...index.exactKeys(q, limit: 4),
          ...index.readingMatches(qNorm, limit: 4),
        ];
        if (keys.isEmpty) continue;
        final key = keys.first;
        final payloads = await _payloads(index, dictionary, key);
        if (payloads.isEmpty) continue;
        results.add(
          PeekEntry(
            key: key,
            dictId: dictionary.id,
            dictName: dictionary.name,
            tags: dictionary.tags,
            snippet: snippetFor(
              htmlToText(payloads.join('\n'), maxChars: limit),
              q,
            ),
          ),
        );
      } catch (_) {
        // Skip broken dictionaries.
      } finally {
        index?.close();
      }
    }
    if (results.isEmpty) {
      return PeekResult(query: q, found: false, results: const []);
    }
    final chosen = _pickDefault(dictionaries, results);
    return PeekResult(
      query: q,
      found: true,
      key: chosen.key,
      dictId: chosen.dictId,
      dictName: chosen.dictName,
      tags: chosen.tags,
      snippet: chosen.snippet,
      defaultDictId: chosen.dictId,
      results: results,
    );
  }

  PeekEntry _pickDefault(
    List<Dictionary> dictionaries,
    List<PeekEntry> results,
  ) {
    final priorityById = {
      for (final dictionary in dictionaries) dictionary.id: dictionary.priority,
    };
    var best = results.first;
    var bestRank = _peekRank(best.tags);
    var bestPriority = priorityById[best.dictId] ?? 0;
    for (final entry in results.skip(1)) {
      final rank = _peekRank(entry.tags);
      final priority = priorityById[entry.dictId] ?? 0;
      if (rank < bestRank || (rank == bestRank && priority < bestPriority)) {
        best = entry;
        bestRank = rank;
        bestPriority = priority;
      }
    }
    return best;
  }

  int _peekRank(List<String> tags) {
    if (tags.contains('ja_zh') || tags.contains('dual')) return 0;
    if (tags.contains('ja_ja') && !tags.contains('pitch')) return 1;
    if (tags.contains('zh_ja') ||
        tags.contains('kanji') ||
        tags.contains('etymology') ||
        tags.contains('other')) {
      return 2;
    }
    if (tags.contains('grammar')) return 3;
    if (tags.contains('thesaurus')) return 4;
    if (tags.contains('pitch')) return 5;
    return 6;
  }

  Future<void> dispose() async {
    for (final reader in _readers.values) {
      await reader.close();
    }
    _readers.clear();
  }
}

class _MutableSuggest {
  _MutableSuggest({
    required this.key,
    required this.kind,
    required this.trace,
    required this.dictName,
    required this.dictId,
    required this.priority,
    required this.dictIds,
  });

  final String key;
  SuggestKind kind;
  List<String> trace;
  String dictName;
  final String dictId;
  final int priority;
  final Set<String> dictIds;

  SuggestItem freeze() => SuggestItem(
    key: key,
    kind: kind,
    trace: trace,
    dictName: dictName,
    dictId: dictId,
    priority: priority,
    dictCount: dictIds.length,
  );
}

enum SearchMode { full, prefix, suffix, content }

enum SuggestKind { exact, reading, deinflect, prefix }

class MatchedVia {
  const MatchedVia(this.word, this.trace);
  final String word;
  final List<String> trace;
}

class LookupEntry {
  const LookupEntry({
    required this.dictId,
    required this.dictName,
    required this.tags,
    required this.key,
    required this.snippet,
    this.matchedVia,
    this.contentSnippet,
  });

  final String dictId;
  final String dictName;
  final List<String> tags;
  final String key;
  final String snippet;
  final MatchedVia? matchedVia;

  /// HTML-escaped snippet with `<mark>…</mark>` from content-body search.
  final String? contentSnippet;
}

class LookupError {
  const LookupError(this.dictId, this.name, this.message);
  final String dictId;
  final String name;
  final String message;
}

class MissingIndex {
  const MissingIndex(this.dictId, this.name);
  final String dictId;
  final String name;
}

class LookupResponse {
  const LookupResponse({
    required this.query,
    required this.usedQuery,
    required this.results,
    required this.tried,
    this.trimmedFrom,
    this.trimAttempts = const [],
    this.tokenSource,
    this.errors = const [],
    this.missingIndex = const [],
  });

  final String query;
  final String usedQuery;
  final String? trimmedFrom;
  final List<String> trimAttempts;
  final String? tokenSource;
  final List<String> tried;
  final List<LookupEntry> results;
  final List<LookupError> errors;
  final List<MissingIndex> missingIndex;

  bool get isEmpty => results.isEmpty;

  LookupResponse copyWith({
    String? usedQuery,
    String? trimmedFrom,
    List<String>? trimAttempts,
    String? tokenSource,
    List<String>? tried,
    List<LookupEntry>? results,
    List<LookupError>? errors,
    List<MissingIndex>? missingIndex,
  }) {
    return LookupResponse(
      query: query,
      usedQuery: usedQuery ?? this.usedQuery,
      trimmedFrom: trimmedFrom ?? this.trimmedFrom,
      trimAttempts: trimAttempts ?? this.trimAttempts,
      tokenSource: tokenSource ?? this.tokenSource,
      tried: tried ?? this.tried,
      results: results ?? this.results,
      errors: errors ?? this.errors,
      missingIndex: missingIndex ?? this.missingIndex,
    );
  }
}

class SuggestItem {
  const SuggestItem({
    required this.key,
    required this.kind,
    required this.dictName,
    required this.dictId,
    required this.priority,
    this.trace = const [],
    this.dictCount = 1,
    this.coverage = 0,
    this.totalDictionaries = 0,
  });

  final String key;
  final SuggestKind kind;
  final List<String> trace;
  final String dictName;
  final String dictId;
  final int dictCount;
  final int priority;
  final int coverage;
  final int totalDictionaries;

  int get kindRank => switch (kind) {
        SuggestKind.exact => 0,
        SuggestKind.reading => 1,
        SuggestKind.deinflect => 2,
        SuggestKind.prefix => 3,
      };
}

class PeekEntry {
  const PeekEntry({
    required this.key,
    required this.dictId,
    required this.dictName,
    required this.tags,
    required this.snippet,
  });

  final String key;
  final String dictId;
  final String dictName;
  final List<String> tags;
  final String snippet;
}

class PeekResult {
  const PeekResult({
    required this.query,
    required this.found,
    required this.results,
    this.key,
    this.dictId,
    this.dictName,
    this.tags = const [],
    this.snippet = '',
    this.defaultDictId,
  });

  final String query;
  final bool found;
  final String? key;
  final String? dictId;
  final String? dictName;
  final List<String> tags;
  final String snippet;
  final String? defaultDictId;
  final List<PeekEntry> results;
}

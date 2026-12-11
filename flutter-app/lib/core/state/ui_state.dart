import 'dart:convert';
import 'dart:io';

/// UI-only state (persisted as JSON). Session history/trail are not here.
class UiState {
  const UiState({
    this.selectedTags = const [],
    this.tagSelectMode = 'multi',
    this.matchMode = 'full',
    this.group = '',
    this.dictFilter = '',
    this.recents = const [],
    this.advancedOpen,
    this.advancedTouched = false,
    this.consoleCollapsed = false,
    this.autoSearch = false,
    this.inlineSuggest = false,
    this.selectionReading = true,
    this.pitchMode = 'inflected',
    this.suggestExpanded = true,
    this.sideIndexCollapsed = false,
    this.recommendRotation = 0,
    this.recommendDay = '',
    this.recommendFamiliar = '',
    this.ankiAudio = false,
    this.themeMode = 'system',
    this.resultView = 'cluster',
    this.masonryMode = 'row',
    this.useDeinflect = true,
  });

  final List<String> selectedTags;
  final String tagSelectMode;
  final String matchMode;
  final String group;
  final String dictFilter;
  final List<String> recents;
  final bool? advancedOpen;
  final bool advancedTouched;
  final bool consoleCollapsed;
  final bool autoSearch;
  final bool inlineSuggest;
  final bool selectionReading;
  final String pitchMode;
  final bool suggestExpanded;
  final bool sideIndexCollapsed;
  final int recommendRotation;
  final String recommendDay;
  final String recommendFamiliar;
  final bool ankiAudio;
  final String themeMode;
  final String resultView;
  final String masonryMode;
  final bool useDeinflect;

  UiState copyWith({
    List<String>? selectedTags,
    String? tagSelectMode,
    String? matchMode,
    String? group,
    String? dictFilter,
    List<String>? recents,
    bool? advancedOpen,
    bool? advancedTouched,
    bool? consoleCollapsed,
    bool? autoSearch,
    bool? inlineSuggest,
    bool? selectionReading,
    String? pitchMode,
    bool? suggestExpanded,
    bool? sideIndexCollapsed,
    int? recommendRotation,
    String? recommendDay,
    String? recommendFamiliar,
    bool? ankiAudio,
    String? themeMode,
    String? resultView,
    String? masonryMode,
    bool? useDeinflect,
  }) {
    return UiState(
      selectedTags: selectedTags ?? this.selectedTags,
      tagSelectMode: tagSelectMode ?? this.tagSelectMode,
      matchMode: matchMode ?? this.matchMode,
      group: group ?? this.group,
      dictFilter: dictFilter ?? this.dictFilter,
      recents: recents ?? this.recents,
      advancedOpen: advancedOpen ?? this.advancedOpen,
      advancedTouched: advancedTouched ?? this.advancedTouched,
      consoleCollapsed: consoleCollapsed ?? this.consoleCollapsed,
      autoSearch: autoSearch ?? this.autoSearch,
      inlineSuggest: inlineSuggest ?? this.inlineSuggest,
      selectionReading: selectionReading ?? this.selectionReading,
      pitchMode: pitchMode ?? this.pitchMode,
      suggestExpanded: suggestExpanded ?? this.suggestExpanded,
      sideIndexCollapsed: sideIndexCollapsed ?? this.sideIndexCollapsed,
      recommendRotation: recommendRotation ?? this.recommendRotation,
      recommendDay: recommendDay ?? this.recommendDay,
      recommendFamiliar: recommendFamiliar ?? this.recommendFamiliar,
      ankiAudio: ankiAudio ?? this.ankiAudio,
      themeMode: themeMode ?? this.themeMode,
      resultView: resultView ?? this.resultView,
      masonryMode: masonryMode ?? this.masonryMode,
      useDeinflect: useDeinflect ?? this.useDeinflect,
    );
  }

  Map<String, Object?> toJson() => {
    // v3 changes the selection-reading default to on. Bump the version so an
    // old v2 payload that stored `false` as the factory default is upgraded
    // instead of keeping the feature silently disabled.
    'uiVersion': 3,
    'selectedTags': selectedTags,
    'tagSelectMode': tagSelectMode,
    'matchMode': matchMode,
    'group': group,
    'dictFilter': dictFilter,
    'recents': recents,
    'advancedOpen': advancedOpen,
    'advancedTouched': advancedTouched,
    'consoleCollapsed': consoleCollapsed,
    'autoSearch': autoSearch,
    'inlineSuggest': inlineSuggest,
    'selectionReading': selectionReading,
    'pitchMode': pitchMode,
    'suggestExpanded': suggestExpanded,
    'sideIndexCollapsed': sideIndexCollapsed,
    'recommendRotation': recommendRotation,
    'recommendDay': recommendDay,
    'recommendFamiliar': recommendFamiliar,
    'ankiAudio': ankiAudio,
    'themeMode': themeMode,
    'resultView': resultView,
    'masonryMode': masonryMode,
    'useDeinflect': useDeinflect,
  };

  static UiState fromJson(Map<String, Object?> raw) {
    const tagModes = {'single', 'multi'};
    const matchModes = {'full', 'prefix', 'suffix', 'content'};
    const themeModes = {'system', 'light', 'dark'};
    const pitchModes = {'lemma', 'inflected'};
    List<String> strings(Object? value) => value is List
        ? [
            for (final item in value)
              if (item is String) item,
          ]
        : const [];
    List<String> uniq(List<String> values) {
      final out = <String>[];
      for (final value in values) {
        if (!out.contains(value)) out.add(value);
      }
      return out;
    }

    var tagSelectMode = raw['tagSelectMode'];
    if (tagSelectMode is! String || !tagModes.contains(tagSelectMode)) {
      tagSelectMode = 'multi';
    }
    var selectedTags = uniq(strings(raw['selectedTags']));
    if (tagSelectMode == 'single') selectedTags = selectedTags.take(1).toList();
    final matchMode = raw['matchMode'];
    final uiVersion = raw['uiVersion'] is int ? raw['uiVersion'] as int : 1;
    final advancedTouched = raw['advancedTouched'] == true;
    return UiState(
      selectedTags: selectedTags,
      tagSelectMode: tagSelectMode,
      matchMode: matchMode is String && matchModes.contains(matchMode)
          ? matchMode
          : 'full',
      group: raw['group'] is String ? raw['group'] as String : '',
      dictFilter: raw['dictFilter'] is String
          ? raw['dictFilter'] as String
          : '',
      recents: uniq(strings(raw['recents'])).take(12).toList(),
      advancedOpen: advancedTouched && raw['advancedOpen'] is bool
          ? raw['advancedOpen'] as bool
          : null,
      advancedTouched: advancedTouched,
      consoleCollapsed: raw['consoleCollapsed'] == true,
      autoSearch: raw['autoSearch'] == true,
      inlineSuggest: raw['inlineSuggest'] == true,
      selectionReading: uiVersion < 3
          ? true
          : (raw['selectionReading'] is bool
                ? raw['selectionReading'] as bool
                : true),
      pitchMode:
          raw['pitchMode'] is String && pitchModes.contains(raw['pitchMode'])
          ? raw['pitchMode'] as String
          : 'inflected',
      suggestExpanded: raw['suggestExpanded'] != false,
      sideIndexCollapsed: raw['sideIndexCollapsed'] == true,
      recommendRotation:
          raw['recommendRotation'] is int &&
              (raw['recommendRotation'] as int) >= 0
          ? raw['recommendRotation'] as int
          : 0,
      recommendDay:
          raw['recommendDay'] is String &&
              RegExp(
                r'^\d{4}-\d{2}-\d{2}$',
              ).hasMatch(raw['recommendDay'] as String)
          ? raw['recommendDay'] as String
          : '',
      recommendFamiliar: raw['recommendFamiliar'] is String
          ? (raw['recommendFamiliar'] as String).substring(
              0,
              (raw['recommendFamiliar'] as String).length.clamp(0, 500),
            )
          : '',
      ankiAudio: raw['ankiAudio'] == true,
      themeMode:
          raw['themeMode'] is String && themeModes.contains(raw['themeMode'])
          ? raw['themeMode'] as String
          : 'system',
      resultView: raw['resultView'] == 'list' ? 'list' : 'cluster',
      masonryMode: raw['masonryMode'] == 'column' ? 'column' : 'row',
      useDeinflect: raw['useDeinflect'] is bool
          ? raw['useDeinflect'] as bool
          : true,
    );
  }

  static List<String> pushRecent(List<String> recents, String query) {
    final q = query.trim();
    if (q.isEmpty) return List.of(recents);
    final out = <String>[q, ...recents.where((item) => item != q)];
    return out.take(12).toList();
  }

  /// Collapse whitespace and trim; reject only empty selections (no cap).
  static String? cleanSelection(String text) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.isEmpty ? null : cleaned;
  }
}

class UiStateStore {
  UiStateStore(this.path);

  final String path;

  UiState load() {
    final file = File(path);
    if (!file.existsSync()) return const UiState();
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map) {
        return UiState.fromJson(
          decoded.map((key, value) => MapEntry('$key', value)),
        );
      }
    } on FormatException {
      // Fall back to defaults.
    } on FileSystemException {
      // Ignore unreadable state.
    }
    return const UiState();
  }

  Future<void> save(UiState state) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    final tmp = File('$path.${DateTime.now().microsecondsSinceEpoch}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(state.toJson()),
      flush: true,
    );
    if (Platform.isWindows && await file.exists()) {
      await file.delete();
    }
    await tmp.rename(path);
  }
}

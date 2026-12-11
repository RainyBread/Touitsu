import 'package:flutter/material.dart' hide SearchController;
import 'package:provider/provider.dart';

import '../../core/catalog/tags.dart';
import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../theme/tokens.dart';

class AdvancedPanel extends StatelessWidget {
  const AdvancedPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final search = context.watch<SearchController>();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final tags = app.allTags.toList()
      ..sort((a, b) => displayFor(a).order.compareTo(displayFor(b).order));
    final groups = <String>{
      for (final dictionary in app.enabledDictionaries)
        for (final group in dictionary.groups) group,
    }.toList()..sort();
    final groupCounts = <String, int>{};
    for (final dictionary in app.enabledDictionaries) {
      for (final group in dictionary.groups) {
        groupCounts[group] = (groupCounts[group] ?? 0) + 1;
      }
    }
    final scopeItems = <DropdownMenuItem<String>>[
      const DropdownMenuItem(value: '', child: Text('全部（不限分组/单词典）')),
      for (final group in groups)
        if ((groupCounts[group] ?? 0) >= 2)
          DropdownMenuItem(value: 'group:$group', child: Text('分组：$group')),
      for (final dictionary in app.enabledDictionaries)
        DropdownMenuItem(
          value: 'dict:${dictionary.id}',
          child: Text('单词典：${dictionary.name}'),
        ),
    ];
    final currentScope = scopeItems.any((item) => item.value == app.ui.group)
        ? app.ui.group
        : '';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border.all(color: palette.border),
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '标签',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: palette.textSecondary,
                ),
              ),
              TextButton(
                style: _linkStyle,
                onPressed: tags.isEmpty ? null : search.selectAllTags,
                child: const Text('全选'),
              ),
              TextButton(
                style: _linkStyle,
                onPressed: app.ui.tagSelectMode == 'single' || tags.isEmpty
                    ? null
                    : search.invertTags,
                child: const Text('反选'),
              ),
              TextButton(
                style: _linkStyle,
                onPressed: app.ui.selectedTags.isEmpty
                    ? null
                    : search.clearTags,
                child: const Text('清空'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tag in tags)
                FilterChip(
                  label: Text(
                    displayFor(tag).label,
                    style: TextStyle(
                      fontSize: 12,
                      color: app.ui.selectedTags.contains(tag)
                          ? Color(displayFor(tag).color)
                          : palette.textPrimary,
                    ),
                  ),
                  selected: app.ui.selectedTags.contains(tag),
                  selectedColor: Color(displayFor(tag).bg),
                  onSelected: (_) => search.selectTag(tag),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'single', label: Text('单选')),
                  ButtonSegment(value: 'multi', label: Text('多选')),
                ],
                selected: {app.ui.tagSelectMode},
                onSelectionChanged: (value) => search.setTagMode(value.first),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'full', label: Text('智能')),
                  ButtonSegment(value: 'prefix', label: Text('前方')),
                  ButtonSegment(value: 'suffix', label: Text('后方')),
                  ButtonSegment(value: 'content', label: Text('正文')),
                ],
                selected: {app.ui.matchMode},
                onSelectionChanged: (value) => search.setMatchMode(value.first),
              ),
              TextButton(
                style: _linkStyle,
                onPressed: app.ui.matchMode == 'full'
                    ? null
                    : search.resetMatchMode,
                child: const Text('重置匹配模式'),
              ),
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  initialValue: currentScope,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  items: scopeItems,
                  onChanged: (value) => search.setScope(value ?? ''),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: app.ui.useDeinflect,
                    onChanged: (value) => search.setUseDeinflect(value ?? true),
                  ),
                  const Text('活用还原'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  static const ButtonStyle _linkStyle = ButtonStyle(
    visualDensity: VisualDensity.compact,
    padding: WidgetStatePropertyAll(
      EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    minimumSize: WidgetStatePropertyAll(Size(32, 28)),
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  );
}

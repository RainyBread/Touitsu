import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog/tags.dart';
import '../../core/models/dictionary.dart';
import '../../state/app_state.dart';
import '../theme/tokens.dart';
import 'import_wizard.dart';

class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  bool _selectMode = false;
  final Set<String> _selected = {};
  final TextEditingController _filter = TextEditingController();
  String _filterText = '';

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _matchesFilter(Dictionary dictionary) {
    final q = _filterText.trim().toLowerCase();
    if (q.isEmpty) return true;
    final haystack = [
      dictionary.name,
      dictionary.mdxPath,
      dictionary.tags.join(' '),
      dictionary.groups.join(' '),
    ].join(' ').toLowerCase();
    return haystack.contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final allDictionaries = app.dictionaries;
    final dictionaries = allDictionaries
        .where(_matchesFilter)
        .toList(growable: false);
    final visibleIds = {for (final dictionary in dictionaries) dictionary.id};
    final allVisibleSelected =
        visibleIds.isNotEmpty && visibleIds.every(_selected.contains);
    final shelves = <String, List<Dictionary>>{};
    for (final dictionary in dictionaries) {
      (shelves[dictionary.primaryTag] ??= <Dictionary>[]).add(dictionary);
    }
    final tags = shelves.keys.toList()
      ..sort((a, b) => displayFor(a).order.compareTo(displayFor(b).order));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: _openImport,
                icon: const Icon(Icons.add),
                label: const Text('添加词典'),
              ),
              OutlinedButton(
                onPressed: () => app.refreshDictionaries(),
                child: const Text('刷新'),
              ),
              OutlinedButton(
                onPressed: _showRemoved,
                child: const Text('已移除词典'),
              ),
              OutlinedButton(
                onPressed: _selectMode
                    ? () => setState(() {
                        _selectMode = false;
                        _selected.clear();
                      })
                    : () => setState(() => _selectMode = true),
                child: Text(_selectMode ? '退出多选' : '多选'),
              ),
              if (_selectMode) ...[
                OutlinedButton(
                  onPressed: visibleIds.isEmpty
                      ? null
                      : () => setState(() {
                          if (allVisibleSelected) {
                            _selected.removeAll(visibleIds);
                          } else {
                            _selected.addAll(visibleIds);
                          }
                        }),
                  child: Text(allVisibleSelected ? '取消全选' : '全选'),
                ),
                OutlinedButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () async {
                          await app.batchToggle(_selected.toList(), true);
                          if (mounted) setState(() => _selected.clear());
                        },
                  child: const Text('启用所选'),
                ),
                OutlinedButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () async {
                          await app.batchToggle(_selected.toList(), false);
                          if (mounted) setState(() => _selected.clear());
                        },
                  child: const Text('禁用所选'),
                ),
                OutlinedButton(
                  onPressed: _selected.isEmpty
                      ? null
                      : () async {
                          final ids = _selected.toList();
                          setState(() => _selected.clear());
                          await app.deleteDictionaries(ids);
                        },
                  child: const Text('移除所选'),
                ),
              ],
              Text(
                '共 ${allDictionaries.length} 部，启用 ${app.enabledDictionaries.length} 部',
                style: TextStyle(fontSize: 12, color: palette.textSecondary),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _filter,
                  decoration: const InputDecoration(
                    hintText: '过滤词典名…',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  onChanged: (value) => setState(() => _filterText = value),
                ),
              ),
            ],
          ),
        ),
        if (dictionaries.isEmpty)
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: allDictionaries.isEmpty
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.library_books_outlined,
                            size: 56,
                            color: palette.textPlaceholder,
                          ),
                          const SizedBox(height: 12),
                          const Text('词典库为空'),
                          const SizedBox(height: 6),
                          Text(
                            '点击“添加词典”，选择包含 .mdx 的文件夹。支持递归批量发现。',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: palette.textSecondary),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            onPressed: _openImport,
                            icon: const Icon(Icons.add),
                            label: const Text('添加词典'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.filter_alt_off_outlined,
                            size: 48,
                            color: palette.textPlaceholder,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            '没有匹配“${_filterText.trim()}”的词典',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: palette.textSecondary),
                          ),
                        ],
                      ),
              ),
            ),
          )
        else
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
              children: [
                for (final tag in tags) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 4,
                          height: 16,
                          decoration: BoxDecoration(
                            color: Color(displayFor(tag).color),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          displayFor(tag).label,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${shelves[tag]!.length}',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 1050
                          ? 3
                          : constraints.maxWidth >= 680
                          ? 2
                          : 1;
                      const gap = 12.0;
                      final width =
                          (constraints.maxWidth - gap * (columns - 1)) /
                          columns;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final dictionary in shelves[tag]!)
                            SizedBox(
                              width: width,
                              child: _DictionaryTile(
                                dictionary: dictionary,
                                selected: _selected.contains(dictionary.id),
                                selectMode: _selectMode,
                                onSelected: (value) {
                                  setState(() {
                                    if (value) {
                                      _selected.add(dictionary.id);
                                    } else {
                                      _selected.remove(dictionary.id);
                                    }
                                  });
                                },
                                onToggle: (enabled) => app.updateDictionary(
                                  dictionary.id,
                                  enabled: enabled,
                                ),
                                onOpen: () => _showDetail(dictionary),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  void _openImport() {
    showDialog<void>(
      context: context,
      builder: (_) => const ImportWizardDialog(),
    );
  }

  Future<void> _showDetail(Dictionary dictionary) async {
    final app = context.read<AppState>();
    var tags = List<String>.of(dictionary.tags);
    var groups = dictionary.groups.join('、');
    var scriptMode = dictionary.allowScripts == null
        ? 'inherit'
        : dictionary.allowScripts!
        ? 'allow'
        : 'deny';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) {
          final palette = Theme.of(context).brightness == Brightness.dark
              ? TouitsuPalette.dark
              : TouitsuPalette.light;
          final screen = MediaQuery.sizeOf(context);
          final tagChoices = (<String>{...app.allTags, ...tags}).toList()
            ..sort((a, b) {
              final byOrder = displayFor(
                a,
              ).order.compareTo(displayFor(b).order);
              return byOrder != 0
                  ? byOrder
                  : displayFor(a).label.compareTo(displayFor(b).label);
            });
          return AlertDialog(
            title: Text(dictionary.name),
            content: SizedBox(
              width: math.min(560, screen.width - 48),
              height: math.min(480, screen.height - 220),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dictionary.mdxPath,
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '分组：${dictionary.groups.join('、')}',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('标签'),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in tagChoices)
                          FilterChip(
                            label: Text(displayFor(tag).label),
                            selected: tags.contains(tag),
                            selectedColor: Color(displayFor(tag).bg),
                            onSelected: (value) {
                              setLocal(() {
                                if (value) {
                                  tags.add(tag);
                                } else {
                                  tags.remove(tag);
                                }
                              });
                            },
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 16),
                          label: const Text('自定义标签'),
                          onPressed: () async {
                            final label = await _askText(context, '新标签');
                            final clean = label?.trim() ?? '';
                            if (clean.isEmpty) return;
                            if (!tags.contains(clean)) {
                              setLocal(() => tags.add(clean));
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      initialValue: groups,
                      decoration: const InputDecoration(
                        labelText: '分组（用、或,分隔）',
                        isDense: true,
                      ),
                      onChanged: (value) => groups = value,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: scriptMode,
                      decoration: const InputDecoration(
                        labelText: '词典脚本',
                        isDense: true,
                      ),
                      items: const [
                        DropdownMenuItem(value: 'inherit', child: Text('跟随全局')),
                        DropdownMenuItem(value: 'deny', child: Text('严格禁止')),
                        DropdownMenuItem(value: 'allow', child: Text('允许')),
                      ],
                      onChanged: (value) =>
                          setLocal(() => scriptMode = value ?? 'inherit'),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final moved = await _move(app, dictionary, -1);
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(moved ? '已上移优先' : '已在当前标签的顶部'),
                              ),
                            );
                          },
                          child: const Text('上移优先'),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final moved = await _move(app, dictionary, 1);
                            if (!context.mounted) return;
                            Navigator.of(context).pop();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(moved ? '已下移优先' : '已在当前标签的底部'),
                              ),
                            );
                          },
                          child: const Text('下移优先'),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            final confirmed = await _confirm(
                              context,
                              '移除词典',
                              '只从词典库移除，不删除源文件。继续？',
                            );
                            if (confirmed != true) return;
                            await app.deleteDictionaries([dictionary.id]);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          child: const Text('移除'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final parsedGroups = groups
                      .split(RegExp(r'[、,]'))
                      .map((value) => value.trim())
                      .where((value) => value.isNotEmpty)
                      .toList();
                  app.updateDictionary(
                    dictionary.id,
                    tags: tags,
                    groups: parsedGroups,
                    allowScripts: switch (scriptMode) {
                      'allow' => true,
                      'deny' => false,
                      _ => null,
                    },
                  );
                  Navigator.of(context).pop(true);
                },
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );
    if (saved == true) {
      // AppState notifies; nothing else to do.
    }
  }

  /// Move within the dictionary's visible tag shelf, not merely to the
  /// adjacent row of the global priority list. The library groups by
  /// [Dictionary.primaryTag], so a global one-step move often happened between
  /// two different shelves and left the visible order unchanged.
  Future<bool> _move(AppState app, Dictionary dictionary, int delta) async {
    final shelf = [
      for (final item in app.dictionaries)
        if (item.primaryTag == dictionary.primaryTag) item,
    ];
    final shelfIndex = shelf.indexWhere((item) => item.id == dictionary.id);
    final targetShelfIndex = shelfIndex + delta;
    if (shelfIndex < 0 ||
        targetShelfIndex < 0 ||
        targetShelfIndex >= shelf.length) {
      return false;
    }
    final ordered = [for (final item in app.dictionaries) item.id];
    final neighbour = shelf[targetShelfIndex].id;
    ordered.remove(dictionary.id);
    final neighbourIndex = ordered.indexOf(neighbour);
    if (neighbourIndex < 0) return false;
    ordered.insert(
      delta < 0 ? neighbourIndex : neighbourIndex + 1,
      dictionary.id,
    );
    await app.setPriority(ordered);
    return true;
  }

  Future<void> _showRemoved() async {
    final app = context.read<AppState>();
    final removed = app.catalog.listRemoved();
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('已移除词典'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: removed.isEmpty
              ? const Center(child: Text('没有已移除的词典'))
              : ListView.builder(
                  itemCount: removed.length,
                  itemBuilder: (context, index) {
                    final item = removed[index];
                    return ListTile(
                      dense: true,
                      title: Text(item.name),
                      subtitle: Text(
                        item.mdxPath,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          await app.restoreDictionaries([item.id]);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        child: const Text('恢复'),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }
}

class _DictionaryTile extends StatelessWidget {
  const _DictionaryTile({
    required this.dictionary,
    required this.selected,
    required this.selectMode,
    required this.onSelected,
    required this.onToggle,
    required this.onOpen,
  });

  final Dictionary dictionary;
  final bool selected;
  final bool selectMode;
  final ValueChanged<bool> onSelected;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: palette.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        side: BorderSide(color: palette.border),
      ),
      child: InkWell(
        onTap: selectMode ? () => onSelected(!selected) : onOpen,
        borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (selectMode)
                    Checkbox(
                      value: selected,
                      onChanged: (value) => onSelected(value ?? false),
                    )
                  else
                    Icon(
                      dictionary.available
                          ? Icons.book_outlined
                          : Icons.error_outline,
                      size: 18,
                      color: dictionary.available
                          ? palette.brand
                          : palette.danger,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      dictionary.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (!selectMode)
                    Switch(value: dictionary.enabled, onChanged: onToggle),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final tag in dictionary.tags)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: Color(displayFor(tag).bg),
                        borderRadius: BorderRadius.circular(
                          TouitsuTokens.radiusFull,
                        ),
                      ),
                      child: Text(
                        displayFor(tag).label,
                        style: TextStyle(
                          fontSize: 10,
                          color: Color(displayFor(tag).color),
                        ),
                      ),
                    ),
                  Text(
                    '分组：${dictionary.groups.join('、')}',
                    style: TextStyle(
                      fontSize: 10,
                      color: palette.textSecondary,
                    ),
                  ),
                  if (dictionary.missing)
                    Text(
                      '源文件缺失',
                      style: TextStyle(fontSize: 10, color: palette.danger),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> _askText(BuildContext context, String label) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TagNameDialog(title: label),
  );
}

/// The controller lives with the dialog route instead of being disposed as
/// soon as `showDialog` completes. Disposing it while the route plays its
/// reverse transition made Flutter rebuild a TextField with a dead controller,
/// which surfaced as an assertion when adding a custom tag.
class _TagNameDialog extends StatefulWidget {
  const _TagNameDialog({required this.title});

  final String title;

  @override
  State<_TagNameDialog> createState() => _TagNameDialogState();
}

class _TagNameDialogState extends State<_TagNameDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: '标签名'),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('确定')),
      ],
    );
  }
}

Future<bool?> _confirm(BuildContext context, String title, String message) {
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

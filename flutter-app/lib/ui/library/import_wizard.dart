import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/catalog/catalog_repository.dart';
import '../../core/catalog/tags.dart';
import '../../state/app_state.dart';
import '../theme/tokens.dart';
import 'folder_browser.dart';

class ImportWizardDialog extends StatefulWidget {
  const ImportWizardDialog({super.key});

  @override
  State<ImportWizardDialog> createState() => _ImportWizardDialogState();
}

class _ImportWizardDialogState extends State<ImportWizardDialog> {
  final TextEditingController _path = TextEditingController();
  bool _access = false;
  bool _busy = false;
  bool _addSourceRoot = true;
  String _conflict = 'skip';
  ScanResult? _scan;
  String? _error;
  Set<String> _selected = {};

  @override
  void initState() {
    super.initState();
    _checkAccess();
  }

  Future<void> _checkAccess() async {
    final app = context.read<AppState>();
    final access = await app.importService.hasDirectAccess();
    if (!mounted) return;
    setState(() => _access = access);
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final app = context.read<AppState>();
    final roots = await app.importService.storageRoots();
    if (!mounted) return;
    final initial = _path.text.trim().isNotEmpty
        ? _path.text.trim()
        : (roots.isNotEmpty ? roots.first : '/storage/emulated/0');
    final picked = await showFolderBrowser(context, initialPath: initial);
    if (picked != null) {
      _path.text = picked;
      await _scanFolder(picked);
    }
  }

  Future<void> _scanFolder(String folder) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    try {
      final app = context.read<AppState>();
      final scan = app.importService.scanDirectFolder(folder);
      if (!mounted) return;
      setState(() {
        _scan = scan;
        _selected = {
          for (final item in scan.items)
            if (item.conflict != 'ignored') item.dictionary.id,
        };
        _busy = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '$error';
      });
    }
  }

  Future<void> _pickSaf() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final app = context.read<AppState>();
    final result = await app.importService.copySafTreeToImports();
    if (!mounted) return;
    if (result == null) {
      setState(() => _busy = false);
      return;
    }
    _path.text = result.localFolder;
    setState(() => _busy = false);
    await _scanFolder(result.localFolder);
  }

  Future<void> _import() async {
    final scan = _scan;
    if (scan == null) return;
    final selected = [
      for (final item in scan.items)
        if (_selected.contains(item.dictionary.id)) item.dictionary,
    ];
    if (selected.isEmpty) return;
    setState(() => _busy = true);
    final app = context.read<AppState>();
    final summary = await app.importItems(selected, conflict: _conflict);
    if (!mounted) return;
    if (_addSourceRoot && _access && _path.text.trim().isNotEmpty) {
      final roots = List<String>.of(app.config.sourceRoots);
      if (!roots.contains(_path.text.trim())) {
        roots.add(_path.text.trim());
        await app.updateConfig(app.config.copyWith(sourceRoots: roots));
      }
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    final message = summary.errors.isEmpty
        ? '已导入 ${summary.imported} 部，跳过 ${summary.skipped} 部'
        : '已导入 ${summary.imported} 部；${summary.errors.join('；')}';
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final scan = _scan;
    final screen = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const Text('添加词典'),
      content: SizedBox(
        width: math.min(720, screen.width - 48),
        height: math.min(620, screen.height - 180),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!_access) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: palette.surfaceHover,
                  borderRadius: BorderRadius.circular(TouitsuTokens.radiusMd),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('尚未授予“所有文件访问权限”。'),
                    const SizedBox(height: 6),
                    Text(
                      '授权后可原位只读扫描文件夹；也可以改用系统文件夹选择，把词典复制到应用私有目录。',
                      style: TextStyle(fontSize: 12, color: palette.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: () async {
                            await context
                                .read<AppState>()
                                .importService
                                .requestDirectAccess();
                          },
                          child: const Text('去授权'),
                        ),
                        OutlinedButton(
                          onPressed: _checkAccess,
                          child: const Text('重新检测'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : _pickSaf,
                          child: const Text('系统文件夹选择（复制导入）'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_access) ...[
              TextField(
                controller: _path,
                decoration: const InputDecoration(
                  hintText: '词典文件夹路径（递归查找 .mdx）',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : _browse,
                    child: const Text('浏览…'),
                  ),
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _scanFolder(_path.text.trim()),
                    child: const Text('扫描'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : _pickSaf,
                    child: const Text('SAF 复制'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Checkbox(
                    value: _addSourceRoot,
                    onChanged: (value) =>
                        setState(() => _addSourceRoot = value ?? false),
                  ),
                  const Text('加入词典源（下次启动自动扫描）'),
                ],
              ),
            ],
            if (_busy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: palette.danger, fontSize: 12),
              ),
            if (scan != null) ...[
              const SizedBox(height: 8),
              Text(
                '发现 ${scan.items.length} 部词典',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              ListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: scan.items.length,
                  itemBuilder: (context, index) {
                    final item = scan.items[index];
                    final dictionary = item.dictionary;
                    final selected = _selected.contains(dictionary.id);
                    return CheckboxListTile(
                      dense: true,
                      value: selected,
                      onChanged: item.conflict == 'ignored'
                          ? null
                          : (value) {
                              setState(() {
                                if (value == true) {
                                  _selected.add(dictionary.id);
                                } else {
                                  _selected.remove(dictionary.id);
                                }
                              });
                            },
                      title: Text(
                        dictionary.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '分组：${dictionary.groups.join('、')}'
                        '${dictionary.mddPaths.isNotEmpty ? ' · MDD' : ''}'
                        '${dictionary.cssPaths.isNotEmpty ? ' · CSS' : ''}'
                        '${_conflictLabel(item.conflict)}',
                        style: TextStyle(fontSize: 11, color: palette.textSecondary),
                      ),
                      secondary: Wrap(
                        spacing: 4,
                        children: [
                          for (final tag in dictionary.tags)
                            Text(
                              displayFor(tag).label,
                              style: TextStyle(
                                fontSize: 11,
                                color: Color(displayFor(tag).color),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              Row(
                children: [
                  const Text('冲突处理'),
                  const SizedBox(width: 8),
                  DropdownButton<String>(
                    value: _conflict,
                    items: const [
                      DropdownMenuItem(value: 'skip', child: Text('跳过')),
                      DropdownMenuItem(value: 'overwrite', child: Text('覆盖')),
                      DropdownMenuItem(value: 'coexist', child: Text('并存')),
                    ],
                    onChanged: (value) =>
                        setState(() => _conflict = value ?? 'skip'),
                  ),
                ],
              ),
            ],
          ],
        ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy || scan == null || _selected.isEmpty ? null : _import,
          child: const Text('导入所选'),
        ),
      ],
    );
  }

  String _conflictLabel(String? conflict) {
    return switch (conflict) {
      'duplicate' => ' · 已在词典库',
      'name_clash' => ' · 同名冲突',
      'ignored' => ' · 已移除（需恢复）',
      _ => '',
    };
  }
}

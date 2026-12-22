import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/storage/import_service.dart';
import '../../state/app_state.dart';
import '../library/folder_browser.dart';
import '../theme/tokens.dart';

class SettingsSheet extends StatefulWidget {
  const SettingsSheet({super.key});

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  bool _access = false;
  bool _busy = false;
  String? _message;
  final GlobalKey _appearanceKey = GlobalKey();
  final GlobalKey _searchKey = GlobalKey();
  final GlobalKey _unidicKey = GlobalKey();
  final GlobalKey _dataKey = GlobalKey();

  void _jumpTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 180),
      alignment: 0.04,
    );
  }

  Widget _anchored(GlobalKey key, String title, TouitsuPalette palette) {
    return KeyedSubtree(key: key, child: _sectionTitle(title, palette));
  }

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    app.importService.hasDirectAccess().then((value) {
      if (mounted) setState(() => _access = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final maintenanceBusy = app.maintenanceBusy;
    final screen = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: math.min(640, screen.width - 32),
          maxHeight: math.min(760, screen.height - 48),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
              child: Row(
                children: [
                  const Text(
                    '设置',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  TextButton(
                    onPressed: () => _jumpTo(_appearanceKey),
                    child: const Text('外观'),
                  ),
                  TextButton(
                    onPressed: () => _jumpTo(_searchKey),
                    child: const Text('搜索'),
                  ),
                  TextButton(
                    onPressed: () => _jumpTo(_unidicKey),
                    child: const Text('UniDic'),
                  ),
                  TextButton(
                    onPressed: () => _jumpTo(_dataKey),
                    child: const Text('数据维护'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _anchored(_appearanceKey, '外观', palette),
                    SegmentedButton<String>(
                      segments: const [
                        ButtonSegment(value: 'system', label: Text('跟随系统')),
                        ButtonSegment(value: 'light', label: Text('浅色')),
                        ButtonSegment(value: 'dark', label: Text('深色')),
                      ],
                      selected: {app.ui.themeMode},
                      onSelectionChanged: (value) {
                        app.updateUi(app.ui.copyWith(themeMode: value.first));
                      },
                    ),
                    const SizedBox(height: 16),
                    _anchored(_searchKey, '搜索', palette),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('选中文字显示日语读音'),
                      subtitle: const Text('选中文字后显示音调胶囊；点胶囊展开词带'),
                      value: app.ui.selectionReading,
                      onChanged: (value) {
                        app.updateUi(app.ui.copyWith(selectionReading: value));
                      },
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('自动开始查询'),
                      subtitle: const Text('输入停顿 400ms 且长度 ≥2 时触发，不写历史'),
                      value: app.ui.autoSearch,
                      onChanged: (value) {
                        app.updateUi(app.ui.copyWith(autoSearch: value));
                      },
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('行内候选面板'),
                      subtitle: const Text('候选显示在结果上方，而不是覆盖结果的浮层'),
                      value: app.ui.inlineSuggest,
                      onChanged: (value) {
                        app.updateUi(app.ui.copyWith(inlineSuggest: value));
                      },
                    ),
                    const SizedBox(height: 8),
                    _sectionTitle('Anki 导出', palette),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('导出时包含音频'),
                      subtitle: const Text(
                        '生成 ZIP，附带 media/ 文件夹（从 MDD 或词典目录提取）',
                      ),
                      value: app.ui.ankiAudio,
                      onChanged: (value) {
                        app.updateUi(app.ui.copyWith(ankiAudio: value));
                      },
                    ),
                    const SizedBox(height: 8),
                    _sectionTitle('安全', palette),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('允许词典脚本（兼容模式）'),
                      subtitle: const Text('默认严格：移除脚本/事件处理；仅信任词典时开启'),
                      value: app.config.allowDictionaryScripts,
                      onChanged: (value) {
                        app.updateConfig(
                          app.config.copyWith(allowDictionaryScripts: value),
                        );
                      },
                    ),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('允许词条加载外部 https 资源'),
                      subtitle: const Text('默认关闭，防止词典向外部站点发起请求'),
                      value: app.config.allowExternalResources,
                      onChanged: (value) {
                        app.updateConfig(
                          app.config.copyWith(allowExternalResources: value),
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                    _anchored(_unidicKey, 'UniDic（读音/音调可选）', palette),
                    Text(
                      app.config.unidicPath.isEmpty
                          ? '尚未选择 UniDic（需要含 sys.dic 与 dicrc 的编译版目录）'
                          : app.config.unidicPath,
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      app.mecabReady
                          ? 'MeCab 0.996 已就绪'
                                '${app.mecab?.schemaFieldCount != null ? ' · ${app.mecab!.schemaFieldCount} 字段' : ''}'
                          : (app.mecabError ?? '未初始化'),
                      style: TextStyle(
                        fontSize: 12,
                        color: app.mecabReady
                            ? palette.success
                            : palette.warning,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _access
                          ? '文件访问：已授权“所有文件访问”，可原位读取'
                          : '文件访问：未授权“所有文件访问”，可使用系统选择并复制',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: _busy ? null : _pickUnidicDirect,
                          child: const Text('选择 UniDic 文件夹'),
                        ),
                        OutlinedButton(
                          onPressed: _busy ? null : _pickUnidicSaf,
                          child: const Text('系统选择（复制）'),
                        ),
                        OutlinedButton(
                          onPressed: app.config.unidicPath.isEmpty
                              ? null
                              : () => app.ensureMecab(),
                          child: const Text('重新初始化'),
                        ),
                        OutlinedButton(
                          onPressed: app.mecabReady && !maintenanceBusy
                              ? () => app.buildAllReadings()
                              : null,
                          child: const Text('构建全部读音'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _sectionTitle('词典源', palette),
                    if (app.config.sourceRoots.isEmpty)
                      Text(
                        '尚未添加词典源文件夹。添加后，下次启动会自动递归扫描其中的 .mdx。',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      )
                    else
                      for (final root in app.config.sourceRoots)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                root,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.textSecondary,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _removeSourceRoot(root),
                              child: const Text('移除'),
                            ),
                          ],
                        ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: _busy ? null : _addSourceRoot,
                          child: const Text('添加词典源文件夹…'),
                        ),
                        OutlinedButton(
                          onPressed: () => app.scanSourceRoots(),
                          child: const Text('扫描词典源'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _anchored(_dataKey, '数据维护', palette),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: maintenanceBusy
                              ? null
                              : () => app.buildKeyIndexes(
                                  app.enabledDictionaries,
                                ),
                          child: const Text('重建启用词典索引'),
                        ),
                        OutlinedButton(
                          onPressed: maintenanceBusy
                              ? null
                              : () => app.buildAllContentIndexes(),
                          child: const Text('建立正文索引'),
                        ),
                        OutlinedButton(
                          onPressed: maintenanceBusy
                              ? null
                              : () => app.rebuildCoverageIndex(),
                          child: const Text('重建收录度'),
                        ),
                        OutlinedButton(
                          onPressed: maintenanceBusy
                              ? null
                              : () => app.buildRecommendPool(),
                          child: const Text('重建今日词单/推荐池'),
                        ),
                        OutlinedButton(
                          onPressed: () => app.refreshDictionaries(),
                          child: const Text('刷新词典库'),
                        ),
                      ],
                    ),
                    if (maintenanceBusy) ...[
                      const SizedBox(height: 12),
                      Text(
                        '索引/词单任务正在串行执行；期间仍可查词。',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                    if (app.job != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        app.job!.error != null
                            ? '${app.job!.label}：${app.job!.error}'
                            : app.job!.label,
                        style: TextStyle(
                          fontSize: 12,
                          color: app.job!.error != null
                              ? palette.danger
                              : palette.textSecondary,
                        ),
                      ),
                    ],
                    if (_message != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _message!,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _sectionTitle('关于', palette),
                    Text(
                      'Touitsu 統一辞書 · Android 平板移植 0.1.0\n'
                      '本地优先、离线；源词典只读，只写应用私有目录。\n'
                      '不含局域网分享。',
                      style: TextStyle(
                        fontSize: 12,
                        color: palette.textSecondary,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String text, TouitsuPalette palette) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: palette.textPrimary,
        ),
      ),
    );
  }

  Future<void> _addSourceRoot() async {
    final app = context.read<AppState>();
    final roots = await app.importService.storageRoots();
    if (!mounted) return;
    final picked = await showFolderBrowser(
      context,
      initialPath: roots.isNotEmpty ? roots.first : '/storage/emulated/0',
    );
    if (picked == null || !mounted) return;
    if (app.config.sourceRoots.contains(picked)) {
      setState(() => _message = '该文件夹已在词典源中：$picked');
      return;
    }
    await app.updateConfig(
      app.config.copyWith(sourceRoots: [...app.config.sourceRoots, picked]),
    );
    if (!mounted) return;
    setState(() => _message = '已添加词典源：$picked');
  }

  Future<void> _removeSourceRoot(String path) async {
    final app = context.read<AppState>();
    await app.updateConfig(
      app.config.copyWith(
        sourceRoots: [
          for (final root in app.config.sourceRoots)
            if (root != path) root,
        ],
      ),
    );
    if (!mounted) return;
    setState(() => _message = '已移除词典源：$path');
  }

  Future<void> _pickUnidicDirect() async {
    final app = context.read<AppState>();
    final roots = await app.importService.storageRoots();
    if (!mounted) return;
    final picked = await showFolderBrowser(
      context,
      initialPath: roots.isNotEmpty ? roots.first : '/storage/emulated/0',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _busy = true;
      _message = '正在查找 UniDic…';
    });
    final candidates = await app.importService.findUnidicFolders(picked);
    if (!mounted) return;
    if (candidates.isEmpty) {
      setState(() {
        _busy = false;
        _message = '未找到包含 sys.dic 与 dicrc 的文件夹';
      });
      return;
    }
    final directCandidates = [
      for (final path in candidates)
        UnidicCandidate(uri: '', path: path, name: path),
    ];
    final UnidicCandidate? chosen = directCandidates.length == 1
        ? directCandidates.first
        : await _chooseCandidate(directCandidates);
    if (!mounted) return;
    setState(() => _busy = false);
    if (chosen == null) return;
    await app.updateConfig(app.config.copyWith(unidicPath: chosen.path));
    setState(() => _message = 'UniDic：${chosen.path}');
  }

  Future<void> _pickUnidicSaf() async {
    final app = context.read<AppState>();
    setState(() {
      _busy = true;
      _message = '正在枚举文件夹…';
    });
    final candidates = await app.importService.pickUnidicCandidates();
    if (!mounted) return;
    if (candidates.isEmpty) {
      setState(() {
        _busy = false;
        _message = '未在所选文件夹中找到 UniDic';
      });
      return;
    }
    final chosen = candidates.length == 1
        ? candidates.first
        : await _chooseCandidate(candidates);
    if (chosen == null) {
      setState(() => _busy = false);
      return;
    }
    setState(() => _message = '正在复制 UniDic…');
    final copied = await app.importService.copyUnidicCandidate(chosen);
    if (!mounted) return;
    if (copied == null) {
      setState(() {
        _busy = false;
        _message = '复制失败';
      });
      return;
    }
    final nested = app.importService.findNestedUnidic(copied) ?? copied;
    await app.updateConfig(app.config.copyWith(unidicPath: nested));
    setState(() {
      _busy = false;
      _message = 'UniDic 已复制并设置：$nested';
    });
  }

  Future<UnidicCandidate?> _chooseCandidate(List<UnidicCandidate> candidates) {
    return showDialog<UnidicCandidate>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('选择 UniDic 文件夹'),
        children: [
          for (final candidate in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(candidate),
              child: Text(candidate.path),
            ),
        ],
      ),
    );
  }
}

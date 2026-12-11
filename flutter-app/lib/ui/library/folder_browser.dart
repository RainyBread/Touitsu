import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../theme/tokens.dart';

Future<String?> showFolderBrowser(
  BuildContext context, {
  required String initialPath,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => FolderBrowserDialog(initialPath: initialPath),
  );
}

class FolderBrowserDialog extends StatefulWidget {
  const FolderBrowserDialog({super.key, required this.initialPath});

  final String initialPath;

  @override
  State<FolderBrowserDialog> createState() => _FolderBrowserDialogState();
}

class _FolderBrowserDialogState extends State<FolderBrowserDialog> {
  late String _path;
  List<String> _directories = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _path = widget.initialPath;
    _reload();
  }

  void _reload() {
    try {
      final entries = Directory(_path).listSync(followLinks: false);
      final dirs = <String>[
        for (final entity in entries)
          if (entity is Directory) entity.path,
      ]..sort((a, b) => p.basename(a).toLowerCase().compareTo(
            p.basename(b).toLowerCase(),
          ));
      setState(() {
        _directories = dirs;
        _error = null;
      });
    } on FileSystemException catch (error) {
      setState(() {
        _directories = const [];
        _error = '无法读取：${error.message}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final parent = p.dirname(_path);
    final screen = MediaQuery.sizeOf(context);
    return AlertDialog(
      title: const Text('选择文件夹'),
      content: SizedBox(
        width: math.min(560, screen.width - 48),
        height: math.min(520, screen.height - 220),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: palette.surfaceHover,
                borderRadius: BorderRadius.circular(TouitsuTokens.radiusSm),
              ),
              child: Text(
                _path,
                style: const TextStyle(fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: parent != _path && parent.isNotEmpty
                      ? () {
                          setState(() => _path = parent);
                          _reload();
                        }
                      : null,
                  icon: const Icon(Icons.arrow_upward, size: 18),
                  label: const Text('上一级'),
                ),
                const Spacer(),
                Text(
                  '${_directories.length} 个子文件夹',
                  style: TextStyle(fontSize: 12, color: palette.textSecondary),
                ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: palette.danger),
                ),
              ),
            Expanded(
              child: ListView.builder(
                itemCount: _directories.length,
                itemBuilder: (context, index) {
                  final directory = _directories[index];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.folder_outlined, size: 20),
                    title: Text(
                      p.basename(directory),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () {
                      setState(() => _path = directory);
                      _reload();
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_path),
          child: const Text('选择此文件夹'),
        ),
      ],
    );
  }
}

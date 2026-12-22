import 'package:flutter/material.dart' hide SearchController;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../../state/search_controller.dart';
import '../library/library_page.dart';
import '../search/search_screen.dart';
import '../selection/selection_layer.dart';
import '../selection/selection_controller.dart';
import '../theme/tokens.dart';
import 'settings_sheet.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    final search = context.read<SearchController>();
    final selection = context.read<SelectionController>();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () {
          selection.handleEscape();
        },
        const SingleActivator(LogicalKeyboardKey.slash): () {
          final focusContext = FocusManager.instance.primaryFocus?.context;
          final editingText =
              focusContext?.widget is EditableText ||
              focusContext?.findAncestorWidgetOfExactType<EditableText>() !=
                  null;
          if (editingText) {
            return;
          }
          if (_tab != 0) setState(() => _tab = 0);
          search.requestSearchFocus();
        },
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(
            children: [
              Column(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: palette.surface,
                      border: Border(bottom: BorderSide(color: palette.border)),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: SizedBox(
                        height: 56,
                        child: Row(
                          children: [
                            const SizedBox(width: 16),
                            Text(
                              'Touitsu',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: palette.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '統一辞書',
                              style: TextStyle(
                                fontSize: 12,
                                color: palette.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 24),
                            _TabButton(
                              label: '查词',
                              selected: _tab == 0,
                              onTap: () => setState(() => _tab = 0),
                            ),
                            _TabButton(
                              label: '词典库',
                              selected: _tab == 1,
                              onTap: () => setState(() => _tab = 1),
                            ),
                            const Spacer(),
                            PopupMenuButton<String>(
                              tooltip: '主题',
                              icon: Icon(
                                app.ui.themeMode == 'dark'
                                    ? Icons.dark_mode_outlined
                                    : app.ui.themeMode == 'light'
                                    ? Icons.light_mode_outlined
                                    : Icons.brightness_auto_outlined,
                              ),
                              onSelected: (mode) {
                                app.updateUi(app.ui.copyWith(themeMode: mode));
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'system',
                                  child: Text('跟随系统'),
                                ),
                                PopupMenuItem(
                                  value: 'light',
                                  child: Text('浅色'),
                                ),
                                PopupMenuItem(value: 'dark', child: Text('深色')),
                              ],
                            ),
                            IconButton(
                              tooltip: '设置',
                              icon: const Icon(Icons.settings_outlined),
                              onPressed: () => showDialog<void>(
                                context: context,
                                builder: (_) => const SettingsSheet(),
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: IndexedStack(
                      index: _tab,
                      children: const [SearchScreen(), LibraryPage()],
                    ),
                  ),
                ],
              ),
              const SelectionLayer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = Theme.of(context).brightness == Brightness.dark
        ? TouitsuPalette.dark
        : TouitsuPalette.light;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? palette.brand : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? palette.brand : palette.textSecondary,
          ),
        ),
      ),
    );
  }
}

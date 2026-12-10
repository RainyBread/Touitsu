import 'package:flutter/material.dart' hide SearchController;
import 'package:provider/provider.dart';

import 'core/catalog/catalog_repository.dart';
import 'core/config/app_config.dart';
import 'core/state/ui_state.dart';
import 'core/storage/app_paths.dart';
import 'state/app_state.dart';
import 'state/search_controller.dart';
import 'ui/shell/home_page.dart';
import 'ui/selection/selection_controller.dart';
import 'ui/theme/tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final paths = await AppPaths.load();
  final catalog = CatalogRepository.open(paths.catalogDb);
  final configStore = ConfigStore(paths.configFile);
  final uiStore = UiStateStore(paths.uiStateFile);
  final app = AppState(
    paths: paths,
    catalog: catalog,
    configStore: configStore,
    uiStore: uiStore,
    config: configStore.load(),
    ui: uiStore.load(),
  );
  final search = SearchController(app);
  final selection = SelectionController();
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: search),
        ChangeNotifierProvider.value(value: selection),
      ],
      child: const TouitsuApp(),
    ),
  );
}

class TouitsuApp extends StatelessWidget {
  const TouitsuApp({super.key});

  @override
  Widget build(BuildContext context) {
    final mode = context.watch<AppState>().ui.themeMode;
    final themeMode = switch (mode) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    return MaterialApp(
      title: 'Touitsu 統一辞書',
      debugShowCheckedModeBanner: false,
      theme: TouitsuTheme.build(TouitsuPalette.light),
      darkTheme: TouitsuTheme.build(TouitsuPalette.dark, dark: true),
      themeMode: themeMode,
      home: const _Bootstrap(),
    );
  }
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap();

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  late Future<void> _future;

  @override
  void initState() {
    super.initState();
    _future = context.read<AppState>().initialize();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Touitsu 統一辞書'),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('启动失败：${snapshot.error}'),
              ),
            ),
          );
        }
        return const HomePage();
      },
    );
  }
}

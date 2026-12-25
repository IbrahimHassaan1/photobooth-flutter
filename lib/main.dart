/// Photo Booth application entry point.
///
/// Boot order (all setup completes before first paint so AC-01 launch never
/// races the DB/adapter): load settings → open repository → build manager →
/// wire AppState + BoothController → runApp.
library;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'app/settings_store.dart';
import 'camera/camera_manager.dart';
import 'domain/camera_models.dart';
import 'pipeline/booth_controller.dart';
import 'pipeline/diagnostics.dart';
import 'pipeline/photo_repository.dart';
import 'pipeline/strip_renderer.dart';
import 'ui/app_state.dart';
import 'ui/booth_screen.dart';
import 'ui/camera_select_screen.dart';
import 'ui/gallery_screen.dart';
import 'ui/settings_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = await AppSettings.load();
  final diagnostics = DiagnosticsLog();
  diagnostics.log('app.launch', {'photosDir': settings.photosDir});

  final repository = await PhotoRepository.open(settings.photosDir);
  final manager = CameraManager(diagnostics: diagnostics);
  final appState = AppState(settings: settings, manager: manager);
  final booth = BoothController(
    manager: manager,
    repository: repository,
    diagnostics: diagnostics,
    stripRenderer: const StripRenderer(),
    template: StripTemplate(),
    initialConfig: settings.boothConfig,
  );
  appState.bootstrap();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppSettings>.value(value: settings),
        Provider<DiagnosticsLog>.value(value: diagnostics),
        Provider<PhotoRepository>.value(value: repository),
        Provider<CameraManager>.value(value: manager),
        ChangeNotifierProvider<AppState>.value(value: appState),
        ChangeNotifierProvider<BoothController>.value(value: booth),
      ],
      child: const PhotoBoothApp(),
    ),
  );
}

class PhotoBoothApp extends StatelessWidget {
  const PhotoBoothApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Photo Booth',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2196F3)),
        useMaterial3: true,
        visualDensity: VisualDensity.adaptivePlatformDensity,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  static const _titles = ['Cameras', 'Booth', 'Gallery', 'Settings'];

  @override
  Widget build(BuildContext context) {
    final kind = context.watch<AppState>().kind;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_index]),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(kind.label,
                  style: Theme.of(context).textTheme.labelMedium),
            ),
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: const [
          CameraSelectScreen(),
          BoothScreen(),
          GalleryScreen(),
          SettingsScreen(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.usb), label: 'Cameras'),
          NavigationDestination(
              icon: Icon(Icons.photo_camera), label: 'Booth'),
          NavigationDestination(
              icon: Icon(Icons.photo_library_outlined), label: 'Gallery'),
          NavigationDestination(
              icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}

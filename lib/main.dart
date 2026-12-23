import 'package:flutter/material.dart';
import 'screens/connection_screen.dart';
import 'screens/keyboard_screen.dart';
import 'screens/macros_screen.dart';
import 'screens/touchpad_screen.dart';
import 'services/input_service.dart';
import 'services/macro_engine.dart';
import 'services/macro_storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MouseMacroApp());
}

class MouseMacroApp extends StatelessWidget {
  const MouseMacroApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'محاكي الماوس',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF6750A4),
        brightness: Brightness.dark,
      ),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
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
  late final InputService _inputService;
  late final MacroStorage _macroStorage;
  late final MacroEngine _macroEngine;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _inputService = InputService();
    _macroStorage = MacroStorage(_inputService);
    _macroEngine = MacroEngine(_inputService);
    _inputService.init();
  }

  @override
  void dispose() {
    _macroEngine.stop();
    _macroEngine.dispose();
    _inputService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      ConnectionScreen(inputService: _inputService),
      TouchpadScreen(inputService: _inputService),
      KeyboardScreen(inputService: _inputService),
      MacrosScreen(
        inputService: _inputService,
        macroEngine: _macroEngine,
        macroStorage: _macroStorage,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('محاكي الماوس والتحكم'),
        actions: [
          ListenableBuilder(
            listenable: _inputService,
            builder: (context, _) {
              final ready = _inputService.isReady;
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Chip(
                  avatar: Icon(
                    ready ? Icons.circle : Icons.circle_outlined,
                    size: 12,
                    color: ready ? Colors.green : Colors.orange,
                  ),
                  label: Text(
                    _inputService.status.activeMode.shortLabelAr,
                    style: const TextStyle(fontSize: 12),
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              );
            },
          ),
        ],
      ),
      body: IndexedStack(
        index: _index,
        children: screens,
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.hub_outlined),
            selectedIcon: Icon(Icons.hub),
            label: 'الاتصال',
          ),
          NavigationDestination(
            icon: Icon(Icons.mouse_outlined),
            selectedIcon: Icon(Icons.mouse),
            label: 'الماوس',
          ),
          NavigationDestination(
            icon: Icon(Icons.keyboard_outlined),
            selectedIcon: Icon(Icons.keyboard),
            label: 'المفاتيح',
          ),
          NavigationDestination(
            icon: Icon(Icons.playlist_play_outlined),
            selectedIcon: Icon(Icons.playlist_play),
            label: 'الماكرو',
          ),
        ],
      ),
    );
  }
}

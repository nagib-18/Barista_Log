import 'package:flutter/material.dart';
import 'pages/today_page.dart';
import 'pages/espresso_in_page.dart';
import 'pages/espresso_out_page.dart';
import 'pages/roasts_page.dart';
import 'pages/settings_page.dart';
import 'pages/dashboard_page.dart';
import 'theme.dart';
import 'today_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MaterialApp(
    title: 'Barista Log',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: const MainApp(),
  ));
}

class MainApp extends StatefulWidget {
  const MainApp({super.key});
  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  int _currentIndex = 0;
  late final AppLifecycleListener _lifecycle;

  static const _titles = [
    'Today',
    'Espresso In',
    'Espresso Out',
    'Roasts',
    'Settings'
  ];

  @override
  void initState() {
    super.initState();
    TodayService.refresh();
    // Day may have changed while the app was in the background.
    _lifecycle = AppLifecycleListener(onResume: TodayService.refresh);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _go(int i) => setState(() => _currentIndex = i);

  Widget _buildCurrentPage() {
    switch (_currentIndex) {
      case 1:
        return const EspressoInPage();
      case 2:
        return const EspressoOutPage();
      case 3:
        return const RoastsPage();
      case 4:
        return const SettingsPage();
      default:
        return TodayPage(onNavigate: _go);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_currentIndex]),
        actions: [
          IconButton(
            icon: const Icon(Icons.analytics_outlined),
            tooltip: 'Dashboard',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const DashboardPage()),
            ),
          ),
        ],
      ),
      body: _buildCurrentPage(),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _go,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.today_outlined),
              selectedIcon: Icon(Icons.today),
              label: 'Today'),
          NavigationDestination(
              icon: Icon(Icons.coffee_outlined),
              selectedIcon: Icon(Icons.coffee),
              label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront),
              label: 'Cafés'),
          NavigationDestination(
              icon: Icon(Icons.inventory_2_outlined),
              selectedIcon: Icon(Icons.inventory_2),
              label: 'Beans'),
          NavigationDestination(
              icon: Icon(Icons.settings_outlined),
              selectedIcon: Icon(Icons.settings),
              label: 'Settings'),
        ],
      ),
    );
  }
}

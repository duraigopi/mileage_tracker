import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'providers/bike_provider.dart';
import 'providers/entry_settings.dart';
import 'providers/theme_provider.dart';
import 'screens/home_screen.dart';
import 'screens/analytics_screen.dart';
import 'screens/history_screen.dart';
import 'screens/settings_screen.dart';
import 'services/notification_service.dart';
import 'utils/app_colors.dart';
import 'widgets/app_lock.dart';
import 'widgets/add_odometer_sheet.dart';
import 'widgets/add_fuel_sheet.dart';
import 'widgets/add_maintenance_sheet.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  NotificationService().initialize();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => BikeProvider()),
        ChangeNotifierProvider(create: (_) => EntrySettings()),
        ChangeNotifierProvider(create: (_) => ThemeProvider()),
      ],
      child: AppLock(
        builder: (context, cover) => Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) => MaterialApp(
        builder: cover,
        title: 'RideLog',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.light,
          colorSchemeSeed: const Color(0xFF1B5E20),
          scaffoldBackgroundColor: const Color(0xFFF5F5F5),
          cardColor: Colors.white,
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 1,
            titleTextStyle: TextStyle(
              color: Color(0xFF1B1B1B),
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
            iconTheme: IconThemeData(color: Color(0xFF1B1B1B)),
          ),
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            backgroundColor: Colors.white,
            selectedItemColor: Color(0xFF1B5E20),
            unselectedItemColor: Color(0xFF6E6E6E),
            type: BottomNavigationBarType.fixed,
            elevation: 8,
            selectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            unselectedLabelStyle: TextStyle(fontSize: 12),
          ),
        ),
        darkTheme: ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          colorSchemeSeed: const Color(0xFF4CAF50),
          scaffoldBackgroundColor: const Color(0xFF121212),
          appBarTheme: const AppBarTheme(
            backgroundColor: Color(0xFF1E1E1E),
            surfaceTintColor: Color(0xFF1E1E1E),
            elevation: 0,
            scrolledUnderElevation: 1,
            titleTextStyle: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w700,
            ),
          ),
          bottomNavigationBarTheme: const BottomNavigationBarThemeData(
            backgroundColor: Color(0xFF1E1E1E),
            selectedItemColor: Color(0xFF4CAF50),
            unselectedItemColor: Color(0xFF9E9E9E),
            type: BottomNavigationBarType.fixed,
            elevation: 8,
            selectedLabelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            unselectedLabelStyle: TextStyle(fontSize: 12),
          ),
          cardColor: const Color(0xFF1E1E1E),
        ),
        themeMode: themeProvider.themeMode,
        home: const MainShell(),
        ),
        ),
      ),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  int _currentIndex = 0;

  bool _historySearchActive = false;
  bool _notificationRationaleChecked = false;

  /// Reloads on return from the background: the day may have changed since,
  /// which moves today's figures and can make a service reminder due.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onRestart: _refresh);
    // Loading notifies listeners, which is not allowed during a build
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final provider = context.read<BikeProvider>();
    final settings = context.read<EntrySettings>();
    await provider.loadData();
    unawaited(provider.notifyServicesDue());
    final added = await provider.addDayStartOnOpen(settings);
    if (added == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text("Added today's start: ${added.toStringAsFixed(1)} km")),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _switchToTab(int index) {
    setState(() {
      _currentIndex = index;
      // Leaving History closes any in-progress search rather than leaving it
      // active in the background.
      if (index != 2) _historySearchActive = false;
    });
  }

  void _toggleHistorySearch() {
    setState(() => _historySearchActive = !_historySearchActive);
  }

  Future<void> _maybeShowNotificationRationale() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool('notification_rationale_shown') ?? false) return;
    await prefs.setBool('notification_rationale_shown', true);
    if (!mounted) return;

    final allow = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Stay on top of maintenance'),
        content: const Text(
          'RideLog can notify you when a service reminder you set (like an oil '
          'change) becomes due. Allow notifications?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Not now')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Allow')),
        ],
      ),
    );
    if (allow == true) {
      await NotificationService().requestPermission();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_notificationRationaleChecked) {
      _notificationRationaleChecked = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeShowNotificationRationale());
    }

    final screens = [
      HomeScreen(onViewAllHistory: () => _switchToTab(2)),
      const AnalyticsScreen(),
      HistoryScreen(showSearch: _historySearchActive),
    ];

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_historySearchActive) {
          _toggleHistorySearch();
          return;
        }
        if (_currentIndex != 0) return _switchToTab(0);
        final shouldExit = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Text('Exit RideLog?'),
            content: const Text('Are you sure you want to exit?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Exit')),
            ],
          ),
        );
        if (shouldExit == true && context.mounted) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_currentIndex == 0) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.asset('assets/icon.png', width: 32, height: 32),
              ),
              const SizedBox(width: 10),
            ],
            Flexible(child: Text(['RideLog', 'Analytics', 'History'][_currentIndex], overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          if (_currentIndex == 0) ...[
            IconButton(
              icon: const Icon(Icons.settings_outlined, size: 22),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
              tooltip: 'Settings',
            ),
            Padding(
              padding: EdgeInsets.only(right: 8),
              child: Icon(Icons.two_wheeler, size: 26, color: AppColors.of(context).ink(const Color(0xFF1B5E20))),
            ),
          ],
          if (_currentIndex == 2)
            IconButton(
              icon: Icon(_historySearchActive ? Icons.close : Icons.search),
              onPressed: _toggleHistorySearch,
              tooltip: _historySearchActive ? 'Close search' : 'Search',
            ),
        ],
      ),
      body: context.select<BikeProvider, bool>((p) => p.loadFailed)
          ? _buildLoadError()
          : screens[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _switchToTab,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Home'),
          BottomNavigationBarItem(icon: Icon(Icons.analytics_rounded), label: 'Analytics'),
          BottomNavigationBarItem(icon: Icon(Icons.history_rounded), label: 'History'),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddEntryOptions(context),
        backgroundColor: const Color(0xFF1B5E20),
        foregroundColor: Colors.white,
        elevation: 4,
        child: const Icon(Icons.add, size: 28),
      ),
    ),
    );
  }

  Widget _buildLoadError() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 64, color: AppColors.of(context).ink(Colors.red)),
            const SizedBox(height: 16),
            const Text("Couldn't load your entries", style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            const Text(
              'This does not mean they were deleted. If trying again does not help, restart the app.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.read<BikeProvider>().loadData(),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }

  void _showAddEntryOptions(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        // Scrolls when large text makes it taller than a sheet may be
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey.shade400, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 24),
            const Text('New Entry', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(child: _buildEntryOption(
                  icon: Icons.speed, label: 'Odometer\nReading', color: const Color(0xFF2196F3),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Future.delayed(const Duration(milliseconds: 250));
                    if (mounted) _showOdometerSheet(context);
                  },
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildEntryOption(
                  icon: Icons.local_gas_station, label: 'Fuel\nEntry', color: const Color(0xFFFF6D00),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Future.delayed(const Duration(milliseconds: 250));
                    if (mounted) _showFuelSheet(context);
                  },
                )),
                const SizedBox(width: 12),
                Expanded(child: _buildEntryOption(
                  icon: Icons.build, label: 'Maintenance', color: const Color(0xFF7B1FA2),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Future.delayed(const Duration(milliseconds: 250));
                    if (mounted) _showMaintenanceSheet(context);
                  },
                )),
              ],
            ),
            const SizedBox(height: 16),
          ],
        ),
        ),
      ),
    );
  }

  Widget _buildEntryOption({
    required IconData icon, required String label, required Color color, required VoidCallback onTap,
  }) {
    color = AppColors.of(context).ink(color);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 28),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withValues(alpha: 0.2)),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.15), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 32),
            ),
            const SizedBox(height: 12),
            // Shrinks rather than breaking "Maintenance" in two
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Theme.of(context).textTheme.bodyMedium?.color, height: 1.3)),
            ),
          ],
        ),
      ),
    );
  }

  void _showOdometerSheet(BuildContext context) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: const AddOdometerSheet()),
    );
  }

  void _showFuelSheet(BuildContext context) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: const AddFuelSheet()),
    );
  }

  void _showMaintenanceSheet(BuildContext context) {
    final provider = context.read<BikeProvider>();
    showModalBottomSheet(
      context: context, isScrollControlled: true, backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider.value(value: provider, child: const AddMaintenanceSheet()),
    );
  }
}

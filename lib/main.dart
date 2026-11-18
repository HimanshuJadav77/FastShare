import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/services/service_registry.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
import 'package:fastshare/ui/screens/splash_screen.dart';
import 'package:fastshare/ui/screens/home_screen.dart';
import 'package:fastshare/ui/screens/discovery_screen.dart';
import 'package:fastshare/ui/screens/transfer_dashboard.dart';
import 'package:fastshare/ui/screens/history_screen.dart';
import 'package:fastshare/ui/screens/settings_screen.dart';
import 'package:fastshare/ui/widgets/shared/error_boundary.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/theme/app_animations.dart';

/// Backward-compatible alias for existing tests and legacy references
ProviderContainer get appProviderContainer => ServiceRegistry.container;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    UncontrolledProviderScope(
      container: ServiceRegistry.container,
      child: const GlobalErrorBoundary(
        child: FastShareApp(),
      ),
    ),
  );
}

class FastShareApp extends ConsumerWidget {
  const FastShareApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeProvider);

    return MaterialApp(
      title: 'Fast Share',
      debugShowCheckedModeBanner: false,
      navigatorKey: ServiceRegistry.navigatorKey,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      initialRoute: '/splash',
      onGenerateRoute: (settings) {
        Widget page;
        switch (settings.name) {
          case '/splash':
            page = const SplashScreen();
            break;
          case '/':
          case '/home':
            page = const AdaptiveScaffold();
            break;
          case '/discovery':
            page = const DiscoveryScreen();
            break;
          case '/dashboard':
            page = const TransferDashboard();
            break;
          case '/history':
            page = const HistoryScreen();
            break;
          case '/settings':
            page = const SettingsScreen();
            break;
          default:
            page = const HomeScreen();
        }

        return AppAnimations.createRoute(page);
      },
    );
  }
}

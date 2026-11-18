import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/transfer/share_intent_service.dart';
import 'package:fastshare/ui/theme/app_theme.dart';
import 'package:fastshare/ui/screens/home_screen.dart';
import 'package:fastshare/ui/screens/discovery_screen.dart';
import 'package:fastshare/ui/screens/transfer_dashboard.dart';
import 'package:fastshare/ui/screens/history_screen.dart';
import 'package:fastshare/ui/screens/settings_screen.dart';
import 'package:fastshare/ui/widgets/shared/fast_share_logo.dart';

class NavigationIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void setIndex(int index) => state = index;
}

final navigationIndexProvider = NotifierProvider<NavigationIndexNotifier, int>(
  NavigationIndexNotifier.new,
);

/// Adaptive Scaffold delivering Material 3 NavigationBar on Mobile (< 720dp)
/// and a persistent NavigationRail on Desktop/Tablet (>= 720dp).
class AdaptiveScaffold extends ConsumerStatefulWidget {
  const AdaptiveScaffold({super.key});

  @override
  ConsumerState<AdaptiveScaffold> createState() => _AdaptiveScaffoldState();
}

class _AdaptiveScaffoldState extends ConsumerState<AdaptiveScaffold> {
  late final PageController _pageController;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(
      initialPage: ref.read(navigationIndexProvider),
    );
    ShareIntentService().init((sharedPaths) {
      if (!mounted || sharedPaths.isEmpty) return;
      _handleFiles(sharedPaths);
    });
  }

  void _handleFiles(List<String> paths) async {
    if (paths.isEmpty) return;
    final conn = ref.read(appConnectionProvider);
    if (conn.isConnected) {
      ref
          .read(navigationIndexProvider.notifier)
          .setIndex(2); // Transfer Dashboard
      final result = await ref.read(sendFilesUseCaseProvider).call(paths);
      if (!mounted) return;
      result.when(
        success: (count) => context.showAppSnackBar(
          'Sending $count File${count == 1 ? "" : "s"}',
        ),
        error: (f) => context.showAppSnackBar(f.message, isError: true),
      );
    } else {
      ref.read(navigationIndexProvider.notifier).setIndex(1); // Radar Discovery
      context.showAppSnackBar(
        '${paths.length} Files Ready. Connect Device First.',
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    ShareIntentService().dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(navigationIndexProvider, (prev, next) {
      if (_pageController.hasClients && _pageController.page?.round() != next) {
        _pageController.animateToPage(
          next,
          duration: const Duration(milliseconds: 300),
          curve: Curves.fastLinearToSlowEaseIn,
        );
      }
    });

    final currentIndex = ref.watch(navigationIndexProvider);
    final ext = context.appColors;
    final isDesktop =
        (Platform.isWindows || Platform.isMacOS || Platform.isLinux) &&
        MediaQuery.sizeOf(context).width >= 720;

    const pages = <Widget>[
      HomeScreen(),
      DiscoveryScreen(),
      TransferDashboard(),
      HistoryScreen(),
      SettingsScreen(),
    ];

    final Widget mainScaffold;

    if (isDesktop) {
      // ── Desktop / PC Layout (NavigationRail) ──
      mainScaffold = Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: currentIndex,
                onDestinationSelected: (index) {
                  ref.read(navigationIndexProvider.notifier).setIndex(index);
                },
                labelType: NavigationRailLabelType.none,
                leading: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: FastShareLogo(size: 42, showGlow: true),
                ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home_rounded),
                    label: Text('Home'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.radar_outlined),
                    selectedIcon: Icon(Icons.radar_rounded),
                    label: Text('Radar'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.swap_vertical_circle_outlined),
                    selectedIcon: Icon(Icons.swap_vertical_circle_rounded),
                    label: Text('Transfer'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.history_outlined),
                    selectedIcon: Icon(Icons.history_rounded),
                    label: Text('History'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.tune_outlined),
                    selectedIcon: Icon(Icons.tune_rounded),
                    label: Text('Settings'),
                  ),
                ],
              ),
              const VerticalDivider(
                width: 1,
                thickness: 1,
                color: Color(0x1FFFFFFF),
              ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const BouncingScrollPhysics(),
                  onPageChanged: (index) {
                    if (ref.read(navigationIndexProvider) != index) {
                      ref
                          .read(navigationIndexProvider.notifier)
                          .setIndex(index);
                    }
                  },
                  children: pages,
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      // ── Mobile Layout (Floating Island Navigation Bar in Air) ──
      mainScaffold = Scaffold(
        backgroundColor: Colors.black,
        extendBody: true,
        drawer: _buildDrawer(context, ref, currentIndex, ext),
        body: PageView(
          controller: _pageController,
          physics: const BouncingScrollPhysics(),
          onPageChanged: (index) {
            if (ref.read(navigationIndexProvider) != index) {
              ref.read(navigationIndexProvider.notifier).setIndex(index);
            }
          },
          children: pages,
        ),
        bottomNavigationBar: _buildFloatingBottomBar(
          context,
          ref,
          currentIndex,
          ext,
        ),
      );
    }

    return mainScaffold;
  }

  Widget _buildFloatingBottomBar(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
    AppThemeExtension ext,
  ) {
    const double barHeight = 62.0;
    const double innerPadding = 5.0;
    const double indicatorHeight = barHeight - (innerPadding * 2); // 52.0dp

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: Container(
          height: barHeight,
          decoration: BoxDecoration(
            color: const Color(0xF2121217),
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: const Color(0x33FFFFFF), width: 0.8),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.7),
                blurRadius: 30,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.all(innerPadding),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final double tabWidth =
                    constraints.maxWidth / _destinations.length;
                final double alignmentX =
                    -1.0 + (currentIndex * (2.0 / (_destinations.length - 1)));

                return Stack(
                  children: [
                    // ── Sliding selected container indicator (expanded vertically with only minor padding) ──
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment(alignmentX, 0.0),
                      child: Container(
                        width: tabWidth,
                        height: indicatorHeight,
                        decoration: BoxDecoration(
                          color: ext.primaryOrange.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(100),
                          border: Border.all(
                            color: ext.primaryOrange.withValues(alpha: 0.45),
                            width: 0.8,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: ext.primaryOrange.withValues(alpha: 0.16),
                              blurRadius: 14,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                    ),

                    // ── Interactive tab icons row ──
                    Row(
                      children: List.generate(_destinations.length, (index) {
                        final dest = _destinations[index];
                        final isSelected = index == currentIndex;

                        return Expanded(
                          child: Semantics(
                            button: true,
                            selected: isSelected,
                            label: dest.tooltip,
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(100),
                                splashColor: ext.primaryOrange.withValues(
                                  alpha: 0.1,
                                ),
                                highlightColor: Colors.transparent,
                                onTap: () {
                                  if (index != currentIndex) {
                                    HapticFeedback.lightImpact();
                                    ref
                                        .read(navigationIndexProvider.notifier)
                                        .setIndex(index);
                                  }
                                },
                                child: SizedBox(
                                  height: indicatorHeight,
                                  child: Center(
                                    child: AnimatedScale(
                                      scale: isSelected ? 1.08 : 1.0,
                                      duration: const Duration(
                                        milliseconds: 200,
                                      ),
                                      curve: Curves.easeOutCubic,
                                      child: Icon(
                                        isSelected
                                            ? dest.selectedIcon
                                            : dest.icon,
                                        color: isSelected
                                            ? AppTheme.primaryOrange
                                            : Colors.white60,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDrawer(
    BuildContext context,
    WidgetRef ref,
    int currentIndex,
    AppThemeExtension ext,
  ) {
    final settings = ref.watch(settingsProvider);
    final conn = ref.watch(appConnectionProvider);

    return Drawer(
      backgroundColor: const Color(0xFF0D0D11),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Row(
                children: [
                  const FastShareLogo(size: 42, showGlow: true),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'FastShare',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.4,
                          ),
                        ),
                        Text(
                          settings.deviceName,
                          style: TextStyle(fontSize: 12, color: ext.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(color: Color(0x1AFFFFFF), height: 1),
            const SizedBox(height: 8),
            _buildDrawerTile(
              context,
              ref,
              index: 0,
              currentIndex: currentIndex,
              title: 'Home',
              icon: Icons.home_outlined,
              selectedIcon: Icons.home_rounded,
              ext: ext,
            ),
            _buildDrawerTile(
              context,
              ref,
              index: 1,
              currentIndex: currentIndex,
              title: 'Radar',
              icon: Icons.radar_outlined,
              selectedIcon: Icons.radar_rounded,
              ext: ext,
            ),
            _buildDrawerTile(
              context,
              ref,
              index: 2,
              currentIndex: currentIndex,
              title: 'Transfer',
              icon: Icons.swap_vertical_circle_outlined,
              selectedIcon: Icons.swap_vertical_circle_rounded,
              ext: ext,
            ),
            _buildDrawerTile(
              context,
              ref,
              index: 3,
              currentIndex: currentIndex,
              title: 'History',
              icon: Icons.history_outlined,
              selectedIcon: Icons.history_rounded,
              ext: ext,
            ),
            _buildDrawerTile(
              context,
              ref,
              index: 4,
              currentIndex: currentIndex,
              title: 'Settings',
              icon: Icons.tune_outlined,
              selectedIcon: Icons.tune_rounded,
              ext: ext,
            ),
            const Spacer(),
            const Divider(color: Color(0x1AFFFFFF), height: 1),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF14141A),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0x1AFFFFFF),
                    width: 0.8,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: conn.isConnected ? ext.success : ext.textMuted,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        conn.isConnected
                            ? 'Connected: ${conn.connectedDevice?.deviceName}'
                            : 'Status: Ready',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: conn.isConnected ? ext.success : ext.textMuted,
                        ),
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

  Widget _buildDrawerTile(
    BuildContext context,
    WidgetRef ref, {
    required int index,
    required int currentIndex,
    required String title,
    required IconData icon,
    required IconData selectedIcon,
    required AppThemeExtension ext,
  }) {
    final isSelected = index == currentIndex;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        tileColor: isSelected
            ? ext.primaryOrange.withValues(alpha: 0.15)
            : Colors.transparent,
        leading: Icon(
          isSelected ? selectedIcon : icon,
          color: isSelected ? ext.primaryOrange : ext.textMuted,
          size: 20,
        ),
        title: Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            color: isSelected ? Colors.white : Colors.white70,
          ),
        ),
        onTap: () {
          ref.read(navigationIndexProvider.notifier).setIndex(index);
          Navigator.pop(context);
        },
      ),
    );
  }
}

class _NavDestination {
  final IconData icon;
  final IconData selectedIcon;
  final String tooltip;
  const _NavDestination({
    required this.icon,
    required this.selectedIcon,
    required this.tooltip,
  });
}

const _destinations = [
  _NavDestination(
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    tooltip: 'Home',
  ),
  _NavDestination(
    icon: Icons.radar_outlined,
    selectedIcon: Icons.radar_rounded,
    tooltip: 'Radar',
  ),
  _NavDestination(
    icon: Icons.swap_vertical_circle_outlined,
    selectedIcon: Icons.swap_vertical_circle_rounded,
    tooltip: 'Transfer',
  ),
  _NavDestination(
    icon: Icons.history_outlined,
    selectedIcon: Icons.history_rounded,
    tooltip: 'History',
  ),
  _NavDestination(
    icon: Icons.tune_outlined,
    selectedIcon: Icons.tune_rounded,
    tooltip: 'Settings',
  ),
];

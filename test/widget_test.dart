import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fastshare/main.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
import 'package:fastshare/ui/screens/home_screen.dart';
import 'package:fastshare/ui/widgets/qr_pair_sheet.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('App smoke test and splash transition', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: FastShareApp(),
      ),
    );

    // Shows FastShare splash title
    expect(find.text('FastShare'), findsWidgets);

    // Advance past splash transition
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    // Verify unslopped Home Screen elements
    expect(find.text('FastShare'), findsWidgets);
    expect(find.text('Scan'), findsWidgets);
    expect(find.text('QR Code'), findsWidgets);
    final storageFinder = find.descendant(of: find.byType(HomeScreen), matching: find.text('Storage'));
    final homeScrollable = find.descendant(of: find.byType(HomeScreen), matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(storageFinder, 200, scrollable: homeScrollable);
    expect(storageFinder, findsOneWidget);
  });

  testWidgets('AdaptiveScaffold renders mobile navigation on mobile', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AdaptiveScaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.byIcon(Icons.radar_outlined), findsOneWidget);
    expect(find.byIcon(Icons.swap_vertical_circle_outlined), findsOneWidget);
    expect(find.byIcon(Icons.history_outlined), findsOneWidget);
    expect(find.byIcon(Icons.tune_outlined), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('AdaptiveScaffold renders NavigationRail on desktop', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AdaptiveScaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Radar screen starts in idle state and does not auto-scan', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AdaptiveScaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap on the Radar destination (index 1) via icon
    await tester.tap(find.byIcon(Icons.radar_outlined));
    await tester.pumpAndSettle();

    // Verify Radar opens in idle state with helper text
    expect(find.text('Tap To Scan'), findsOneWidget);

    // Tap the central radar beacon icon to trigger manual scan
    await tester.tap(find.bySemanticsLabel('Start Radar Device Scan'));
    await tester.pump();

    // Verify scanning status appears
    expect(find.text('Scanning…'), findsOneWidget);
  });

  testWidgets('QrPairSheet renders secure pairing view with token and Radar action', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: QrPairSheet(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('QR'), findsOneWidget);
    expect(find.text('Security Token'), findsOneWidget);
    // IP tab completely removed for security
    expect(find.text('IP'), findsNothing);
    // Desktop restricts camera scanning and provides direct Radar navigation
    expect(find.text('Radar'), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:fastshare/main.dart';
import 'package:fastshare/ui/adaptive/adaptive_scaffold.dart';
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
    expect(find.byIcon(Icons.qr_code_2_rounded), findsWidgets);
    expect(find.text('Tap To Scan'), findsWidgets);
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
    expect(find.byIcon(Icons.swap_vertical_circle_outlined), findsOneWidget);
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

  testWidgets('Share screen starts in idle state and does not auto-scan', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: AdaptiveScaffold(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Verify Share screen opens cleanly in idle state with inline Radar
    expect(find.byIcon(Icons.home_rounded), findsOneWidget);
    expect(find.text('Tap To Scan'), findsOneWidget);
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

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/transfer/background_service.dart';
import 'package:fastshare/core/utilities/permission_helper.dart';
import 'package:fastshare/ui/widgets/shared/fast_share_logo.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  @override
  void initState() {
    super.initState();
    _initializeApp();
  }

  Future<void> _initializeApp() async {
    // Initialize background services and request Android storage permissions on load
    if (Platform.isAndroid) {
      BackgroundService().init().catchError((e) {
        debugPrint('[SPLASH] BackgroundService init error: $e');
      });
      await PermissionHelper.requestAppPermissions();
    }

    ref.read(settingsProvider.notifier).loadSettings().catchError((e) {
      debugPrint('[SPLASH] Settings load error: $e');
    });

    ref.read(transferHistoryProvider.notifier).load().catchError((e) {
      debugPrint('[SPLASH] TransferHistory load error: $e');
    });

    // Predictable, smooth branded splash duration
    await Future.delayed(const Duration(milliseconds: 400));

    if (mounted) {
      Navigator.pushReplacementNamed(context, '/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const FastShareLogo(size: 88, showGlow: true),
            const SizedBox(height: 24),
            Text(
              'FastShare',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: Theme.of(context).colorScheme.onSurface,
                letterSpacing: -0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

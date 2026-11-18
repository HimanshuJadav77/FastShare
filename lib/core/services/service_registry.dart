import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Centralized service registry and provider container locator.
/// Decouples core background and network services from UI entry points (main.dart).
class ServiceRegistry {
  ServiceRegistry._();

  /// Global root navigator key for overlay dialogs and system route jumps
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static ProviderContainer? _container;

  /// Retrieves the active Riverpod container
  static ProviderContainer get container => _container ??= ProviderContainer();

  /// Sets or overrides the active Riverpod container (e.g. for unit/widget tests)
  static set container(ProviderContainer customContainer) {
    _container = customContainer;
  }

  /// Convenience reader to access Riverpod providers from headless services
  static T read<T>(dynamic provider) => container.read<T>(provider as dynamic);

  /// Resets test overrides
  @visibleForTesting
  static void reset() {
    _container?.dispose();
    _container = null;
  }
}

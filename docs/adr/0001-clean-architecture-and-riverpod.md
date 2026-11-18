# ADR 0001: Clean Architecture and Riverpod State Management

## Status
Accepted

## Context
FastShare is a high-speed cross-platform local transfer utility running on Android, Windows, macOS, and Linux. The initial codebase suffered from tight coupling where UI screens directly mutated static state, instantiated sockets inside widgets, and imported `main.dart` for global Riverpod container access (`appProviderContainer`).

## Decision
We adopted a layered Clean Architecture model composed of:
1. **Domain Layer**: Pure entities, models (`DeviceModel`, `TransferRecord`, `TransferItem`), functional failures (`Result<T>`, `Failure`), and use cases (`ConnectDeviceUseCase`, `SendFilesUseCase`, `ScanDevicesUseCase`, etc.).
2. **Data Layer**: Repositories (`ISettingsRepository`, `ITransferHistoryRepository`, `ITransferQueueRepository`) isolating persistence mechanisms (SharedPreferences, local filesystem JSON) from business logic.
3. **Core / Networking Layer**: Transport protocols (TCP socket server, binary protocol parser, CRC32 verification, rate limiter).
4. **Presentation Layer**: Riverpod state notifiers, adaptive responsive scaffold (NavigationBar for mobile, NavigationRail for desktop), and unslopped OLED dark theme.
5. **Dependency Injection**: Centralized `ServiceRegistry` providing container locator pattern and root navigator key without circular UI imports.

## Consequences
- **Positive**:
  - Presentation code no longer accesses disk or network sockets directly.
  - Zero circular dependency warnings between core services and UI.
  - 100% of domain business logic and repositories are unit-testable without a Flutter UI harness.
- **Negative**:
  - Requires maintaining explicit repository interfaces and use case classes.


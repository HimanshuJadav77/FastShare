# ADR 0004: Repository Pattern and Domain Use Cases

## Status
Accepted

## Context
Persistent settings, completed transfer history, and the active transfer queue were previously coupled directly to `SharedPreferences` and ad-hoc filesystem read/write operations embedded within UI widgets and Riverpod state notifiers. This made offline unit testing difficult and prevented swapping underlying storage implementations (such as moving from plain SharedPreferences to encrypted secure storage).

## Decision
We introduced repository interfaces and use cases adhering to the Dependency Inversion Principle (DIP):
1. **Repository Interfaces**:
   - `ISettingsRepository`: Loads and stores device configurations, custom download paths, and last-paired peers.
   - `ITransferHistoryRepository`: Loads, writes, and clears immutable `TransferRecord` audit logs.
   - `ITransferQueueRepository`: Persists pending/transferring/resumable `TransferItem` states across app relaunches.
2. **Domain Use Cases**:
   - `ConnectDeviceUseCase`: Orchestrates peer connection handshake, session persistence, and error mapping to `NetworkFailure`.
   - `SendFilesUseCase`: Validates file paths, creates queue items, registers session metadata, and kicks off transfer worker.
   - `ScanDevicesUseCase`: Manages local device identification and discovery advertising/listening.
   - `ClearHistoryUseCase` & `DeleteHistoryRecordUseCase`: Coordinates audit record removal and syncs persistence.
3. **Functional Result Type**:
   - Replaced unhandled exceptions with sealed `Result<T>` (`Success<T>`, `Error<T>`) and typed domain failures (`NetworkFailure`, `StorageFailure`, `ValidationFailure`, `TransferFailure`).

## Consequences
- **Positive**:
  - UI screens consume domain use cases rather than invoking low-level transport mechanisms.
  - Future swap to `flutter_secure_storage` or SQLite only requires a new implementation of `ISettingsRepository` without touching UI code.
  - Test suites can mock repositories cleanly with fast in-memory implementations.
- **Negative**:
  - Additional boilerplate compared to direct static calls.


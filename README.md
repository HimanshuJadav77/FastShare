# FastShare ⚡

[![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.13+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows-green.svg)](#cross-platform-architecture)
[![State](https://img.shields.io/badge/State-Riverpod%203.0-blue.svg)](https://riverpod.dev)
[![License](https://img.shields.io/badge/License-MIT-orange.svg)](LICENSE)

**FastShare** is a production-grade, local-first peer-to-peer file transfer engine engineered for extreme throughput across **Android** and **Windows Desktop**. Built from the ground up without cloud servers, third-party relays, or telemetry, FastShare saturates local Wi-Fi bandwidth (25MB/s – 65MB/s) through a custom parallel TCP streaming protocol, dedicated Dart background isolates, and hardware-accelerated CRC32 integrity verification.

---

## 📑 Table of Contents
- [Key Features](#-key-features)
- [System Architecture](#-system-architecture)
- [Network Protocol & Wire Framing](#-network-protocol--wire-framing)
- [Technology Stack](#-technology-stack)
- [Codebase Structure](#-codebase-structure)
- [Getting Started & Installation](#-getting-started--installation)
- [Security & Validation](#-security--validation)
- [Automated Testing & Verification](#-automated-testing--verification)

---

## ✨ Key Features

### 📡 Hybrid Peer Discovery
- **Dual-Engine Discovery**: Uses Multicast DNS (`mDNS` / Bonjour) and fallback UDP broadcast on port `45555` to find devices across subnets and diverse router configurations.
- **Auto-Stop Discovery**: Once a peer connects, scanning automatically pauses to eliminate CPU and network overhead.
- **Multi-Device Support**: Allows connecting a second peer manually via the "Scan for Other Devices" action without terminating active sessions.

### 📱 Unified 3-Way Device Pairing
All pairing operations are consolidated into a single modal (`QrPairSheet`):
1. **My Code**: Renders a dynamic, high-contrast QR code encoding device IP and port, accompanied by one-tap clipboard copy.
2. **Scan Camera**: Live camera viewfinder with continuous QR scanning, laser scanline animation, and flashlight toggle on Android/iOS; includes direct IP fallback on desktop.
3. **Direct IP**: Instant manual IP and port input with one-click clipboard paste for enterprise or isolated Wi-Fi setups.

### ⚡ Parallel High-Throughput Transfer Engine
- **Multi-Socket TCP Streaming**: Splits large payloads across up to 4 concurrent TCP sockets bound to port `45556`.
- **Dynamic Chunk Allocation**: Dynamically sizes chunks from 512KB up to 4MB based on file size and runtime memory conditions.
- **Dedicated Background Isolates**: Complete separation of file I/O and network operations from the Flutter UI thread via `isolateSenderEntry` and `isolateReceiverEntry`. Zero dropped UI frames during multi-gigabyte transfers.
- **Hardware-Accelerated CRC32**: Dedicated CRC worker isolate computes table-driven checksums off the main isolate for bit-for-bit file integrity.
- **Atomic `.part` Staging**: Files are streamed into hidden staging files (`.<filename>.part`) and renamed to destination paths only after full length and CRC verification succeed.
- **Resilient Auto-Resume**: Interrupted transfers automatically negotiate byte-aligned chunk boundaries (`START_FROM`) to avoid redownloading verified blocks.
- **Single-Subscription Persistent Control Channel**: Unified bidirectional stream handling for `START_FROM` and `FILE_ACK` prevents Dart socket stream exhaustion.

### 🖥️ Cross-Platform Adaptive UI (Desktop SPA & Mobile)
- **Responsive Layout**: Automatically delivers Material 3 `NavigationBar` on mobile screens (< 720dp) and a persistent `NavigationRail` SPA layout on desktop (≥ 720dp).
- **Desktop Drag-and-Drop**: Drop files anywhere on the desktop window via `desktop_drop` to initiate transfers.
- **Unslopped Aesthetic**: Built with an OLED Black (`#000000`) canvas, Dark Graphite card surfaces (`#111115`), Flame Orange (`#FF6B00`) accents, and a strict "minimal titles" design rule. Floating Action Buttons are exclusively reserved for mobile screens.

### 🔌 Deep Operating System Integrations
- **Android Foreground Service**: Transfers continue uninterrupted when the app is minimized or the screen is locked using `flutter_foreground_task`.
- **Android Share Sheet Receiver**: Send files directly from Android's native system share menu into FastShare via `receive_sharing_intent`.
- **Windows Desktop Runner**: Native 64-bit Windows release executable with custom ATL/C++ system integration.

---

## 🏛 System Architecture

FastShare is built on a 5-layer decoupled architecture ensuring strict separation between UI rendering, reactive business logic, network orchestration, and low-level isolate file I/O:

```
┌────────────────────────────────────────────────────────────────────────┐
│                   Layer 1: Presentation & Adaptive UI                   │
│  - AdaptiveScaffold (Mobile NavigationBar vs Desktop NavigationRail)   │
│  - Screens: HomeScreen, DiscoveryScreen, TransferDashboard, History    │
│  - Widgets: QrPairSheet, FsAppBar, StorageBrowser                      │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ (User Actions & Riverpod Watches)
┌───────────────────────────────────▼────────────────────────────────────┐
│              Layer 2: State Management & Reactive Controllers           │
│  - Riverpod 3.0 Providers & Notifiers                                  │
│  - AppConnection (State coordination & peer lifecycle)                │
│  - TransferQueue & TelemetryNotifier (Moving-average MB/s window)      │
│  - SettingsProvider (Persistent storage & preferences)                 │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ (Commands & Telemetry Streams)
┌───────────────────────────────────▼────────────────────────────────────┐
│                    Layer 3: Networking & Orchestration                 │
│  - DiscoveryService (Hybrid UDP 45555 Broadcast + mDNS ZeroConf)       │
│  - TcpServer (Listens on port 45556 for incoming peer connections)     │
│  - WifiService (Local IP resolution & subnet calculation)              │
│  - InputValidator (Path traversal sanitization & JSON verification)    │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ (Spawns Background Isolates)
┌───────────────────────────────────▼────────────────────────────────────┐
│               Layer 4: Transfer Engine & Isolate Worker Layer           │
│  ┌───────────────────────────────┐   ┌───────────────────────────────┐ │
│  │     isolateSenderEntry        │   │    isolateReceiverEntry       │ │
│  │ - Multi-socket TCP pipelines  │   │ - TCP server client handler   │ │
│  │ - File chunking & backpressure│   │ - Positioned atomic writes    │ │
│  │ - CRC worker isolate bridge   │   │ - Atomic .part -> file rename │ │
│  │ - Persistent FILE_ACK listener│   │ - Single control socket ACK   │ │
│  └───────────────────────────────┘   └───────────────────────────────┘ │
└───────────────────────────────────┬────────────────────────────────────┘
                                    │ (Native OS APIs)
┌───────────────────────────────────▼────────────────────────────────────┐
│                   Layer 5: Platform & System Integration                │
│  - Android: Foreground Service, Share Sheet Intent, Storage Permissions│
│  - Windows: Native x64 Runner, Drag & Drop Desktop Target, File Picker │
└────────────────────────────────────────────────────────────────────────┘
```

---

## 🔄 Network Protocol & Wire Framing

FastShare implements a lightweight, binary-safe control and payload protocol over standard TCP sockets:

### Transfer Sequence Diagram

```mermaid
sequenceDiagram
    autonumber
    participant Sender as Sender (IsolateSender)
    participant Receiver as Receiver (IsolateReceiver)

    Note over Sender,Receiver: Handshake & Configuration
    Sender->>Receiver: TCP Connect on Port 45556 (Control Socket)
    Sender->>Receiver: OFFER_FILE {"type":"OFFER_FILE","id":"...","name":"...","size":104857600,"chunk_size":2097152}
    Note over Receiver: Verify storage capacity & check existing .part file
    Receiver-->>Sender: START_FROM {"type":"START_FROM","index":0,"chunk_size":2097152}

    Note over Sender,Receiver: Parallel Chunk Transmission
    par Parallel Data Sockets (Up to 4 Streams)
        Sender->>Receiver: CHUNK Header: {"type":"CHUNK","id":"...","index":0,"size":2097152,"crc32":14820521}\n
        Sender->>Receiver: [Binary Payload (2MB)]
    and
        Sender->>Receiver: CHUNK Header: {"type":"CHUNK","id":"...","index":1,"size":2097152,"crc32":39482014}\n
        Sender->>Receiver: [Binary Payload (2MB)]
    end

    Note over Receiver: Compute hardware CRC32 per chunk & write to disk at offset
    Note over Sender: Repeat until all chunks dispatched; flush sockets; close data sockets

    Note over Sender,Receiver: Verification & Atomic Promotion
    Note over Receiver: Verify total bytes written == declared size
    Note over Receiver: Rename .<filename>.part -> <filename>
    Receiver-->>Sender: FILE_ACK {"type":"FILE_ACK","id":"...","ok":true}
    Note over Sender: Complete transfer & update local history
```

### Framing Specifications
- **Control Messages**: UTF-8 JSON terminated by `\n` (newline character).
- **Chunk Headers**: JSON metadata containing target file ID, chunk index, byte length, and expected 32-bit CRC.
- **Chunk Payloads**: Raw binary bytes immediately succeeding the newline character, consumed according to the declared byte length before resetting back to header-reading state.

---

## 🛠️ Technology Stack

| Component | Technology / Library | Purpose |
|---|---|---|
| **Framework** | Flutter 3.47+ & Dart 3.13+ | Cross-platform UI and high-performance VM |
| **State Management** | `flutter_riverpod: ^3.1.0` | Reactive state injection, providers, and test isolation |
| **Discovery** | UDP Broadcast & mDNS (`dart:io`) | Zero-configuration local network device discovery |
| **P2P Transfer** | Raw TCP Sockets (`dart:io`) | Low-overhead, high-throughput multi-stream data transfer |
| **Isolates** | Dart `Isolate` & `SendPort`/`ReceivePort` | Complete offloading of I/O, CRC, and socket management |
| **Foreground Service** | `flutter_foreground_task: ^9.2.2` | Uninterrupted background operation on Android |
| **Pairing & Scanner** | `qr_flutter: ^4.1.0` & `mobile_scanner: ^7.5.0` | Instant visual device handshake and camera reticle |
| **Drag & Drop** | `desktop_drop: ^0.4.4` | Desktop drag-and-drop file ingestion |
| **Share Sheet** | `receive_sharing_intent: ^1.8.1` | Native Android share sheet intent intake |
| **Styling** | OLED Theme + `google_fonts` | Distraction-free, high-contrast dark aesthetic |

---

## 📂 Codebase Structure

```text
lib/
├── main.dart                          # Application entry point, theme init, Riverpod scope
├── core/
│   ├── connectivity/
│   │   ├── discovery_service.dart     # Hybrid UDP broadcast + mDNS ZeroConf discovery
│   │   └── wifi_service.dart          # Local IP extraction, subnet resolution, Wi-Fi interfaces
│   ├── data/
│   │   └── models/
│   │       └── device_model.dart      # Device model (ID, name, type, IP, port)
│   ├── networking/
│   │   ├── app_connection.dart        # Connection orchestrator, peer lifecycle, state machine
│   │   ├── binary_protocol.dart       # Byte-level payload formatting
│   │   ├── dialog_manager.dart        # Global prompt and permission dialogs
│   │   └── tcp_server.dart            # Multi-client TCP server binding on port 45556
│   ├── providers/
│   │   ├── settings_provider.dart     # SharedPreferences persistence (device name, download path)
│   │   ├── theme_provider.dart        # OLED and dark mode state
│   │   └── transfer_queue_provider.dart # Live reactive transfer queue
│   ├── providers.dart                 # Dependency injection registration
│   ├── security/
│   │   └── input_validator.dart       # Path traversal sanitation and message schema checks
│   ├── transfer/
│   │   ├── adaptive_config.dart       # Dynamic chunk allocation & socket parallelism heuristics
│   │   ├── background_service.dart    # Android notification channel and foreground task
│   │   ├── file_transfer_service.dart # File queue coordinator, isolate dispatcher, telemetry
│   │   ├── isolate_receiver.dart      # Receiver isolate (atomic .part staging, CRC checks)
│   │   ├── isolate_sender.dart        # Sender isolate (parallel streams, persistent control listener)
│   │   ├── protocol_constants.dart    # Wire protocol keys and ports
│   │   ├── share_intent_service.dart  # Android system share menu handler
│   │   ├── transfer_history.dart      # Local transfer log persistence
│   │   ├── transfer_queue.dart        # Queue item models and statuses
│   │   ├── transfer_state_machine.dart# Deterministic connection & transfer state transitions
│   │   └── transfer_telemetry.dart    # Real-time MB/s throughput window calculation
│   └── utilities/
│       ├── crc32.dart                 # Table-driven 32-bit cyclic redundancy check
│       └── fast_logger.dart           # Structured, tagged application logger
└── ui/
    ├── adaptive/
    │   ├── adaptive_file_picker.dart  # Cross-platform file picker and drag-and-drop
    │   ├── adaptive_notifications.dart# Cross-platform system notifications
    │   └── adaptive_scaffold.dart     # NavigationBar (mobile) & NavigationRail (desktop SPA)
    ├── screens/
    │   ├── discovery_screen.dart      # Radar discovery with centered beacon and peer cards
    │   ├── history_screen.dart        # Transfer logs and storage management
    │   ├── home_screen.dart           # Dashboard, quick actions, active peer session card
    │   ├── settings_screen.dart       # Preferences, custom paths, performance tuning
    │   ├── splash_screen.dart         # Clean branding intro and transition
    │   └── transfer_dashboard.dart    # Live transfer queue, pause/resume, and speed meters
    ├── theme/
    │   ├── app_animations.dart        # Micro-interactions, scale-on-tap, laser scanlines
    │   └── app_theme.dart             # OLED theme palette, colors, and typography
    └── widgets/
        ├── camera_qr_scanner.dart     # Backward-compatible router to QR modal
        ├── fs_app_bar.dart            # Unified minimalist header
        └── qr_pair_sheet.dart         # Unified 3-segment modal (My Code, Scan Camera, Direct IP)
```

---

## 🚀 Getting Started & Installation

### Prerequisites
- **Flutter SDK**: `3.47.0` or higher
- **Dart SDK**: `3.13.0` or higher
- **Android**: Android SDK (API 26 / Android 8.0 Oreo or higher)
- **Windows**: Visual Studio 2022 with C++ desktop development tools

### Clone Repository
```bash
git clone https://github.com/HimanshuJadav77/FastShare.git
cd FastShare
flutter pub get
```

### Running on Android
1. Enable USB Debugging on your Android device.
2. Connect both devices to the same Wi-Fi network (or enable Wi-Fi hotspot on one device).
3. Run:
   ```bash
   flutter run -d android
   ```
4. Build Release APK:
   ```bash
   flutter build apk --release
   ```

### Running on Windows Desktop
1. Ensure Developer Mode is enabled in Windows settings.
2. Run:
   ```bash
   flutter run -d windows
   ```
3. Build Release Executable:
   ```bash
   flutter build windows --release
   ```
   The executable is generated at:
   `build\windows\x64\runner\Release\FastShare.exe`

---

## 🔒 Security & Validation

FastShare strictly enforces local security controls:
1. **Input Sanitization**: All file paths received across the socket are stripped of path traversal vectors (`../`, absolute roots, hidden system prefixes) via `InputValidator.sanitizeFileName()`.
2. **Schema Validation**: Control JSON payloads must conform to strict schema types before being processed by the isolate.
3. **Session Token Isolation**: Optional peer session tokens prevent unauthorized discovery interference on shared public networks.
4. **Local Network Privacy**: Zero packets leave the local subnet. No telemetry, crash reports, or cloud pings are transmitted.

---

## 🧪 Automated Testing & Verification

The test suite validates responsive adaptive layouts, isolate communication, and pairing widgets:

```bash
# Run full test suite
flutter test

# Run static analysis
dart analyze
```

---

## 📄 License
This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

Developed with precision by [Himanshu Jadav](https://github.com/HimanshuJadav77).

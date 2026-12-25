<div align="center">
  <img src="assets/logo.png" alt="FastShare Logo" width="128" height="128" />

  # FastShare

  **High-Speed Local Wi-Fi File Sharing for Android & Windows**

  [![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
  [![Dart](https://img.shields.io/badge/Dart-3.10+-0175C2?logo=dart&logoColor=white)](https://dart.dev)
  [![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20Windows-orange.svg)](#supported-platforms)
  [![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

  *Created by **Jadav Himanshu***
</div>

---

**FastShare** is an open-source, local-first peer-to-peer file sharing app for **Android** and **Windows**. It transfers files directly over your local Wi-Fi router or mobile hotspot—no cloud servers, no internet usage, no account required, and zero ads.

---

## Features

- **Router & Hotspot-Adaptive Streaming**: Automatically detects Wi-Fi link speed (Android & Windows) and dynamically tunes parallel TCP streams and flush intervals in real time to maximize speed without overloading weak 2.4 GHz routers or phone hotspots.
- **Built for Thousands of Files**: Uses a background isolate scanner, 50-item sliding-window queue, chunked `SESSION_FILES` batching, debounced persistence, and single-socket reuse for 1-chunk files so sharing 5,000+ photos stays fast, smooth, and crash-free.
- **Consistent Large-File Transfers**: O(1) receive buffering, zero-copy slicing, incremental `.fsmeta` resume tracking, CRC32 integrity verification, and proper UTF-8 filename handling keep multi-GB transfers reliable.
- **Resilient Connection**: Line-buffered control sockets and transfer-aware heartbeat keep the session connected until transfers finish or you explicitly disconnect.
- **Hybrid Discovery & QR Pairing**: Automatic UDP broadcast + mDNS Radar discovery right on the Home screen (auto-stops once connected), plus QR Code / Direct IP pairing.
- **Compact 3-Tab OLED UI**: Clean **Share**, **Transfers**, and **Settings** layout with a compact floating icon-only bottom navigation bar on mobile and a navigation rail + drag-and-drop on Windows.

---

## Guide to Use

### 1. Connect Two Devices
1. Connect both devices (**Android** and/or **Windows**) to the **same Wi-Fi router** or a **mobile hotspot**.
2. Open **FastShare** on both devices.
3. On the **Share** (Home) tab, tap the center **Radar** beacon to scan for nearby devices.
4. Tap a discovered device in the list to connect. *(Scanning stops automatically once connected.)*
   - **Alternative (QR Pairing)**: Tap the **QR Code** icon in the top-right corner of the AppBar to display your code on Desktop/Android, or scan from Android camera.

### 2. Send Files or Folders
1. Once connected, tap the **Send** icon inside the connected device card on the **Share** tab, or open the **Transfers** tab and tap **Add Files** (or drag and drop files/folders onto the **Windows** window).
2. Large folders and batches (1,000–5,000+ files) are scanned in the background and dispatched automatically in 50-file sliding windows.
3. Monitor live progress, speed (`MB/s`), pause/resume, cancel, or retry from the **Transfers** tab.

### 3. Manage Device & Storage
1. Open the **Settings** tab to configure:
   - **Device Name**: Customize how your device appears on Radar.
   - **Save Path**: Choose where received files are saved *(defaults to `Download/FastShare` on Android and `Downloads/FastShare` on Windows)*.

### 4. Disconnect
- Tap the **× (Disconnect)** button on the connected device card (or the power icon in the **Transfers** tab AppBar) to end the session.

---

## Supported Platforms

| Platform | Output / Support |
| --- | --- |
| **Android** | Release APKs (`arm64-v8a`, `armeabi-v7a`, `x86_64`) |
| **Windows** | Native x64 Release (`FastShare.exe`) |

---

## Build from Source

```powershell
# Install dependencies
flutter pub get

# Run static analysis & tests
dart analyze
flutter test

# Build Android release APKs (split per ABI)
flutter build apk --release --split-per-abi

# Build Windows release executable
flutter build windows --release
```

---

## Author

- **Jadav Himanshu** — [GitHub @HimanshuJadav77](https://github.com/HimanshuJadav77)

---

## License

This project is open-source and licensed under the **MIT License**. See the [LICENSE](LICENSE) file for full details.

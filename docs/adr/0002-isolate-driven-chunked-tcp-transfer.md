# ADR 0002: Isolate-Driven Chunked TCP Transfer Engine

## Status
Accepted

## Context
High-speed local file sharing over 5GHz Wi-Fi and Wi-Fi 6 requires sustained throughput exceeding 50 MB/s (400 Mbps). Running file I/O, CRC32 checksum hashing, and TCP socket stream serialization on Flutter's main UI isolate causes severe frame jank, UI freezes, and transfer throttling. Furthermore, network interruptions require resume support without retransmitting previously verified bytes.

## Decision
We implemented a dedicated background Dart Isolate architecture:
1. **Parallel Worker Isolates**: Senders and receivers spawn dedicated background isolates using `Isolate.spawn` and bidirectional `SendPort` / `ReceivePort` message passing.
2. **Dynamic Chunk Sizing**: Adaptive chunk negotiation based on link speed heuristics (1MB on weak connections, 2MB on standard, 4MB on high-speed 5GHz, up to 8MB on Wi-Fi 6).
3. **CRC32 Checksum Validation**: Every chunk is checksummed using a precomputed hardware-friendly table-driven CRC32 algorithm. The receiver validates every incoming frame before emitting an ACK.
4. **Resumable Atomic Staging**: Files are written to `.part` temporary files. Upon resumption, the receiver checks existing byte length and sends `START_FROM` offset. Files are only renamed atomically to their final target once 100% of bytes and CRC32 checks pass.
5. **ACK Stream Single-Subscription Safety**: Senders use single broadcast streams for ACK and EOF frames to prevent `Bad state: Stream has already been listened to` exceptions.

## Consequences
- **Positive**:
  - Zero main thread UI jank; 60/120 FPS UI animation retained throughout transfer.
  - Automatic byte-level resume survives network drops or process interruptions.
  - Corrupt or incomplete frames are detected and discarded before touching permanent storage.
- **Negative**:
  - Isolate communication incurs serialization overhead for control payloads.


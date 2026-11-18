# ADR 0003: Session Tokens and Security Hardening

## Status
Accepted

## Context
Local peer-to-peer file transfer protocols on shared Wi-Fi networks are vulnerable to:
1. Path traversal attacks (e.g. `../../etc/passwd` or `..\..\Windows\System32\cmd.exe`).
2. Replay attacks using expired QR codes.
3. Socket flooding and denial of service (DoS) from rogue local peers.
4. Unauthorized control injection across concurrent sessions.

## Decision
We implemented a multi-layered security hardening strategy:
1. **Recursive Path Traversal Sanitization**: `InputValidator.sanitizeFileName` executes recursive `..` stripping and slash normalization, and `InputValidator.isPathSafe` confirms resolved canonical paths strictly reside within the user's designated download folder.
2. **Cryptographic Session Tokens**: Every accepted connection generates a 256-bit (32-byte) secure random base64url token via `SessionManager`. Every subsequent control frame and file payload must match the active session token.
3. **Sliding-Window Rate Limiting**: `RateLimiter` enforces a maximum of 10 incoming connection requests per 5-second window per remote IP. Exceeded attempts are immediately dropped and logged.
4. **QR Code Pairing Expiration TTL**: QR codes generated for camera pairing embed an `exp` Unix epoch timestamp valid for 10 minutes. Scanners reject expired payloads to mitigate replay attacks.
5. **Message Size and Schema Limits**: Control frames are capped at 64KB, individual field values at 1KB, filenames at 255 characters, and single files at 100GB.

## Consequences
- **Positive**:
  - Malicious filenames cannot escape the storage root or overwrite arbitrary system files.
  - Rouge network scanners cannot flood the TCP server socket.
  - Stale QR codes left on screens cannot be hijacked.
- **Negative**:
  - In-flight TLS encryption is currently deferred due to Dart isolate socket limitations; local Wi-Fi encryption (WPA2/WPA3) provides link-layer confidentiality.


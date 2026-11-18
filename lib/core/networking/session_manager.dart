import 'dart:convert';
import 'dart:math';

/// Manages secure session token generation, validation, and lifecycle.
class SessionManager {
  String _sessionToken = '';

  /// Currently active session token, or empty string if no session.
  String get currentToken => _sessionToken;

  /// Returns true if there is an active session token.
  bool get hasActiveSession => _sessionToken.isNotEmpty;

  /// Generates a cryptographically secure 256-bit (32-byte) session token.
  String generateToken() {
    final rand = Random.secure();
    final values = List<int>.generate(32, (i) => rand.nextInt(256));
    _sessionToken = base64Url.encode(values);
    return _sessionToken;
  }

  /// Sets the active session token (e.g. received from peer during handshake).
  void setToken(String token) {
    _sessionToken = token.trim();
  }

  /// Validates whether the incoming token matches the current session token.
  bool validateToken(String? incomingToken) {
    if (incomingToken == null || incomingToken.isEmpty) return false;
    if (_sessionToken.isEmpty) return false;
    return incomingToken == _sessionToken;
  }

  /// Clears the active session.
  void clear() {
    _sessionToken = '';
  }
}


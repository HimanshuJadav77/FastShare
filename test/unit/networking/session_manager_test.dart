import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/networking/session_manager.dart';

void main() {
  group('SessionManager', () {
    late SessionManager manager;

    setUp(() {
      manager = SessionManager();
    });

    test('starts with empty session token and hasActiveSession false', () {
      expect(manager.currentToken, isEmpty);
      expect(manager.hasActiveSession, isFalse);
    });

    test('generateToken creates 32-byte base64url random string', () {
      final token1 = manager.generateToken();
      expect(token1, isNotEmpty);
      expect(manager.hasActiveSession, isTrue);
      expect(manager.currentToken, equals(token1));

      final manager2 = SessionManager();
      final token2 = manager2.generateToken();
      expect(token1, isNot(equals(token2)));
    });

    test('validateToken verifies equality with active token', () {
      final token = manager.generateToken();
      expect(manager.validateToken(token), isTrue);
      expect(manager.validateToken('invalid-token'), isFalse);
      expect(manager.validateToken(''), isFalse);
      expect(manager.validateToken(null), isFalse);
    });

    test('setToken sets active token directly and trims whitespace', () {
      manager.setToken('  custom-secret-token  ');
      expect(manager.currentToken, equals('custom-secret-token'));
      expect(manager.validateToken('custom-secret-token'), isTrue);
    });

    test('clear resets the active session', () {
      manager.generateToken();
      expect(manager.hasActiveSession, isTrue);

      manager.clear();
      expect(manager.currentToken, isEmpty);
      expect(manager.hasActiveSession, isFalse);
    });
  });
}


import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/utilities/crc32.dart';

void main() {
  group('Crc32 Hardware Table-Driven Algorithm', () {
    test('computes correct checksum for empty input', () {
      final crc = Crc32.compute([]);
      expect(crc, equals(0));
    });

    test('computes standard test vector "123456789"', () {
      final bytes = utf8.encode('123456789');
      final crc = Crc32.compute(bytes);
      expect(crc, equals(260412394));
    });

    test('computes deterministic checksum for binary buffer', () {
      final bytes = [0, 1, 2, 3, 4, 5, 255, 128, 64];
      final crc1 = Crc32.compute(bytes);
      final crc2 = Crc32.compute(bytes);
      expect(crc1, equals(crc2));
      expect(crc1, isNonZero);
    });

    test('detects single-bit mutations in byte stream', () {
      final original = utf8.encode('High-Performance Wi-Fi P2P');
      final mutated = List<int>.from(original);
      mutated[5] ^= 0x01; // flip one bit

      final crcOriginal = Crc32.compute(original);
      final crcMutated = Crc32.compute(mutated);

      expect(crcOriginal, isNot(equals(crcMutated)));
    });
  });
}

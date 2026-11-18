import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/security/input_validator.dart';

void main() {
  group('InputValidator - Path Traversal & Filename Sanitization', () {
    test('removes directory traversal sequences ../ and ..\\', () {
      expect(InputValidator.sanitizeFileName('../../etc/passwd'), equals('__etc_passwd'));
      expect(InputValidator.sanitizeFileName('..\\..\\windows\\system32'), equals('__windows_system32'));
      expect(InputValidator.sanitizeFileName('../../../file.txt'), equals('___file.txt'));
    });

    test('replaces slashes and backslashes with underscores', () {
      expect(InputValidator.sanitizeFileName('folder/subfolder/file.pdf'), equals('folder_subfolder_file.pdf'));
      expect(InputValidator.sanitizeFileName('folder\\subfolder\\file.pdf'), equals('folder_subfolder_file.pdf'));
    });

    test('strips control characters', () {
      expect(InputValidator.sanitizeFileName('file\x00\x07name.jpg'), equals('filename.jpg'));
      expect(InputValidator.sanitizeFileName('bad\x1Ffile\x7F.png'), equals('badfile.png'));
    });

    test('truncates filenames longer than 255 characters', () {
      final longName = 'a' * 300;
      final sanitized = InputValidator.sanitizeFileName(longName);
      expect(sanitized.length, equals(255));
    });
  });

  group('InputValidator - Control Message JSON Validation', () {
    test('rejects messages exceeding 64KB size limit', () {
      final hugeMessage = '{"type":"PING","data":"${'x' * 65536}"}';
      expect(InputValidator.validateControlMessage(hugeMessage), isNull);
    });

    test('rejects non-JSON or malformed strings', () {
      expect(InputValidator.validateControlMessage('NOT_JSON'), isNull);
      expect(InputValidator.validateControlMessage('{type: PING}'), isNull);
    });

    test('rejects messages without type or with unknown types', () {
      expect(InputValidator.validateControlMessage('{"id":"123"}'), isNull);
      expect(InputValidator.validateControlMessage('{"type":"ATTACK"}'), isNull);
      expect(InputValidator.validateControlMessage('{"type":""}'), isNull);
    });

    test('accepts valid PING and PONG messages', () {
      final ping = InputValidator.validateControlMessage('{"type":"PING"}');
      expect(ping, isNotNull);
      expect(ping!['type'], equals('PING'));

      final pong = InputValidator.validateControlMessage('{"type":"PONG"}');
      expect(pong, isNotNull);
      expect(pong!['type'], equals('PONG'));

      final reqRetry = InputValidator.validateControlMessage('{"type":"REQUEST_RETRY","id":"test-id"}');
      expect(reqRetry, isNotNull);
      expect(reqRetry!['type'], equals('REQUEST_RETRY'));

      final retTransfer = InputValidator.validateControlMessage('{"type":"RETRY_TRANSFER","id":"test-id"}');
      expect(retTransfer, isNotNull);
      expect(retTransfer!['type'], equals('RETRY_TRANSFER'));
    });

    test('validates OFFER_FILE payload schema correctly', () {
      const validOffer = '{"type":"OFFER_FILE","id":"f1","name":"doc.pdf","size":1024,"chunks":1,"batch_index":1,"batch_total":1}';
      expect(InputValidator.validateControlMessage(validOffer), isNotNull);

      // Negative file size
      const negativeSize = '{"type":"OFFER_FILE","id":"f1","name":"doc.pdf","size":-5,"chunks":1,"batch_index":1,"batch_total":1}';
      expect(InputValidator.validateControlMessage(negativeSize), isNull);

      // Zero chunks for non-zero file is rejected
      const zeroChunks = '{"type":"OFFER_FILE","id":"f1","name":"doc.pdf","size":100,"chunks":0,"batch_index":1,"batch_total":1}';
      expect(InputValidator.validateControlMessage(zeroChunks), isNull);

      // Zero-byte file with 0 chunks is accepted
      const zeroByteOffer = '{"type":"OFFER_FILE","id":"f1","name":"empty.txt","size":0,"chunks":0,"batch_index":1,"batch_total":1}';
      expect(InputValidator.validateControlMessage(zeroByteOffer), isNotNull);
    });

    test('validates FILE_ACK and FILE_ERR messages', () {
      const validAck = '{"type":"FILE_ACK","id":"f1","ok":true}';
      expect(InputValidator.validateControlMessage(validAck), isNotNull);

      const validErr = '{"type":"FILE_ERR","id":"f1","reason":"io_error"}';
      expect(InputValidator.validateControlMessage(validErr), isNotNull);
    });

    test('validates START_FROM payload schema correctly', () {
      const validStart = '{"type":"START_FROM","index":5,"chunk_size":2097152}';
      final res = InputValidator.validateControlMessage(validStart);
      expect(res, isNotNull);
      expect(res!['index'], equals(5));

      const invalidIndex = '{"type":"START_FROM","index":-1}';
      expect(InputValidator.validateControlMessage(invalidIndex), isNull);
    });

    test('validates CHUNK payload schema correctly', () {
      const validChunk = '{"type":"CHUNK","index":0,"size":524288,"crc32":12345678}';
      expect(InputValidator.validateControlMessage(validChunk), isNotNull);

      const negativeSize = '{"type":"CHUNK","index":0,"size":-10}';
      expect(InputValidator.validateControlMessage(negativeSize), isNull);
    });
  });

  group('InputValidator - isPathSafe Directory Traversal Guard', () {
    test('returns true for paths inside the base directory', () {
      const base = '/downloads/fastshare';
      const target = '/downloads/fastshare/document.pdf';
      expect(InputValidator.isPathSafe(base, target), isTrue);
    });

    test('returns false for paths escaping the base directory', () {
      const base = '/downloads/fastshare';
      const target = '/downloads/system_file.dat';
      expect(InputValidator.isPathSafe(base, target), isFalse);
    });
  });
}

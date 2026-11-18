import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/errors/failures.dart';

void main() {
  group('Result & Failure Types', () {
    test('Success encapsulates data and reports isSuccess true', () {
      const result = Success<int>(42);
      expect(result.isSuccess, isTrue);
      expect(result.isError, isFalse);
      expect(result.data, equals(42));
      expect(result.dataOrNull, equals(42));
      expect(result.failureOrNull, isNull);
    });

    test('Error encapsulates Failure and reports isError true', () {
      const failure = NetworkFailure('Connection timed out', code: 'TIMEOUT');
      const result = Error<int>(failure);
      expect(result.isSuccess, isFalse);
      expect(result.isError, isTrue);
      expect(result.failure, equals(failure));
      expect(result.dataOrNull, isNull);
      expect(result.failureOrNull?.message, equals('Connection timed out'));
    });

    test('Result.when branches correctly on Success and Error', () {
      const Result<String> ok = Success('fastshare');
      final okMapped = ok.when(
        success: (d) => 'OK: $d',
        error: (f) => 'ERR: ${f.message}',
      );
      expect(okMapped, equals('OK: fastshare'));

      const Result<String> err = Error(ValidationFailure('Bad input'));
      final errMapped = err.when(
        success: (d) => 'OK: $d',
        error: (f) => 'ERR: ${f.message}',
      );
      expect(errMapped, equals('ERR: Bad input'));
    });
  });
}


import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/errors/failures.dart';
import 'package:fastshare/core/providers.dart';

/// Use Case: Coordinates clearing historical completed transfer records.
class ClearHistoryUseCase {
  final Ref _ref;

  const ClearHistoryUseCase(this._ref);

  Future<Result<void>> call() async {
    try {
      await _ref.read(transferHistoryProvider.notifier).clear();
      return const Success(null);
    } catch (e) {
      return Error(StorageFailure('Failed to clear transfer history: $e', cause: e));
    }
  }
}

final clearHistoryUseCaseProvider = Provider<ClearHistoryUseCase>((ref) {
  return ClearHistoryUseCase(ref);
});


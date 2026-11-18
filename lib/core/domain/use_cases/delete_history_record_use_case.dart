import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/errors/failures.dart';
import 'package:fastshare/core/providers.dart';

/// Use Case: Coordinates removing an individual transfer record from history.
class DeleteHistoryRecordUseCase {
  final Ref _ref;

  const DeleteHistoryRecordUseCase(this._ref);

  Future<Result<void>> call(TransferRecord record) async {
    try {
      await _ref.read(transferHistoryProvider.notifier).deleteRecord(record);
      return const Success(null);
    } catch (e) {
      return Error(StorageFailure('Failed to delete transfer record: $e', cause: e));
    }
  }
}

final deleteHistoryRecordUseCaseProvider = Provider<DeleteHistoryRecordUseCase>((ref) {
  return DeleteHistoryRecordUseCase(ref);
});

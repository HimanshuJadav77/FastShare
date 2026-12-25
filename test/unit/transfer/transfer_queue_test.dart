import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fastshare/core/repositories/transfer_queue_repository.dart';
import 'package:fastshare/core/providers/transfer_queue_provider.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';

class _DelayedQueueRepo implements ITransferQueueRepository {
  final Completer<List<TransferItem>> loadCompleter = Completer();
  @override
  Future<List<TransferItem>> loadQueue() => loadCompleter.future;
  @override
  Future<void> saveQueue(List<TransferItem> items) async {}
  @override
  Future<void> clearQueue() async {}
}

void main() {
  group('TransferItem Model & Immutability', () {
    test('computes correct formatted file sizes', () {
      const itemBytes = TransferItem(
        id: '1',
        fileName: 'small.txt',
        fileSize: 500,
        direction: TransferDirection.sending,
      );
      expect(itemBytes.fileSizeFormatted, equals('500 B'));

      const itemKb = TransferItem(
        id: '2',
        fileName: 'medium.jpg',
        fileSize: 1500 * 1024,
        direction: TransferDirection.sending,
      );
      expect(itemKb.fileSizeFormatted, equals('1.5 MB'));

      const itemGb = TransferItem(
        id: '3',
        fileName: 'movie.mkv',
        fileSize: 2 * 1024 * 1024 * 1024,
        direction: TransferDirection.receiving,
      );
      expect(itemGb.fileSizeFormatted, equals('2.0 GB'));
    });

    test('canResume returns true only when bytesTransferred is strictly positive and less than total', () {
      const itemUnstarted = TransferItem(
        id: '1',
        fileName: 'f.zip',
        fileSize: 1000,
        direction: TransferDirection.sending,
        bytesTransferred: 0,
      );
      expect(itemUnstarted.canResume, isFalse);

      const itemPartial = TransferItem(
        id: '2',
        fileName: 'f.zip',
        fileSize: 1000,
        direction: TransferDirection.sending,
        bytesTransferred: 400,
        status: TransferItemStatus.paused,
      );
      expect(itemPartial.canResume, isTrue);

      const itemDone = TransferItem(
        id: '3',
        fileName: 'f.zip',
        fileSize: 1000,
        direction: TransferDirection.sending,
        bytesTransferred: 1000,
        status: TransferItemStatus.completed,
      );
      expect(itemDone.canResume, isFalse);
    });

    test('serializes and deserializes cleanly to/from JSON map', () {
      const original = TransferItem(
        id: 'item-101',
        fileName: 'archive.tar.gz',
        fileSize: 52428800,
        direction: TransferDirection.sending,
        progress: 0.5,
        bytesTransferred: 26214400,
        status: TransferItemStatus.transferring,
        batchIndex: 2,
        batchTotal: 5,
      );

      final json = original.toJson();
      final restored = TransferItem.fromJson(json);

      expect(restored.id, equals(original.id));
      expect(restored.fileName, equals(original.fileName));
      expect(restored.fileSize, equals(original.fileSize));
      expect(restored.direction, equals(original.direction));
      expect(restored.bytesTransferred, equals(original.bytesTransferred));
      expect(restored.batchIndex, equals(2));
      expect(restored.batchTotal, equals(5));
    });

    test('copyWith produces modified copy without mutating original', () {
      const original = TransferItem(
        id: '1',
        fileName: 'test.mp4',
        fileSize: 1000,
        direction: TransferDirection.sending,
        status: TransferItemStatus.waiting,
      );

      final active = original.copyWith(
        status: TransferItemStatus.transferring,
        progress: 0.25,
      );

      expect(original.status, equals(TransferItemStatus.waiting));
      expect(original.progress, equals(0.0));

      expect(active.status, equals(TransferItemStatus.transferring));
      expect(active.progress, equals(0.25));
    });

    test('serializes and deserializes stalled and recovering statuses', () {
      const stalledItem = TransferItem(
        id: 'stalled-1',
        fileName: 'movie.mkv',
        fileSize: 2000000000,
        direction: TransferDirection.sending,
        status: TransferItemStatus.stalled,
      );
      final jsonStalled = stalledItem.toJson();
      final restoredStalled = TransferItem.fromJson(jsonStalled);
      expect(restoredStalled.status, equals(TransferItemStatus.stalled));

      const recoveringItem = TransferItem(
        id: 'recovering-1',
        fileName: 'movie.mkv',
        fileSize: 2000000000,
        direction: TransferDirection.sending,
        status: TransferItemStatus.recovering,
      );
      final jsonRecovering = recoveringItem.toJson();
      final restoredRecovering = TransferItem.fromJson(jsonRecovering);
      expect(restoredRecovering.status, equals(TransferItemStatus.recovering));
    });
  });

  group('TransferQueueNotifier initialization race', () {
    test('preserves items added synchronously before async loadQueue finishes', () async {
      final repo = _DelayedQueueRepo();
      final container = ProviderContainer(
        overrides: [transferQueueRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(container.dispose);

      // First read triggers async _loadQueue(), then immediately adds a new sending item
      final notifier = container.read(transferQueueProvider.notifier);
      const sentItem = TransferItem(
        id: 'send-1',
        fileName: 'photo.jpg',
        fileSize: 2048,
        direction: TransferDirection.sending,
        status: TransferItemStatus.waiting,
      );
      notifier.addItems([sentItem]);
      expect(container.read(transferQueueProvider).map((e) => e.id), ['send-1']);

      // Simulate disk load completing later with an older completed item (or empty list)
      const oldItem = TransferItem(
        id: 'old-1',
        fileName: 'old.pdf',
        fileSize: 1024,
        direction: TransferDirection.receiving,
        status: TransferItemStatus.completed,
      );
      repo.loadCompleter.complete([oldItem]);
      await Future<void>.delayed(Duration.zero);

      final ids = container.read(transferQueueProvider).map((e) => e.id).toList();
      expect(ids, contains('send-1'));
      expect(ids, contains('old-1'));
    });
  });
}


import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import 'package:fastshare/core/errors/failures.dart';
import 'package:fastshare/core/providers.dart';
import 'package:fastshare/core/transfer/file_transfer_service.dart';
import 'package:fastshare/core/transfer/transfer_queue.dart';

/// Use Case: Prepares and dispatches a batch of local files to the active peer.
class SendFilesUseCase {
  final Ref _ref;

  const SendFilesUseCase(this._ref);

  Future<Result<int>> call(List<String> filePaths) async {
    final connection = _ref.read(appConnectionProvider);

    if (!connection.isConnected || connection.connectedDevice == null) {
      return const Error(NetworkFailure('No Active Device Connection. Pair With A Device First.'));
    }

    final validFiles = <File>[];
    for (final raw in filePaths) {
      var path = raw.trim();
      if (path.startsWith('file://')) {
        try {
          path = Uri.parse(path).toFilePath();
        } catch (_) {}
      }
      final type = FileSystemEntity.typeSync(path);
      if (type == FileSystemEntityType.file) {
        final f = File(path);
        if (f.existsSync()) validFiles.add(f);
      } else if (type == FileSystemEntityType.directory) {
        try {
          final dirEntities = Directory(path).listSync(recursive: true);
          for (final entity in dirEntities) {
            if (entity is File && entity.existsSync()) {
              validFiles.add(entity);
            }
          }
        } catch (_) {}
      }
    }

    if (validFiles.isEmpty) {
      return const Error(ValidationFailure('No valid files selected for transfer.'));
    }

    try {
      final queueNotifier = _ref.read(transferQueueProvider.notifier);
      final newItems = <TransferItem>[];
      final total = validFiles.length;

      for (var i = 0; i < total; i++) {
        final f = validFiles[i];
        final id = const Uuid().v4();
        final name = p.basename(f.path);
        final size = f.lengthSync();

        newItems.add(TransferItem(
          id: id,
          fileName: name,
          fileSize: size,
          direction: TransferDirection.sending,
          status: TransferItemStatus.waiting,
          localFile: f,
          batchIndex: i + 1,
          batchTotal: total,
        ));
      }

      queueNotifier.addItems(newItems);

      final peerIp = connection.connectedDevice!.ip;
      final ft = FileTransferService();
      ft.setPeerIp(peerIp);
      ft.sessionToken = connection.sessionToken;

      connection.sendSessionFiles(newItems);
      ft.processQueue();

      return Success(newItems.length);
    } catch (e) {
      return Error(TransferFailure('Failed to dispatch transfer session: $e', cause: e));
    }
  }
}

final sendFilesUseCaseProvider = Provider<SendFilesUseCase>((ref) {
  return SendFilesUseCase(ref);
});

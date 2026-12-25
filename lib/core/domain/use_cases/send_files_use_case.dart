import 'dart:io';
import 'dart:isolate';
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

    final resolvedFiles = await Isolate.run(() {
      final results = <({String path, String name, int size})>[];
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
          if (f.existsSync()) {
            results.add((path: f.path, name: p.basename(f.path), size: f.lengthSync()));
          }
        } else if (type == FileSystemEntityType.directory) {
          try {
            final dirEntities = Directory(path).listSync(recursive: true);
            for (final entity in dirEntities) {
              if (entity is File && entity.existsSync()) {
                results.add((
                  path: entity.path,
                  name: p.basename(entity.path),
                  size: entity.lengthSync(),
                ));
              }
            }
          } catch (_) {}
        }
      }
      return results;
    });

    if (resolvedFiles.isEmpty) {
      return const Error(ValidationFailure('No valid files selected for transfer.'));
    }

    try {
      final newItems = <TransferItem>[];
      final total = resolvedFiles.length;

      for (var i = 0; i < total; i++) {
        final entry = resolvedFiles[i];
        final id = const Uuid().v4();

        newItems.add(TransferItem(
          id: id,
          fileName: entry.name,
          fileSize: entry.size,
          direction: TransferDirection.sending,
          status: TransferItemStatus.waiting,
          localFile: File(entry.path),
          batchIndex: i + 1,
          batchTotal: total,
        ));
      }

      final peerIp = connection.connectedDevice!.ip;
      final ft = FileTransferService();
      ft.setPeerIp(peerIp);
      ft.sessionToken = connection.sessionToken;

      ft.enqueueBatch(
        newItems,
        onDispatchWindow: connection.sendSessionFiles,
      );

      return Success(newItems.length);
    } catch (e) {
      return Error(TransferFailure('Failed to dispatch transfer session: $e', cause: e));
    }
  }
}

final sendFilesUseCaseProvider = Provider<SendFilesUseCase>((ref) {
  return SendFilesUseCase(ref);
});

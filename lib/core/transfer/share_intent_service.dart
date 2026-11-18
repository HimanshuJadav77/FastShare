import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

typedef OnFilesSharedCallback = void Function(List<String> filePaths);

/// Service managing OS-level "Share via FastShare" actions.
/// Catches files shared from Android Gallery, Files app, and system share sheet.
class ShareIntentService {
  static final ShareIntentService _instance = ShareIntentService._internal();
  factory ShareIntentService() => _instance;
  ShareIntentService._internal();

  StreamSubscription? _intentSub;
  OnFilesSharedCallback? onFilesReceived;

  void init(OnFilesSharedCallback callback) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    onFilesReceived = callback;

    try {
      // 1. Listen to media shared while the app is in memory
      _intentSub = ReceiveSharingIntent.instance.getMediaStream().listen(
        (List<SharedMediaFile> files) {
          if (files.isNotEmpty) {
            final paths = files.map((f) => f.path).where((p) => p.isNotEmpty).toList();
            if (paths.isNotEmpty) {
              onFilesReceived?.call(paths);
            }
          }
        },
        onError: (err) {
          debugPrint('[SHARE_INTENT] Stream error: $err');
        },
      );

      // 2. Handle media shared that opened the app from cold start
      ReceiveSharingIntent.instance.getInitialMedia().then((List<SharedMediaFile> files) {
        if (files.isNotEmpty) {
          final paths = files.map((f) => f.path).where((p) => p.isNotEmpty).toList();
          if (paths.isNotEmpty) {
            onFilesReceived?.call(paths);
          }
          ReceiveSharingIntent.instance.reset();
        }
      }).catchError((err) {
        debugPrint('[SHARE_INTENT] Initial media error: $err');
      });
    } catch (e) {
      debugPrint('[SHARE_INTENT] Plugin unavailable on platform: $e');
    }
  }

  void dispose() {
    _intentSub?.cancel();
    _intentSub = null;
  }
}


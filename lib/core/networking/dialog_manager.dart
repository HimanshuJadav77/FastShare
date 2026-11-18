import 'package:flutter/material.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

/// Centralized manager ensuring popups (receive request, disconnect prompt, overwrite, cancel)
/// cannot stack repeatedly or duplicate during rapid network/UI events.
class DialogManager {
  static final DialogManager _instance = DialogManager._internal();
  factory DialogManager() => _instance;
  DialogManager._internal();

  bool _isDialogShowing = false;
  String? _activeDialogTag;

  bool get isDialogShowing => _isDialogShowing;
  String? get activeDialogTag => _activeDialogTag;

  Future<T?> showAppDialog<T>({
    required BuildContext context,
    required String tag,
    required WidgetBuilder builder,
    bool barrierDismissible = true,
  }) async {
    if (_isDialogShowing) {
      FastLogger.warning('Suppressed duplicate dialog [$tag] - active dialog: $_activeDialogTag', category: 'DIALOG');
      return null;
    }

    _isDialogShowing = true;
    _activeDialogTag = tag;
    FastLogger.info('Showing dialog [$tag]', category: 'DIALOG');

    try {
      final result = await showDialog<T>(
        context: context,
        barrierDismissible: barrierDismissible,
        builder: builder,
      );
      return result;
    } finally {
      _isDialogShowing = false;
      _activeDialogTag = null;
      FastLogger.info('Dismissed dialog [$tag]', category: 'DIALOG');
    }
  }

  void forceReset() {
    _isDialogShowing = false;
    _activeDialogTag = null;
  }
}

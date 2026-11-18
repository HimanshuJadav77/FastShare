import 'dart:io';
import 'package:flutter/material.dart';
import 'package:fastshare/ui/widgets/qr_pair_sheet.dart';

/// Legacy alias forwarding directly to the unified QrPairSheet with Camera Tab pre-selected on mobile.
class CameraQrScanner {
  static Future<void> show(BuildContext context) {
    final isMobile = Platform.isAndroid || Platform.isIOS;
    return QrPairSheet.show(context, initialTab: isMobile ? 1 : 0);
  }
}

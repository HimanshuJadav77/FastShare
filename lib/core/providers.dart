import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/networking/app_connection.dart';
import 'package:fastshare/core/transfer/transfer_history.dart';

export 'package:fastshare/core/providers/theme_provider.dart';
export 'package:fastshare/core/providers/settings_provider.dart';
export 'package:fastshare/core/providers/transfer_queue_provider.dart';
export 'package:fastshare/core/transfer/transfer_history.dart';
export 'package:fastshare/core/transfer/transfer_state_machine.dart';
export 'package:fastshare/core/repositories/settings_repository.dart';
export 'package:fastshare/core/repositories/transfer_history_repository.dart';
export 'package:fastshare/core/repositories/transfer_queue_repository.dart';
export 'package:fastshare/core/domain/use_cases/connect_device_use_case.dart';
export 'package:fastshare/core/domain/use_cases/send_files_use_case.dart';
export 'package:fastshare/core/domain/use_cases/scan_devices_use_case.dart';
export 'package:fastshare/core/domain/use_cases/clear_history_use_case.dart';
export 'package:fastshare/core/domain/use_cases/delete_history_record_use_case.dart';

// Global singleton connection — reactive across the entire app
final appConnectionProvider = Provider<AppConnection>((ref) {
  final conn = AppConnection();
  conn.addListener(ref.notifyListeners);
  ref.onDispose(() => conn.removeListener(ref.notifyListeners));
  return conn;
});

// Persistent transfer history
final transferHistoryProvider = NotifierProvider<TransferHistoryNotifier, List<TransferRecord>>(() {
  return TransferHistoryNotifier();
});

enum TransferFilter { all, pending, completed, cancelled }

final transferFilterProvider = NotifierProvider<TransferFilterNotifier, TransferFilter>(() {
  return TransferFilterNotifier();
});

class TransferFilterNotifier extends Notifier<TransferFilter> {
  @override
  TransferFilter build() => TransferFilter.all;
  void setFilter(TransferFilter f) => state = f;
}

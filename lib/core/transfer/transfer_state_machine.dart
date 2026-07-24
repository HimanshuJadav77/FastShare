import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:wifi_ftp/core/utilities/fast_logger.dart';

enum TransferState {
  idle,
  scanning,
  connecting,
  connected,
  queueReady,
  sending,
  receiving,
  paused,
  resuming,
  waiting,
  completed,
  disconnected,
  error,
}

class TransferStateMachine extends Notifier<TransferState> {
  @override
  TransferState build() => TransferState.idle;

  void transitionTo(TransferState newState, {String? reason}) {
    if (state == newState) return;
    FastLogger.info('State transition: ${state.name} ➔ ${newState.name} ${reason != null ? "($reason)" : ""}', category: 'STATE_MACHINE');
    state = newState;
  }

  bool get isConnected => state == TransferState.connected ||
      state == TransferState.queueReady ||
      state == TransferState.sending ||
      state == TransferState.receiving ||
      state == TransferState.paused ||
      state == TransferState.resuming ||
      state == TransferState.waiting ||
      state == TransferState.completed;

  bool get isTransferring => state == TransferState.sending ||
      state == TransferState.receiving ||
      state == TransferState.resuming;
}

final transferStateMachineProvider = NotifierProvider<TransferStateMachine, TransferState>(() {
  return TransferStateMachine();
});

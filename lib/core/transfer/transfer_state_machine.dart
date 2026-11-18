import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:fastshare/core/utilities/fast_logger.dart';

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

/// Explicit per-transfer phases providing observability into the file transmission pipeline.
enum TransferPhase {
  waiting,
  connecting,
  handshaking,
  transferring,
  flushing,
  verifying,
  acknowledging,
  completed,
  stalled,
  recovering,
  failed,
}

class TransferPhaseTracker {
  TransferPhase _phase = TransferPhase.waiting;
  TransferPhase get phase => _phase;

  void transition(TransferPhase newPhase, [String? fileId]) {
    if (_phase == newPhase) return;
    final old = _phase;
    _phase = newPhase;
    FastLogger.info(
      'Transfer phase transition: ${old.name} ➔ ${newPhase.name}${fileId != null ? " ($fileId)" : ""}',
      category: 'PHASE',
    );
  }

  bool get isActive => [
    TransferPhase.handshaking,
    TransferPhase.transferring,
    TransferPhase.flushing,
    TransferPhase.verifying,
    TransferPhase.acknowledging,
  ].contains(_phase);

  bool get isTerminal =>
      _phase == TransferPhase.completed || _phase == TransferPhase.failed;
}

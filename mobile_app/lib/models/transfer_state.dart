enum TransferConnectionState {
  idle,
  waitingForPeer,
  pairingVerification,
  connecting,
  connected,
  transferring,
  completed,
  failed,
}

extension TransferConnectionStateExtension on TransferConnectionState {
  String get label {
    switch (this) {
      case TransferConnectionState.idle:
        return 'Ready';
      case TransferConnectionState.waitingForPeer:
        return 'Waiting for Peer';
      case TransferConnectionState.pairingVerification:
        return 'Verifying Code';
      case TransferConnectionState.connecting:
        return 'Connecting...';
      case TransferConnectionState.connected:
        return 'Connected';
      case TransferConnectionState.transferring:
        return 'Transferring...';
      case TransferConnectionState.completed:
        return 'Completed';
      case TransferConnectionState.failed:
        return 'Connection Failed';
    }
  }
}

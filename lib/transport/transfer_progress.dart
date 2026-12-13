/// Values of `ChatMessage.status` and of the `status` field in transfer
/// progress events.
///
/// The numbers are stored on disk, so they must not change.
abstract final class TransferStatus {
  static const int success = 1;
  static const int failed = 2;
  static const int inProgress = 3;
  static const int canceled = 4;

  /// The connection dropped; the transfer resumes when the peer is back
  /// (protocol v2 only).
  static const int paused = 5;
}

/// A file transfer stopped because the connection was lost. With protocol
/// v2 it can resume from where it stopped; callers should retry later
/// rather than mark it failed.
class TransferInterrupted implements Exception {
  const TransferInterrupted(this.message);
  final String message;
  @override
  String toString() => 'TransferInterrupted: $message';
}

/// A file transfer was stopped on purpose, by this device or by the other
/// one. It is not retried automatically.
class TransferCanceled implements Exception {
  const TransferCanceled(this.id);
  final String id;
  @override
  String toString() => 'TransferCanceled: $id';
}

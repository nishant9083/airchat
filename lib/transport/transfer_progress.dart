/// Values of `ChatMessage.status` and of the `status` field in transfer
/// progress events.
///
/// The numbers are stored on disk, so they must not change.
abstract final class TransferStatus {
  static const int success = 1;
  static const int failed = 2;
  static const int inProgress = 3;
  static const int canceled = 4;
}

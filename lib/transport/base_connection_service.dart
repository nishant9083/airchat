abstract class BaseConnectionService {
  Future<void> startService({
    required String userId,
    required String name,
    required int tcpPort,
  });
  void stopService();

  Stream<List<dynamic>> get discoveredPeersStream;
  Stream<Map<String, dynamic>> get messageEventStream;
  Stream<Map<String, dynamic>> get fileEventStream;
  Stream<Map<String, dynamic>> get fileTransferProgressStream;

  /// [extra] adds fields to the message (for example `replyTo`).
  Future<void> sendMessage(
    String id,
    dynamic peer,
    String message,
    String? type, {
    Map<String, dynamic>? extra,
  });
  Future<void> sendFile(
    String id,
    dynamic peer,
    String filePath, {
    String? fileName,
    String? fileType,
    String? caption,
  });
}

import 'package:airchat/data/chat_service.dart';
import 'package:airchat/transport/connection_service.dart';

/// [ChatTransport] backed by the app-wide [ConnectionService].
class ConnectionServiceTransport implements ChatTransport {
  const ConnectionServiceTransport();

  @override
  Stream<Map<String, dynamic>> get messageEvents =>
      ConnectionService.messageEventsStream;

  @override
  Stream<Map<String, dynamic>> get fileEvents =>
      ConnectionService.fileEventsStream;

  @override
  Stream<Map<String, dynamic>> get transferProgress =>
      ConnectionService.fileTransferProgressStream;

  @override
  Future<void> sendText(String id, String peerId, String text) =>
      ConnectionService.sendMessage(id, peerId, text, 'message');

  @override
  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName,
  ) => ConnectionService.sendFile(id, peerId, filePath, fileName);

  @override
  Stream<Map<String, dynamic>> get receipts =>
      ConnectionService.receiptEventsStream;

  @override
  Stream<String> get peerConnected => ConnectionService.peerConnectedStream;

  @override
  bool isConnected(String peerId) => ConnectionService.isConnected(peerId);

  @override
  bool supportsReceipts(String peerId) =>
      (ConnectionService.protocolOf(peerId) ?? 0) >= 2;

  @override
  Future<void> sendReceipt(String peerId, String status, List<String> ids) =>
      ConnectionService.sendReceipt(peerId, status, ids);

  @override
  void setWanted(String peerId, {required bool wanted}) =>
      ConnectionService.setWanted(peerId, wanted: wanted);
}

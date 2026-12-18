import 'package:airchat/data/chat_service.dart';
import 'package:airchat/transport/connection_service.dart';

/// [ChatTransport] backed by the app's [ConnectionService].
class ConnectionServiceTransport implements ChatTransport {
  const ConnectionServiceTransport(this._connection);

  final ConnectionService _connection;

  @override
  Stream<Map<String, dynamic>> get messageEvents => _connection.messageEvents;

  @override
  Stream<Map<String, dynamic>> get fileEvents => _connection.fileEvents;

  @override
  Stream<Map<String, dynamic>> get transferProgress =>
      _connection.transferProgress;

  @override
  Future<void> sendText(
    String id,
    String peerId,
    String text, {
    String? replyTo,
  }) => _connection.sendMessage(
    id,
    peerId,
    text,
    'message',
    extra: replyTo == null ? null : {'replyTo': replyTo},
  );

  @override
  Future<void> sendAction(String peerId, Map<String, dynamic> action) =>
      _connection.sendAction(peerId, action);

  @override
  Future<void> sendFile(
    String id,
    String peerId,
    String filePath,
    String fileName, {
    String? fileType,
    String? caption,
  }) => _connection.sendFile(
    id,
    peerId,
    filePath,
    fileName,
    fileType: fileType,
    caption: caption,
  );

  @override
  Future<void> cancelFile(String peerId, String id) =>
      _connection.cancelFile(peerId, id);

  @override
  Stream<Map<String, dynamic>> get receipts => _connection.receiptEvents;

  @override
  Stream<String> get peerConnected => _connection.peerConnected;

  @override
  bool isConnected(String peerId) => _connection.isConnected(peerId);

  @override
  bool supportsReceipts(String peerId) =>
      (_connection.protocolOf(peerId) ?? 0) >= 2;

  @override
  Future<void> sendReceipt(String peerId, String status, List<String> ids) =>
      _connection.sendReceipt(peerId, status, ids);

  @override
  void setWanted(String peerId, {required bool wanted}) =>
      _connection.setWanted(peerId, wanted: wanted);
}

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:airchat/core/crypto/device_identity.dart';
import 'package:airchat/core/crypto/peer_crypto_session.dart';
import 'package:airchat/transport/lan/frame_codec.dart';
import 'package:airchat/transport/lan/lan_connection_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// A remote device speaking AirChat protocol v1 (or v2, with
/// [FakePeer.connectV2]) over a real TCP socket.
class FakePeer {
  FakePeer._(this.userId, this.socket, this.frames) {
    // The service may refuse and close while we are still writing; on Linux
    // that is a broken pipe on `done`. Tests check the refusal, not this.
    socket.done.catchError((Object _) {});
  }

  final String userId;
  final Socket socket;
  final StreamIterator<Frame> frames;
  late final PeerCryptoSession crypto;

  /// Connects to [port] and completes the handshake.
  static Future<FakePeer> connect(int port, String userId) async {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    final peer = FakePeer._(
      userId,
      socket,
      StreamIterator(const FrameDecoder().bind(socket)),
    );
    peer.crypto = await PeerCryptoSession.create();
    peer.send(FrameType.connInit, utf8.encode(jsonEncode({'userId': userId})));

    expect((await peer.next()).type, FrameType.connInit);
    final key = await peer.next();
    expect(key.type, FrameType.keyHandshake);
    await peer.crypto.establish(utf8.decode(key.payload));
    peer.send(
      FrameType.keyHandshake,
      utf8.encode(await peer.crypto.publicKeyBase64),
    );
    return peer;
  }

  /// Connects to [port] speaking protocol v2 with [identity].
  ///
  /// With [forgeSignature] the handshake is signed over the wrong bytes, as
  /// an attacker without the identity key would have to. Returns once the
  /// handshake frames are exchanged; the server may still refuse.
  static Future<FakePeer> connectV2(
    int port,
    String userId,
    DeviceIdentity identity, {
    bool forgeSignature = false,
    int? announcePort,
    bool sendReady = true,
    List<String>? addrs,
    List<String>? features,
  }) async => handshakeV2(
    await Socket.connect(InternetAddress.loopbackIPv4, port),
    userId,
    identity,
    forgeSignature: forgeSignature,
    announcePort: announcePort,
    sendReady: sendReady,
    addrs: addrs,
    features: features,
  );

  /// Runs the v2 handshake on an open [socket], either side: the protocol
  /// is symmetric, so this also answers a connection the service opened.
  static Future<FakePeer> handshakeV2(
    Socket socket,
    String userId,
    DeviceIdentity identity, {
    bool forgeSignature = false,
    int? announcePort,
    bool sendReady = true,
    List<String>? addrs,
    List<String>? features,
  }) async {
    final peer = FakePeer._(
      userId,
      socket,
      StreamIterator(const FrameDecoder().bind(socket)),
    );
    peer.crypto = await PeerCryptoSession.create();
    const myConnectionId = 'fake-connection';
    peer.send(
      FrameType.connInit,
      utf8.encode(
        jsonEncode({
          'userId': userId,
          'connectionId': myConnectionId,
          'protocol': 2,
          'identityKey': identity.publicKeyBase64,
          'name': 'Fake',
          'port': ?announcePort,
          'addrs': ?addrs,
          'features': ?features,
        }),
      ),
    );

    final init = await peer.next();
    expect(init.type, FrameType.connInit);
    final server =
        jsonDecode(utf8.decode(init.payload)) as Map<String, dynamic>;
    expect(server['protocol'], 2);
    peer.serverInit = server;
    peer.serverIdentityKey = base64Decode(server['identityKey'] as String);

    final key = await peer.next();
    expect(key.type, FrameType.keyHandshake);
    final signed = jsonDecode(utf8.decode(key.payload)) as Map<String, dynamic>;
    final serverEph = base64Decode(signed['key'] as String);
    peer.serverSignatureValid = await DeviceIdentity.verify(
      handshakeTranscript(
        serverEph,
        server['userId'] as String,
        myConnectionId,
      ),
      signature: base64Decode(signed['sig'] as String),
      publicKey: peer.serverIdentityKey!,
    );
    await peer.crypto.establish(signed['key'] as String, protocol: 2);

    final myEph = await peer.crypto.publicKey;
    final transcript = handshakeTranscript(
      myEph,
      userId,
      server['connectionId'] as String,
    );
    final sig = await identity.sign(
      forgeSignature ? [...transcript, 0] : transcript,
    );
    peer.send(
      FrameType.keyHandshake,
      utf8.encode(
        jsonEncode({'key': base64Encode(myEph), 'sig': base64Encode(sig)}),
      ),
    );
    if (sendReady) {
      final proof = await peer.crypto.seal(utf8.encode('airchat-v2-ready'));
      peer.send(FrameType.ready, utf8.encode(jsonEncode(proof)));
    }
    return peer;
  }

  /// Set by [connectV2]: the service's CONN_INIT.
  Map<String, dynamic>? serverInit;
  List<int>? serverIdentityKey;
  bool? serverSignatureValid;

  /// Decrypts a CHAT_MSG frame sent by the service.
  Future<Map<String, dynamic>> decryptChat(Frame frame) async {
    expect(frame.type, FrameType.chatMessage);
    final plain = await crypto.open(
      jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>,
    );
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }

  /// Completes when the service closes the socket.
  ///
  /// A reset or broken pipe also counts as closed: our last handshake frame
  /// can race the service's close, and Linux then ends the stream with that
  /// error instead of a clean end. Other errors and the timeout still fail.
  Future<void> closedByServer() async {
    try {
      while (await frames.moveNext().timeout(const Duration(seconds: 5))) {}
    } on SocketException catch (e) {
      // EPIPE, ECONNRESET on Linux/Android, ECONNRESET on macOS.
      const closedByPeer = {32, 104, 54};
      const closedByPeerWindows = {10053, 10054};
      final code = e.osError?.errorCode;
      if (!closedByPeer.contains(code) && !closedByPeerWindows.contains(code)) {
        rethrow;
      }
    }
  }

  void send(int type, List<int> payload) =>
      socket.add(encodeFrame(type, payload));

  /// The next frame from the service. READY frames are recorded in
  /// [gotReady] and skipped, so tests can read what follows the handshake.
  Future<Frame> next() async {
    while (true) {
      final hasNext = await frames.moveNext().timeout(
        const Duration(seconds: 5),
      );
      if (!hasNext) throw StateError('connection closed');
      if (frames.current.type != FrameType.ready) return frames.current;
      gotReady = true;
    }
  }

  /// Whether the service sent READY (it accepted us, protocol v2).
  bool gotReady = false;

  /// Sends [message] as an encrypted envelope in a frame of [type] (the
  /// format of v2 control frames such as FILE_OFFER).
  Future<void> sendSealed(int type, Map<String, dynamic> message) async {
    final enc = await crypto.seal(utf8.encode(jsonEncode(message)));
    send(type, utf8.encode(jsonEncode(enc)));
  }

  /// Decrypts an envelope frame of [type] sent by the service.
  Future<Map<String, dynamic>> openSealed(Frame frame, int type) async {
    expect(frame.type, type);
    final plain = await crypto.open(
      jsonDecode(utf8.decode(frame.payload)) as Map<String, dynamic>,
    );
    return jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
  }

  Future<Uint8List> chatFrame(Map<String, dynamic> message) async {
    final enc = await crypto.seal(utf8.encode(jsonEncode(message)));
    return encodeFrame(FrameType.chatMessage, utf8.encode(jsonEncode(enc)));
  }

  /// Encodes a whole file transfer (header, chunks, end) as raw bytes.
  Future<Uint8List> fileFrames(
    String fileName,
    List<int> content, {
    String id = '2026-01-01T00:00:00.000',
  }) async {
    final enc = await crypto.encrypt(content);
    final out = BytesBuilder()
      ..add(
        encodeFrame(
          FrameType.fileHeader,
          utf8.encode(
            jsonEncode({
              'type': 'file',
              'from': userId,
              'name': 'Fake',
              'fileName': fileName,
              'fileSize': enc.cipherText.length,
              'nonce': enc.nonce,
              'mac': enc.mac,
              'fileType': 'file',
              'timestamp': id,
            }),
          ),
        ),
      );
    for (var i = 0; i < enc.cipherText.length; i += 1000) {
      final end = (i + 1000).clamp(0, enc.cipherText.length);
      out.add(encodeFrame(FrameType.fileData, enc.cipherText.sublist(i, end)));
    }
    out.add(encodeFrame(FrameType.fileEnd, const []));
    return out.takeBytes();
  }

  Future<void> close() => socket.close();
}

Future<int> freePort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

Future<void> waitForConnected(LanConnectionService service, String id) =>
    waitUntil(
      () => service.connectedPeerIds.value.contains(id),
      '$id never connected',
    );

Future<void> waitUntil(bool Function() condition, String reason) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail(reason);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

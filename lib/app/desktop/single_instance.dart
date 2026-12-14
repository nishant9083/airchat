import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airchat/core/logging/log.dart';

/// Keeps one AirChat per user on a desktop. Opening AirChat again (from the
/// Start menu, a launcher or the dock) shows the running window instead of
/// starting a second copy, which would fight over the network ports and
/// write the same database.
///
/// The first instance listens on a loopback port. A later one connects,
/// sends `airchat:show:<user>`, and exits once the first answers `ok`. An
/// instance run by another user on the same machine answers `busy`, so
/// both keep running (their LAN ports still clash; see
/// docs/platforms/desktop.md).
class SingleInstance {
  SingleInstance._(this._server, this._user, this._onActivate) {
    _server?.listen(_serve);
  }

  static const int defaultPort = 40403;
  static const _prefix = 'airchat:show:';

  /// Null when running without the check.
  final ServerSocket? _server;
  final String _user;
  final void Function() _onActivate;

  /// Whether this instance holds the slot (later instances hand over to it).
  bool get isPrimary => _server != null;

  /// The current OS user; part of the message so instances of different
  /// users leave each other alone.
  static String get currentUser =>
      Platform.environment['USERNAME'] ?? Platform.environment['USER'] ?? '';

  /// Claims the single-instance slot. Returns the [SingleInstance] when
  /// this is the first instance (it calls [onActivate] whenever another
  /// one starts), or null after the running instance agreed to show
  /// itself: the caller should then exit.
  ///
  /// When the port is taken by something that isn't AirChat, or by another
  /// user's AirChat, this instance carries on without the check.
  static Future<SingleInstance?> claim({
    required void Function() onActivate,
    int port = defaultPort,
    String? user,
  }) async {
    final me = user ?? currentUser;
    try {
      final server = await ServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
      );
      return SingleInstance._(server, me, onActivate);
    } on SocketException {
      // Taken: probably AirChat already running.
    }
    if (await _askRunning(port, me)) return null;
    log('[single-instance] port $port is in use, but not by our AirChat');
    return SingleInstance._(null, me, onActivate);
  }

  void _serve(Socket client) {
    unawaited(() async {
      try {
        final line = await utf8.decoder
            .bind(client)
            .transform(const LineSplitter())
            .first
            .timeout(const Duration(seconds: 2));
        final ok = line == '$_prefix$_user';
        if (ok) _onActivate();
        client.write(ok ? 'ok\n' : 'busy\n');
        await client.flush();
      } catch (_) {
        // Not ours or too slow: ignore.
      } finally {
        // A client that already hung up makes close fail; nothing to do.
        await client.close().catchError((Object _) => client);
      }
    }());
  }

  static Future<bool> _askRunning(int port, String user) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(seconds: 2),
      );
      socket.write('$_prefix$user\n');
      await socket.flush();
      final reply = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 2), onTimeout: () => '');
      socket.destroy();
      return reply == 'ok';
    } catch (_) {
      return false;
    }
  }

  Future<void> close() async => _server?.close();
}

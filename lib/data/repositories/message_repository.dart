import 'package:airchat/data/db/app_database.dart';
import 'package:drift/drift.dart';

/// One row of the chat list: a peer, their latest message and how many of
/// their messages are unread.
class ChatSummary {
  const ChatSummary({
    required this.peer,
    required this.lastMessage,
    required this.unreadCount,
  });

  final PeerRow peer;
  final MessageRow? lastMessage;
  final int unreadCount;

  /// When this chat was last active, for sorting.
  DateTime get activityAt => lastMessage?.createdAt ?? peer.lastSeenAt;
}

/// A call-log entry with the peer it was with.
typedef CallLogEntry = ({MessageRow call, PeerRow peer});

/// A file sent or received in some chat, with the peer it was shared with.
typedef SharedFileEntry = ({MessageRow message, PeerRow peer});

/// Messages, file transfers and call logs.
///
/// Ordering is by `createdAt`, then insertion order (`rowid`), because
/// timestamps are stored with one-second precision.
class MessageRepository {
  MessageRepository(this._db);

  final AppDatabase _db;

  static const int defaultPageSize = 100;

  // ---------------------------------------------------------------------------
  // Writes
  // ---------------------------------------------------------------------------

  /// Inserts a message. The peer must already exist
  /// (see [PeerRepository.recordSeen]).
  Future<void> insert(
    MessagesCompanion message, {
    InsertMode mode = InsertMode.insert,
  }) => _db.into(_db.messages).insert(message, mode: mode);

  Future<void> setDelivery(String peerId, String id, DeliveryStatus status) =>
      (_db.update(_db.messages)
            ..where((m) => m.peerId.equals(peerId) & m.id.equals(id)))
          .write(MessagesCompanion(delivery: Value(status)));

  /// Updates the transfer of the in-progress or paused file message with
  /// [id] and returns the rows that were changed (as they were before the
  /// update).
  ///
  /// Transfer events carry only the message id, so this matches on id among
  /// messages that are still transferring. A pause keeps the last progress;
  /// [filePath] replaces the stored path (the receiver may rename the file
  /// when it finishes).
  Future<List<MessageRow>> updateTransfer(
    String id, {
    required TransferState state,
    double? progress,
    String? filePath,
  }) {
    final outgoingFailed = state == TransferState.failed;
    return _db.transaction(() async {
      Expression<bool> match($MessagesTable m) =>
          m.id.equals(id) &
          m.transferState.isInValues(const [
            TransferState.inProgress,
            TransferState.paused,
          ]);
      final rows = await (_db.select(_db.messages)..where(match)).get();
      if (rows.isEmpty) return rows;
      await (_db.update(_db.messages)..where(match)).write(
        MessagesCompanion(
          transferState: Value(state),
          transferProgress: state == TransferState.paused && progress == null
              ? const Value.absent()
              : Value(progress),
          filePath: filePath == null ? const Value.absent() : Value(filePath),
          // A failed upload means the message itself wasn't delivered.
          delivery: outgoingFailed
              ? const Value(DeliveryStatus.failed)
              : const Value.absent(),
        ),
      );
      return rows;
    });
  }

  /// Repairs state left by a previous run that ended mid-send. Call once at
  /// startup.
  ///
  /// - Outgoing transfers that were running or paused go back in the outbox
  ///   as paused; v2 peers continue them where they stopped.
  /// - Incoming transfers that were running are paused; they continue when
  ///   the sender offers the file again.
  /// - Text messages stuck in "sending" go back in the outbox.
  Future<void> recoverAfterRestart() => _db.transaction(() async {
    await (_db.update(_db.messages)..where(
          (m) =>
              m.transferState.isInValues(const [
                TransferState.inProgress,
                TransferState.paused,
              ]) &
              m.outgoing.equals(true),
        ))
        .write(
          const MessagesCompanion(
            transferState: Value(TransferState.paused),
            delivery: Value(DeliveryStatus.queued),
          ),
        );
    await (_db.update(_db.messages)
          ..where((m) => m.transferState.equalsValue(TransferState.inProgress)))
        .write(
          const MessagesCompanion(transferState: Value(TransferState.paused)),
        );
    await (_db.update(_db.messages)..where(
          (m) =>
              m.outgoing.equals(true) &
              m.kind.equalsValue(MessageKind.text) &
              m.delivery.equalsValue(DeliveryStatus.sending),
        ))
        .write(const MessagesCompanion(delivery: Value(DeliveryStatus.queued)));
  });

  /// Marks the peer's incoming messages read and returns the ids that were
  /// unread (for read receipts).
  Future<List<String>> markConversationRead(String peerId) =>
      _db.transaction(() async {
        Expression<bool> unread($MessagesTable m) =>
            m.peerId.equals(peerId) &
            m.outgoing.equals(false) &
            m.isRead.equals(false);
        final rows = await (_db.select(_db.messages)..where(unread)).get();
        await (_db.update(
          _db.messages,
        )..where(unread)).write(const MessagesCompanion(isRead: Value(true)));
        return [
          for (final r in rows)
            if (r.kind != MessageKind.system) r.id,
        ];
      });

  /// Applies a delivery or read receipt to our outgoing messages. Status only
  /// moves forward (`sent → delivered → read`), so late or repeated receipts
  /// are harmless.
  Future<void> applyReceipt(
    String peerId,
    Iterable<String> ids,
    DeliveryStatus status,
  ) {
    final before = switch (status) {
      DeliveryStatus.delivered => const [
        DeliveryStatus.queued,
        DeliveryStatus.sending,
        DeliveryStatus.sent,
        DeliveryStatus.failed,
      ],
      DeliveryStatus.read => const [
        DeliveryStatus.queued,
        DeliveryStatus.sending,
        DeliveryStatus.sent,
        DeliveryStatus.delivered,
        DeliveryStatus.failed,
      ],
      _ => const <DeliveryStatus>[],
    };
    if (before.isEmpty) return Future.value();
    return (_db.update(_db.messages)..where(
          (m) =>
              m.peerId.equals(peerId) &
              m.outgoing.equals(true) &
              m.id.isIn(ids.toList()) &
              m.delivery.isIn(before.map((d) => d.name)),
        ))
        .write(MessagesCompanion(delivery: Value(status)));
  }

  /// Outgoing messages waiting to be sent to [peerId], oldest first.
  Future<List<MessageRow>> outbox(String peerId) {
    final query = _db.select(_db.messages)
      ..where(
        (m) =>
            m.peerId.equals(peerId) &
            m.outgoing.equals(true) &
            m.delivery.equalsValue(DeliveryStatus.queued),
      )
      ..orderBy([
        (m) => OrderingTerm.asc(m.createdAt),
        (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
      ]);
    return query.get();
  }

  /// Puts text messages that were sent to [peerId] but never acknowledged
  /// back in the outbox. Only for peers that send receipts (they drop
  /// duplicates), so nothing is shown twice.
  Future<void> requeueUnacked(String peerId) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.outgoing.equals(true) &
                m.kind.equalsValue(MessageKind.text) &
                m.delivery.equalsValue(DeliveryStatus.sent),
          ))
          .write(
            const MessagesCompanion(delivery: Value(DeliveryStatus.queued)),
          );

  /// Sets the delivery status only if it is currently one of [from], so a
  /// receipt that arrived first is never overwritten.
  Future<void> setDeliveryIf(
    String peerId,
    String id,
    DeliveryStatus status, {
    required List<DeliveryStatus> from,
  }) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.delivery.isIn(from.map((d) => d.name)),
          ))
          .write(MessagesCompanion(delivery: Value(status)));

  /// Marks a queued attachment as being sent.
  /// Marks a file message as sending. A resumed transfer keeps its progress.
  Future<void> startTransfer(String peerId, String id) =>
      (_db.update(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId) & m.id.equals(id))).write(
        MessagesCompanion.custom(
          delivery: Constant(DeliveryStatus.sending.name),
          transferState: Constant(TransferState.inProgress.name),
          transferProgress: coalesce([
            _db.messages.transferProgress,
            const Constant(0.0),
          ]),
        ),
      );

  /// Puts a failed outgoing message back in the outbox.
  Future<void> requeue(String peerId, String id) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.outgoing.equals(true),
          ))
          .write(
            const MessagesCompanion(
              delivery: Value(DeliveryStatus.queued),
              transferState: Value(null),
              transferProgress: Value(null),
            ),
          );

  /// Peers with at least one queued outgoing message.
  Future<List<String>> peersWithQueued() async {
    final query = _db.selectOnly(_db.messages, distinct: true)
      ..addColumns([_db.messages.peerId])
      ..where(
        _db.messages.outgoing.equals(true) &
            _db.messages.delivery.equalsValue(DeliveryStatus.queued),
      );
    return [
      for (final row in await query.get()) row.read(_db.messages.peerId)!,
    ];
  }

  /// Deletes messages and returns them, so callers can delete their files.
  Future<List<MessageRow>> delete(String peerId, Iterable<String> ids) {
    final idList = ids.toList();
    return _db.transaction(() async {
      final query = _db.select(_db.messages)
        ..where((m) => m.peerId.equals(peerId) & m.id.isIn(idList));
      final rows = await query.get();
      await (_db.delete(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId) & m.id.isIn(idList))).go();
      return rows;
    });
  }

  /// Replaces the text of a text message and records when.
  Future<void> editText(String peerId, String id, String body) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.kind.equalsValue(MessageKind.text) &
                m.deletedAt.isNull(),
          ))
          .write(
            MessagesCompanion(
              body: Value(body),
              editedAt: Value(DateTime.now()),
            ),
          );

  /// Marks messages deleted for everyone: the rows stay as placeholders
  /// without text, file or reactions. Returns the rows as they were, so
  /// callers can delete their files.
  Future<List<MessageRow>> markDeleted(String peerId, Iterable<String> ids) {
    final idList = ids.toList();
    return _db.transaction(() async {
      final rows =
          await (_db.select(_db.messages)..where(
                (m) =>
                    m.peerId.equals(peerId) &
                    m.id.isIn(idList) &
                    m.deletedAt.isNull(),
              ))
              .get();
      await (_db.update(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId) & m.id.isIn(idList))).write(
        MessagesCompanion(
          body: const Value(''),
          filePath: const Value(null),
          deletedAt: Value(DateTime.now()),
          myReaction: const Value(null),
          theirReaction: const Value(null),
        ),
      );
      return rows;
    });
  }

  /// Sets (or with null clears) this user's or the peer's reaction.
  Future<void> setReaction(
    String peerId,
    String id, {
    required bool mine,
    required String? emoji,
  }) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.deletedAt.isNull(),
          ))
          .write(
            mine
                ? MessagesCompanion(myReaction: Value(emoji))
                : MessagesCompanion(theirReaction: Value(emoji)),
          );

  // ---------------------------------------------------------------------------
  // Pending actions (reactions, edits, deletions for an offline peer)
  // ---------------------------------------------------------------------------

  Future<void> queueAction(String peerId, String payload) => _db
      .into(_db.pendingActions)
      .insert(
        PendingActionsCompanion.insert(
          peerId: peerId,
          payload: payload,
          createdAt: DateTime.now(),
        ),
      );

  /// Actions waiting for [peerId], oldest first.
  Future<List<PendingActionRow>> pendingActions(String peerId) =>
      (_db.select(_db.pendingActions)
            ..where((a) => a.peerId.equals(peerId))
            ..orderBy([(a) => OrderingTerm.asc(a.id)]))
          .get();

  /// Peers with actions waiting.
  Future<List<String>> peersWithPendingActions() async {
    final q = _db.selectOnly(_db.pendingActions, distinct: true)
      ..addColumns([_db.pendingActions.peerId]);
    return [
      for (final row in await q.get()) row.read(_db.pendingActions.peerId)!,
    ];
  }

  Future<void> removeAction(int id) =>
      (_db.delete(_db.pendingActions)..where((a) => a.id.equals(id))).go();

  Future<void> clearActions(String peerId) => (_db.delete(
    _db.pendingActions,
  )..where((a) => a.peerId.equals(peerId))).go();

  /// Deletes a whole conversation (the peer stays) and returns the messages.
  Future<List<MessageRow>> clearConversation(String peerId) {
    return _db.transaction(() async {
      final rows = await (_db.select(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId))).get();
      await (_db.delete(
        _db.messages,
      )..where((m) => m.peerId.equals(peerId))).go();
      return rows;
    });
  }

  // ---------------------------------------------------------------------------
  // Reads
  // ---------------------------------------------------------------------------

  /// The newest [limit] messages with [peerId], **newest first**.
  Stream<List<MessageRow>> watchConversation(
    String peerId, {
    int limit = defaultPageSize,
  }) {
    final query = _db.select(_db.messages)
      ..where((m) => m.peerId.equals(peerId))
      ..orderBy([
        (m) => OrderingTerm.desc(m.createdAt),
        (_) => OrderingTerm.desc(const CustomExpression<int>('rowid')),
      ])
      ..limit(limit);
    return query.watch();
  }

  /// Messages of the given [kinds] with [peerId], newest first. Used for the
  /// shared-media panel.
  Stream<List<MessageRow>> watchKinds(String peerId, Set<MessageKind> kinds) {
    final query = _db.select(_db.messages)
      ..where(
        (m) =>
            m.peerId.equals(peerId) &
            m.kind.isIn(kinds.map((k) => k.name)) &
            m.filePath.isNotNull(),
      )
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)]);
    return query.watch();
  }

  /// The given messages in conversation order (oldest first). Times are
  /// stored to the second, so insertion order breaks ties.
  Future<List<MessageRow>> findOrdered(String peerId, Iterable<String> ids) =>
      (_db.select(_db.messages)
            ..where((m) => m.peerId.equals(peerId) & m.id.isIn(ids.toList()))
            ..orderBy([
              (m) => OrderingTerm.asc(m.createdAt),
              (_) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
            ]))
          .get();

  Stream<MessageRow?> watchOne(String peerId, String id) =>
      (_db.select(_db.messages)
            ..where((m) => m.peerId.equals(peerId) & m.id.equals(id)))
          .watchSingleOrNull();

  /// Text messages containing [query] (case-insensitive), newest first;
  /// in one conversation, or all with [peerId] null.
  Future<List<MessageRow>> search(
    String query, {
    String? peerId,
    int limit = 100,
  }) {
    final pattern = '%${query.replaceAll(RegExp(r'[\\%_]'), '')}%';
    final q = _db.select(_db.messages)
      ..where(
        (m) =>
            // Text messages and the captions of photos and videos.
            m.kind.isInValues(const [
              MessageKind.text,
              MessageKind.image,
              MessageKind.video,
            ]) &
            m.deletedAt.isNull() &
            m.body.like(pattern) &
            (peerId == null ? const Constant(true) : m.peerId.equals(peerId)),
      )
      ..orderBy([(m) => OrderingTerm.desc(m.createdAt)])
      ..limit(limit);
    return q.get();
  }

  /// How many messages with [peerId] are newer than [at]: where a message
  /// sits in the newest-first list, for jumping to it.
  Future<int> countNewerThan(String peerId, DateTime at) async {
    final count = _db.messages.id.count();
    final q = _db.selectOnly(_db.messages)
      ..addColumns([count])
      ..where(
        _db.messages.peerId.equals(peerId) &
            _db.messages.createdAt.isBiggerThanValue(at),
      );
    return (await q.getSingle()).read(count) ?? 0;
  }

  /// Marks a file message cancelled, whatever its transfer state (it may
  /// still be waiting in the outbox) unless it already completed. An
  /// outgoing one is also marked failed, so the outbox leaves it alone.
  Future<void> markCanceled(String peerId, String id) =>
      (_db.update(_db.messages)..where(
            (m) =>
                m.peerId.equals(peerId) &
                m.id.equals(id) &
                m.transferState.equalsValue(TransferState.completed).not(),
          ))
          .write(
            const MessagesCompanion(
              transferState: Value(TransferState.canceled),
            ),
          )
          .then((_) async {
            await (_db.update(_db.messages)..where(
                  (m) =>
                      m.peerId.equals(peerId) &
                      m.id.equals(id) &
                      m.outgoing.equals(true) &
                      m.transferState.equalsValue(TransferState.canceled),
                ))
                .write(
                  const MessagesCompanion(
                    delivery: Value(DeliveryStatus.failed),
                  ),
                );
          });

  /// Starts an incoming file over when the sender offers it again after it
  /// was cancelled or failed: back to in progress from zero, with the new
  /// offer's file details. Returns whether a row was restarted. A running,
  /// paused or finished transfer, an outgoing message or a deleted one is
  /// left alone.
  Future<bool> restartIncoming(
    String peerId,
    String id, {
    String? fileName,
    String? filePath,
    int? fileSize,
  }) async {
    final count =
        await (_db.update(_db.messages)..where(
              (m) =>
                  m.peerId.equals(peerId) &
                  m.id.equals(id) &
                  m.outgoing.equals(false) &
                  m.deletedAt.isNull() &
                  m.transferState.isInValues(const [
                    TransferState.canceled,
                    TransferState.failed,
                  ]),
            ))
            .write(
              MessagesCompanion(
                transferState: const Value(TransferState.inProgress),
                transferProgress: const Value(0),
                fileName: fileName == null
                    ? const Value.absent()
                    : Value(fileName),
                filePath: filePath == null
                    ? const Value.absent()
                    : Value(filePath),
                fileSize: fileSize == null
                    ? const Value.absent()
                    : Value(fileSize),
              ),
            );
    return count > 0;
  }

  /// The size of the file attached to message [id], in any chat.
  Future<int?> fileSizeOf(String id) async {
    final q = _db.selectOnly(_db.messages)
      ..addColumns([_db.messages.fileSize])
      ..where(_db.messages.id.equals(id))
      ..limit(1);
    final row = await q.getSingleOrNull();
    return row?.read(_db.messages.fileSize);
  }

  Future<MessageRow?> find(String peerId, String id) => (_db.select(
    _db.messages,
  )..where((m) => m.peerId.equals(peerId) & m.id.equals(id))).getSingleOrNull();

  /// Every peer with their latest message and unread count: pinned chats
  /// first (the latest pinned on top), then the most recently active.
  Stream<List<ChatSummary>> watchChatList() {
    return _db
        .customSelect(
          '''
SELECT p.id AS p_id, p.display_name AS p_display_name,
       p.last_seen_at AS p_last_seen_at, p.created_at AS p_created_at,
       p.pinned_at AS p_pinned_at, p.auto_connect AS p_auto_connect,
       (SELECT COUNT(*) FROM messages u
         WHERE u.peer_id = p.id AND u.outgoing = 0 AND u.is_read = 0) AS unread,
       m.*
FROM peers p
LEFT JOIN messages m ON m.rowid = (
  SELECT m2.rowid FROM messages m2 WHERE m2.peer_id = p.id
  ORDER BY m2.created_at DESC, m2.rowid DESC LIMIT 1)
ORDER BY p.pinned_at IS NULL, p.pinned_at DESC,
         COALESCE(m.created_at, p.last_seen_at) DESC
''',
          readsFrom: {_db.peers, _db.messages},
        )
        .watch()
        .map((rows) => rows.map(_summaryFromRow).toList());
  }

  ChatSummary _summaryFromRow(QueryRow row) {
    final data = row.data;
    final peer = _db.peers.map({
      'id': data['p_id'],
      'display_name': data['p_display_name'],
      'last_seen_at': data['p_last_seen_at'],
      'created_at': data['p_created_at'],
      'pinned_at': data['p_pinned_at'],
      'auto_connect': data['p_auto_connect'],
    });
    final last = data['id'] == null ? null : _db.messages.map(data);
    return ChatSummary(
      peer: peer,
      lastMessage: last,
      unreadCount: data['unread'] as int,
    );
  }

  /// All call-log entries, newest first.
  Stream<List<CallLogEntry>> watchCallLog() {
    final query =
        _db.select(_db.messages).join([
            innerJoin(_db.peers, _db.peers.id.equalsExp(_db.messages.peerId)),
          ])
          ..where(_db.messages.kind.equalsValue(MessageKind.call))
          ..orderBy([OrderingTerm.desc(_db.messages.createdAt)]);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          (call: r.readTable(_db.messages), peer: r.readTable(_db.peers)),
      ],
    );
  }

  /// Photos, videos, audio and files shared in any chat, newest first, at
  /// most [limit]: the ones sent from here, and received ones that arrived
  /// completely. Deleted messages are left out. For the attach sheet.
  Stream<List<SharedFileEntry>> watchSharedFiles({int limit = 200}) {
    final m = _db.messages;
    final query =
        _db.select(m).join([
            innerJoin(_db.peers, _db.peers.id.equalsExp(m.peerId)),
          ])
          ..where(
            m.kind.isIn([
                  MessageKind.image.name,
                  MessageKind.video.name,
                  MessageKind.audio.name,
                  MessageKind.file.name,
                ]) &
                m.filePath.isNotNull() &
                m.deletedAt.isNull() &
                (m.outgoing.equals(true) |
                    m.transferState.equalsValue(TransferState.completed)),
          )
          ..orderBy([
            OrderingTerm.desc(m.createdAt),
            OrderingTerm.desc(const CustomExpression<int>('messages.rowid')),
          ])
          ..limit(limit);
    return query.watch().map(
      (rows) => [
        for (final r in rows)
          (message: r.readTable(m), peer: r.readTable(_db.peers)),
      ],
    );
  }

  /// Total unread incoming messages across all chats.
  Stream<int> watchUnreadTotal() {
    final count = _db.messages.id.count();
    final query = _db.selectOnly(_db.messages)
      ..addColumns([count])
      ..where(
        _db.messages.outgoing.equals(false) & _db.messages.isRead.equals(false),
      );
    return query.map((r) => r.read(count) ?? 0).watchSingle();
  }
}

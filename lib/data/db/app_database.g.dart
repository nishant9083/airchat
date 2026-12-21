// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $PeersTable extends Peers with TableInfo<$PeersTable, PeerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSeenAtMeta = const VerificationMeta(
    'lastSeenAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSeenAt = GeneratedColumn<DateTime>(
    'last_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _pinnedAtMeta = const VerificationMeta(
    'pinnedAt',
  );
  @override
  late final GeneratedColumn<DateTime> pinnedAt = GeneratedColumn<DateTime>(
    'pinned_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _autoConnectMeta = const VerificationMeta(
    'autoConnect',
  );
  @override
  late final GeneratedColumn<bool> autoConnect = GeneratedColumn<bool>(
    'auto_connect',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("auto_connect" IN (0, 1))',
    ),
    defaultValue: const Constant(true),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    displayName,
    lastSeenAt,
    createdAt,
    pinnedAt,
    autoConnect,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'peers';
  @override
  VerificationContext validateIntegrity(
    Insertable<PeerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_displayNameMeta);
    }
    if (data.containsKey('last_seen_at')) {
      context.handle(
        _lastSeenAtMeta,
        lastSeenAt.isAcceptableOrUnknown(
          data['last_seen_at']!,
          _lastSeenAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSeenAtMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    }
    if (data.containsKey('pinned_at')) {
      context.handle(
        _pinnedAtMeta,
        pinnedAt.isAcceptableOrUnknown(data['pinned_at']!, _pinnedAtMeta),
      );
    }
    if (data.containsKey('auto_connect')) {
      context.handle(
        _autoConnectMeta,
        autoConnect.isAcceptableOrUnknown(
          data['auto_connect']!,
          _autoConnectMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PeerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PeerRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      )!,
      lastSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_seen_at'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      pinnedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}pinned_at'],
      ),
      autoConnect: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}auto_connect'],
      )!,
    );
  }

  @override
  $PeersTable createAlias(String alias) {
    return $PeersTable(attachedDatabase, alias);
  }
}

class PeerRow extends DataClass implements Insertable<PeerRow> {
  /// The peer's stable `userId` (see docs/transport/protocol.md).
  final String id;
  final String displayName;
  final DateTime lastSeenAt;
  final DateTime createdAt;

  /// When the chat was pinned to the top of the list; null when it isn't.
  /// Schema 3.
  final DateTime? pinnedAt;

  /// Connect to this device automatically whenever it can be reached
  /// (schema 5). A device is in the chat list because the user opened it or
  /// it sent a message, so this starts on. See docs/transport/discovery.md.
  final bool autoConnect;
  const PeerRow({
    required this.id,
    required this.displayName,
    required this.lastSeenAt,
    required this.createdAt,
    this.pinnedAt,
    required this.autoConnect,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['display_name'] = Variable<String>(displayName);
    map['last_seen_at'] = Variable<DateTime>(lastSeenAt);
    map['created_at'] = Variable<DateTime>(createdAt);
    if (!nullToAbsent || pinnedAt != null) {
      map['pinned_at'] = Variable<DateTime>(pinnedAt);
    }
    map['auto_connect'] = Variable<bool>(autoConnect);
    return map;
  }

  PeersCompanion toCompanion(bool nullToAbsent) {
    return PeersCompanion(
      id: Value(id),
      displayName: Value(displayName),
      lastSeenAt: Value(lastSeenAt),
      createdAt: Value(createdAt),
      pinnedAt: pinnedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(pinnedAt),
      autoConnect: Value(autoConnect),
    );
  }

  factory PeerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PeerRow(
      id: serializer.fromJson<String>(json['id']),
      displayName: serializer.fromJson<String>(json['displayName']),
      lastSeenAt: serializer.fromJson<DateTime>(json['lastSeenAt']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      pinnedAt: serializer.fromJson<DateTime?>(json['pinnedAt']),
      autoConnect: serializer.fromJson<bool>(json['autoConnect']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'displayName': serializer.toJson<String>(displayName),
      'lastSeenAt': serializer.toJson<DateTime>(lastSeenAt),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'pinnedAt': serializer.toJson<DateTime?>(pinnedAt),
      'autoConnect': serializer.toJson<bool>(autoConnect),
    };
  }

  PeerRow copyWith({
    String? id,
    String? displayName,
    DateTime? lastSeenAt,
    DateTime? createdAt,
    Value<DateTime?> pinnedAt = const Value.absent(),
    bool? autoConnect,
  }) => PeerRow(
    id: id ?? this.id,
    displayName: displayName ?? this.displayName,
    lastSeenAt: lastSeenAt ?? this.lastSeenAt,
    createdAt: createdAt ?? this.createdAt,
    pinnedAt: pinnedAt.present ? pinnedAt.value : this.pinnedAt,
    autoConnect: autoConnect ?? this.autoConnect,
  );
  PeerRow copyWithCompanion(PeersCompanion data) {
    return PeerRow(
      id: data.id.present ? data.id.value : this.id,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      lastSeenAt: data.lastSeenAt.present
          ? data.lastSeenAt.value
          : this.lastSeenAt,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      pinnedAt: data.pinnedAt.present ? data.pinnedAt.value : this.pinnedAt,
      autoConnect: data.autoConnect.present
          ? data.autoConnect.value
          : this.autoConnect,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PeerRow(')
          ..write('id: $id, ')
          ..write('displayName: $displayName, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('pinnedAt: $pinnedAt, ')
          ..write('autoConnect: $autoConnect')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    displayName,
    lastSeenAt,
    createdAt,
    pinnedAt,
    autoConnect,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PeerRow &&
          other.id == this.id &&
          other.displayName == this.displayName &&
          other.lastSeenAt == this.lastSeenAt &&
          other.createdAt == this.createdAt &&
          other.pinnedAt == this.pinnedAt &&
          other.autoConnect == this.autoConnect);
}

class PeersCompanion extends UpdateCompanion<PeerRow> {
  final Value<String> id;
  final Value<String> displayName;
  final Value<DateTime> lastSeenAt;
  final Value<DateTime> createdAt;
  final Value<DateTime?> pinnedAt;
  final Value<bool> autoConnect;
  final Value<int> rowid;
  const PeersCompanion({
    this.id = const Value.absent(),
    this.displayName = const Value.absent(),
    this.lastSeenAt = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.pinnedAt = const Value.absent(),
    this.autoConnect = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PeersCompanion.insert({
    required String id,
    required String displayName,
    required DateTime lastSeenAt,
    this.createdAt = const Value.absent(),
    this.pinnedAt = const Value.absent(),
    this.autoConnect = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       displayName = Value(displayName),
       lastSeenAt = Value(lastSeenAt);
  static Insertable<PeerRow> custom({
    Expression<String>? id,
    Expression<String>? displayName,
    Expression<DateTime>? lastSeenAt,
    Expression<DateTime>? createdAt,
    Expression<DateTime>? pinnedAt,
    Expression<bool>? autoConnect,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (displayName != null) 'display_name': displayName,
      if (lastSeenAt != null) 'last_seen_at': lastSeenAt,
      if (createdAt != null) 'created_at': createdAt,
      if (pinnedAt != null) 'pinned_at': pinnedAt,
      if (autoConnect != null) 'auto_connect': autoConnect,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PeersCompanion copyWith({
    Value<String>? id,
    Value<String>? displayName,
    Value<DateTime>? lastSeenAt,
    Value<DateTime>? createdAt,
    Value<DateTime?>? pinnedAt,
    Value<bool>? autoConnect,
    Value<int>? rowid,
  }) {
    return PeersCompanion(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      createdAt: createdAt ?? this.createdAt,
      pinnedAt: pinnedAt ?? this.pinnedAt,
      autoConnect: autoConnect ?? this.autoConnect,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (lastSeenAt.present) {
      map['last_seen_at'] = Variable<DateTime>(lastSeenAt.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (pinnedAt.present) {
      map['pinned_at'] = Variable<DateTime>(pinnedAt.value);
    }
    if (autoConnect.present) {
      map['auto_connect'] = Variable<bool>(autoConnect.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PeersCompanion(')
          ..write('id: $id, ')
          ..write('displayName: $displayName, ')
          ..write('lastSeenAt: $lastSeenAt, ')
          ..write('createdAt: $createdAt, ')
          ..write('pinnedAt: $pinnedAt, ')
          ..write('autoConnect: $autoConnect, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTable extends Messages
    with TableInfo<$MessagesTable, MessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES peers (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _outgoingMeta = const VerificationMeta(
    'outgoing',
  );
  @override
  late final GeneratedColumn<bool> outgoing = GeneratedColumn<bool>(
    'outgoing',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("outgoing" IN (0, 1))',
    ),
  );
  @override
  late final GeneratedColumnWithTypeConverter<MessageKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<MessageKind>($MessagesTable.$converterkind);
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DeliveryStatus, String> delivery =
      GeneratedColumn<String>(
        'delivery',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DeliveryStatus>($MessagesTable.$converterdelivery);
  static const VerificationMeta _isReadMeta = const VerificationMeta('isRead');
  @override
  late final GeneratedColumn<bool> isRead = GeneratedColumn<bool>(
    'is_read',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_read" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _fileNameMeta = const VerificationMeta(
    'fileName',
  );
  @override
  late final GeneratedColumn<String> fileName = GeneratedColumn<String>(
    'file_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _filePathMeta = const VerificationMeta(
    'filePath',
  );
  @override
  late final GeneratedColumn<String> filePath = GeneratedColumn<String>(
    'file_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _fileSizeMeta = const VerificationMeta(
    'fileSize',
  );
  @override
  late final GeneratedColumn<int> fileSize = GeneratedColumn<int>(
    'file_size',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<TransferState?, String>
  transferState = GeneratedColumn<String>(
    'transfer_state',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  ).withConverter<TransferState?>($MessagesTable.$convertertransferStaten);
  static const VerificationMeta _transferProgressMeta = const VerificationMeta(
    'transferProgress',
  );
  @override
  late final GeneratedColumn<double> transferProgress = GeneratedColumn<double>(
    'transfer_progress',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _callDurationMeta = const VerificationMeta(
    'callDuration',
  );
  @override
  late final GeneratedColumn<String> callDuration = GeneratedColumn<String>(
    'call_duration',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _callVideoMeta = const VerificationMeta(
    'callVideo',
  );
  @override
  late final GeneratedColumn<bool> callVideo = GeneratedColumn<bool>(
    'call_video',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("call_video" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _replyToIdMeta = const VerificationMeta(
    'replyToId',
  );
  @override
  late final GeneratedColumn<String> replyToId = GeneratedColumn<String>(
    'reply_to_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _editedAtMeta = const VerificationMeta(
    'editedAt',
  );
  @override
  late final GeneratedColumn<DateTime> editedAt = GeneratedColumn<DateTime>(
    'edited_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _deletedAtMeta = const VerificationMeta(
    'deletedAt',
  );
  @override
  late final GeneratedColumn<DateTime> deletedAt = GeneratedColumn<DateTime>(
    'deleted_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _myReactionMeta = const VerificationMeta(
    'myReaction',
  );
  @override
  late final GeneratedColumn<String> myReaction = GeneratedColumn<String>(
    'my_reaction',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _theirReactionMeta = const VerificationMeta(
    'theirReaction',
  );
  @override
  late final GeneratedColumn<String> theirReaction = GeneratedColumn<String>(
    'their_reaction',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    peerId,
    id,
    outgoing,
    kind,
    body,
    createdAt,
    delivery,
    isRead,
    fileName,
    filePath,
    mimeType,
    fileSize,
    transferState,
    transferProgress,
    callDuration,
    callVideo,
    replyToId,
    editedAt,
    deletedAt,
    myReaction,
    theirReaction,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('outgoing')) {
      context.handle(
        _outgoingMeta,
        outgoing.isAcceptableOrUnknown(data['outgoing']!, _outgoingMeta),
      );
    } else if (isInserting) {
      context.missing(_outgoingMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('is_read')) {
      context.handle(
        _isReadMeta,
        isRead.isAcceptableOrUnknown(data['is_read']!, _isReadMeta),
      );
    }
    if (data.containsKey('file_name')) {
      context.handle(
        _fileNameMeta,
        fileName.isAcceptableOrUnknown(data['file_name']!, _fileNameMeta),
      );
    }
    if (data.containsKey('file_path')) {
      context.handle(
        _filePathMeta,
        filePath.isAcceptableOrUnknown(data['file_path']!, _filePathMeta),
      );
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    }
    if (data.containsKey('file_size')) {
      context.handle(
        _fileSizeMeta,
        fileSize.isAcceptableOrUnknown(data['file_size']!, _fileSizeMeta),
      );
    }
    if (data.containsKey('transfer_progress')) {
      context.handle(
        _transferProgressMeta,
        transferProgress.isAcceptableOrUnknown(
          data['transfer_progress']!,
          _transferProgressMeta,
        ),
      );
    }
    if (data.containsKey('call_duration')) {
      context.handle(
        _callDurationMeta,
        callDuration.isAcceptableOrUnknown(
          data['call_duration']!,
          _callDurationMeta,
        ),
      );
    }
    if (data.containsKey('call_video')) {
      context.handle(
        _callVideoMeta,
        callVideo.isAcceptableOrUnknown(data['call_video']!, _callVideoMeta),
      );
    }
    if (data.containsKey('reply_to_id')) {
      context.handle(
        _replyToIdMeta,
        replyToId.isAcceptableOrUnknown(data['reply_to_id']!, _replyToIdMeta),
      );
    }
    if (data.containsKey('edited_at')) {
      context.handle(
        _editedAtMeta,
        editedAt.isAcceptableOrUnknown(data['edited_at']!, _editedAtMeta),
      );
    }
    if (data.containsKey('deleted_at')) {
      context.handle(
        _deletedAtMeta,
        deletedAt.isAcceptableOrUnknown(data['deleted_at']!, _deletedAtMeta),
      );
    }
    if (data.containsKey('my_reaction')) {
      context.handle(
        _myReactionMeta,
        myReaction.isAcceptableOrUnknown(data['my_reaction']!, _myReactionMeta),
      );
    }
    if (data.containsKey('their_reaction')) {
      context.handle(
        _theirReactionMeta,
        theirReaction.isAcceptableOrUnknown(
          data['their_reaction']!,
          _theirReactionMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {peerId, id};
  @override
  MessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageRow(
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      outgoing: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}outgoing'],
      )!,
      kind: $MessagesTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
      delivery: $MessagesTable.$converterdelivery.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}delivery'],
        )!,
      ),
      isRead: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_read'],
      )!,
      fileName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_name'],
      ),
      filePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}file_path'],
      ),
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      ),
      fileSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}file_size'],
      ),
      transferState: $MessagesTable.$convertertransferStaten.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}transfer_state'],
        ),
      ),
      transferProgress: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}transfer_progress'],
      ),
      callDuration: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}call_duration'],
      ),
      callVideo: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}call_video'],
      )!,
      replyToId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reply_to_id'],
      ),
      editedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}edited_at'],
      ),
      deletedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}deleted_at'],
      ),
      myReaction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}my_reaction'],
      ),
      theirReaction: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}their_reaction'],
      ),
    );
  }

  @override
  $MessagesTable createAlias(String alias) {
    return $MessagesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<MessageKind, String, String> $converterkind =
      const EnumNameConverter<MessageKind>(MessageKind.values);
  static JsonTypeConverter2<DeliveryStatus, String, String> $converterdelivery =
      const EnumNameConverter<DeliveryStatus>(DeliveryStatus.values);
  static JsonTypeConverter2<TransferState, String, String>
  $convertertransferState = const EnumNameConverter<TransferState>(
    TransferState.values,
  );
  static JsonTypeConverter2<TransferState?, String?, String?>
  $convertertransferStaten = JsonTypeConverter2.asNullable(
    $convertertransferState,
  );
}

class MessageRow extends DataClass implements Insertable<MessageRow> {
  final String peerId;
  final String id;
  final bool outgoing;
  final MessageKind kind;

  /// Message text. For calls: `Incoming` or `Outgoing`.
  final String body;
  final DateTime createdAt;
  final DeliveryStatus delivery;

  /// For incoming messages: whether the user has seen it.
  final bool isRead;
  final String? fileName;
  final String? filePath;
  final String? mimeType;
  final int? fileSize;
  final TransferState? transferState;
  final double? transferProgress;

  /// Call length as `mm:ss`, for answered calls.
  final String? callDuration;

  /// A video call (schema 4). False for voice calls, calls logged before
  /// schema 4 and every other kind of message.
  final bool callVideo;

  /// The message this one replies to (same conversation). It may since have
  /// been deleted.
  final String? replyToId;

  /// When the author last edited the text.
  final DateTime? editedAt;

  /// When the author deleted it for everyone. The row stays, without its
  /// text or file, so the conversation shows where it was.
  final DateTime? deletedAt;

  /// This user's reaction (one emoji), and the peer's.
  final String? myReaction;
  final String? theirReaction;
  const MessageRow({
    required this.peerId,
    required this.id,
    required this.outgoing,
    required this.kind,
    required this.body,
    required this.createdAt,
    required this.delivery,
    required this.isRead,
    this.fileName,
    this.filePath,
    this.mimeType,
    this.fileSize,
    this.transferState,
    this.transferProgress,
    this.callDuration,
    required this.callVideo,
    this.replyToId,
    this.editedAt,
    this.deletedAt,
    this.myReaction,
    this.theirReaction,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['peer_id'] = Variable<String>(peerId);
    map['id'] = Variable<String>(id);
    map['outgoing'] = Variable<bool>(outgoing);
    {
      map['kind'] = Variable<String>($MessagesTable.$converterkind.toSql(kind));
    }
    map['body'] = Variable<String>(body);
    map['created_at'] = Variable<DateTime>(createdAt);
    {
      map['delivery'] = Variable<String>(
        $MessagesTable.$converterdelivery.toSql(delivery),
      );
    }
    map['is_read'] = Variable<bool>(isRead);
    if (!nullToAbsent || fileName != null) {
      map['file_name'] = Variable<String>(fileName);
    }
    if (!nullToAbsent || filePath != null) {
      map['file_path'] = Variable<String>(filePath);
    }
    if (!nullToAbsent || mimeType != null) {
      map['mime_type'] = Variable<String>(mimeType);
    }
    if (!nullToAbsent || fileSize != null) {
      map['file_size'] = Variable<int>(fileSize);
    }
    if (!nullToAbsent || transferState != null) {
      map['transfer_state'] = Variable<String>(
        $MessagesTable.$convertertransferStaten.toSql(transferState),
      );
    }
    if (!nullToAbsent || transferProgress != null) {
      map['transfer_progress'] = Variable<double>(transferProgress);
    }
    if (!nullToAbsent || callDuration != null) {
      map['call_duration'] = Variable<String>(callDuration);
    }
    map['call_video'] = Variable<bool>(callVideo);
    if (!nullToAbsent || replyToId != null) {
      map['reply_to_id'] = Variable<String>(replyToId);
    }
    if (!nullToAbsent || editedAt != null) {
      map['edited_at'] = Variable<DateTime>(editedAt);
    }
    if (!nullToAbsent || deletedAt != null) {
      map['deleted_at'] = Variable<DateTime>(deletedAt);
    }
    if (!nullToAbsent || myReaction != null) {
      map['my_reaction'] = Variable<String>(myReaction);
    }
    if (!nullToAbsent || theirReaction != null) {
      map['their_reaction'] = Variable<String>(theirReaction);
    }
    return map;
  }

  MessagesCompanion toCompanion(bool nullToAbsent) {
    return MessagesCompanion(
      peerId: Value(peerId),
      id: Value(id),
      outgoing: Value(outgoing),
      kind: Value(kind),
      body: Value(body),
      createdAt: Value(createdAt),
      delivery: Value(delivery),
      isRead: Value(isRead),
      fileName: fileName == null && nullToAbsent
          ? const Value.absent()
          : Value(fileName),
      filePath: filePath == null && nullToAbsent
          ? const Value.absent()
          : Value(filePath),
      mimeType: mimeType == null && nullToAbsent
          ? const Value.absent()
          : Value(mimeType),
      fileSize: fileSize == null && nullToAbsent
          ? const Value.absent()
          : Value(fileSize),
      transferState: transferState == null && nullToAbsent
          ? const Value.absent()
          : Value(transferState),
      transferProgress: transferProgress == null && nullToAbsent
          ? const Value.absent()
          : Value(transferProgress),
      callDuration: callDuration == null && nullToAbsent
          ? const Value.absent()
          : Value(callDuration),
      callVideo: Value(callVideo),
      replyToId: replyToId == null && nullToAbsent
          ? const Value.absent()
          : Value(replyToId),
      editedAt: editedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(editedAt),
      deletedAt: deletedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(deletedAt),
      myReaction: myReaction == null && nullToAbsent
          ? const Value.absent()
          : Value(myReaction),
      theirReaction: theirReaction == null && nullToAbsent
          ? const Value.absent()
          : Value(theirReaction),
    );
  }

  factory MessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageRow(
      peerId: serializer.fromJson<String>(json['peerId']),
      id: serializer.fromJson<String>(json['id']),
      outgoing: serializer.fromJson<bool>(json['outgoing']),
      kind: $MessagesTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      body: serializer.fromJson<String>(json['body']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
      delivery: $MessagesTable.$converterdelivery.fromJson(
        serializer.fromJson<String>(json['delivery']),
      ),
      isRead: serializer.fromJson<bool>(json['isRead']),
      fileName: serializer.fromJson<String?>(json['fileName']),
      filePath: serializer.fromJson<String?>(json['filePath']),
      mimeType: serializer.fromJson<String?>(json['mimeType']),
      fileSize: serializer.fromJson<int?>(json['fileSize']),
      transferState: $MessagesTable.$convertertransferStaten.fromJson(
        serializer.fromJson<String?>(json['transferState']),
      ),
      transferProgress: serializer.fromJson<double?>(json['transferProgress']),
      callDuration: serializer.fromJson<String?>(json['callDuration']),
      callVideo: serializer.fromJson<bool>(json['callVideo']),
      replyToId: serializer.fromJson<String?>(json['replyToId']),
      editedAt: serializer.fromJson<DateTime?>(json['editedAt']),
      deletedAt: serializer.fromJson<DateTime?>(json['deletedAt']),
      myReaction: serializer.fromJson<String?>(json['myReaction']),
      theirReaction: serializer.fromJson<String?>(json['theirReaction']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'peerId': serializer.toJson<String>(peerId),
      'id': serializer.toJson<String>(id),
      'outgoing': serializer.toJson<bool>(outgoing),
      'kind': serializer.toJson<String>(
        $MessagesTable.$converterkind.toJson(kind),
      ),
      'body': serializer.toJson<String>(body),
      'createdAt': serializer.toJson<DateTime>(createdAt),
      'delivery': serializer.toJson<String>(
        $MessagesTable.$converterdelivery.toJson(delivery),
      ),
      'isRead': serializer.toJson<bool>(isRead),
      'fileName': serializer.toJson<String?>(fileName),
      'filePath': serializer.toJson<String?>(filePath),
      'mimeType': serializer.toJson<String?>(mimeType),
      'fileSize': serializer.toJson<int?>(fileSize),
      'transferState': serializer.toJson<String?>(
        $MessagesTable.$convertertransferStaten.toJson(transferState),
      ),
      'transferProgress': serializer.toJson<double?>(transferProgress),
      'callDuration': serializer.toJson<String?>(callDuration),
      'callVideo': serializer.toJson<bool>(callVideo),
      'replyToId': serializer.toJson<String?>(replyToId),
      'editedAt': serializer.toJson<DateTime?>(editedAt),
      'deletedAt': serializer.toJson<DateTime?>(deletedAt),
      'myReaction': serializer.toJson<String?>(myReaction),
      'theirReaction': serializer.toJson<String?>(theirReaction),
    };
  }

  MessageRow copyWith({
    String? peerId,
    String? id,
    bool? outgoing,
    MessageKind? kind,
    String? body,
    DateTime? createdAt,
    DeliveryStatus? delivery,
    bool? isRead,
    Value<String?> fileName = const Value.absent(),
    Value<String?> filePath = const Value.absent(),
    Value<String?> mimeType = const Value.absent(),
    Value<int?> fileSize = const Value.absent(),
    Value<TransferState?> transferState = const Value.absent(),
    Value<double?> transferProgress = const Value.absent(),
    Value<String?> callDuration = const Value.absent(),
    bool? callVideo,
    Value<String?> replyToId = const Value.absent(),
    Value<DateTime?> editedAt = const Value.absent(),
    Value<DateTime?> deletedAt = const Value.absent(),
    Value<String?> myReaction = const Value.absent(),
    Value<String?> theirReaction = const Value.absent(),
  }) => MessageRow(
    peerId: peerId ?? this.peerId,
    id: id ?? this.id,
    outgoing: outgoing ?? this.outgoing,
    kind: kind ?? this.kind,
    body: body ?? this.body,
    createdAt: createdAt ?? this.createdAt,
    delivery: delivery ?? this.delivery,
    isRead: isRead ?? this.isRead,
    fileName: fileName.present ? fileName.value : this.fileName,
    filePath: filePath.present ? filePath.value : this.filePath,
    mimeType: mimeType.present ? mimeType.value : this.mimeType,
    fileSize: fileSize.present ? fileSize.value : this.fileSize,
    transferState: transferState.present
        ? transferState.value
        : this.transferState,
    transferProgress: transferProgress.present
        ? transferProgress.value
        : this.transferProgress,
    callDuration: callDuration.present ? callDuration.value : this.callDuration,
    callVideo: callVideo ?? this.callVideo,
    replyToId: replyToId.present ? replyToId.value : this.replyToId,
    editedAt: editedAt.present ? editedAt.value : this.editedAt,
    deletedAt: deletedAt.present ? deletedAt.value : this.deletedAt,
    myReaction: myReaction.present ? myReaction.value : this.myReaction,
    theirReaction: theirReaction.present
        ? theirReaction.value
        : this.theirReaction,
  );
  MessageRow copyWithCompanion(MessagesCompanion data) {
    return MessageRow(
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      id: data.id.present ? data.id.value : this.id,
      outgoing: data.outgoing.present ? data.outgoing.value : this.outgoing,
      kind: data.kind.present ? data.kind.value : this.kind,
      body: data.body.present ? data.body.value : this.body,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      delivery: data.delivery.present ? data.delivery.value : this.delivery,
      isRead: data.isRead.present ? data.isRead.value : this.isRead,
      fileName: data.fileName.present ? data.fileName.value : this.fileName,
      filePath: data.filePath.present ? data.filePath.value : this.filePath,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      fileSize: data.fileSize.present ? data.fileSize.value : this.fileSize,
      transferState: data.transferState.present
          ? data.transferState.value
          : this.transferState,
      transferProgress: data.transferProgress.present
          ? data.transferProgress.value
          : this.transferProgress,
      callDuration: data.callDuration.present
          ? data.callDuration.value
          : this.callDuration,
      callVideo: data.callVideo.present ? data.callVideo.value : this.callVideo,
      replyToId: data.replyToId.present ? data.replyToId.value : this.replyToId,
      editedAt: data.editedAt.present ? data.editedAt.value : this.editedAt,
      deletedAt: data.deletedAt.present ? data.deletedAt.value : this.deletedAt,
      myReaction: data.myReaction.present
          ? data.myReaction.value
          : this.myReaction,
      theirReaction: data.theirReaction.present
          ? data.theirReaction.value
          : this.theirReaction,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageRow(')
          ..write('peerId: $peerId, ')
          ..write('id: $id, ')
          ..write('outgoing: $outgoing, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt, ')
          ..write('delivery: $delivery, ')
          ..write('isRead: $isRead, ')
          ..write('fileName: $fileName, ')
          ..write('filePath: $filePath, ')
          ..write('mimeType: $mimeType, ')
          ..write('fileSize: $fileSize, ')
          ..write('transferState: $transferState, ')
          ..write('transferProgress: $transferProgress, ')
          ..write('callDuration: $callDuration, ')
          ..write('callVideo: $callVideo, ')
          ..write('replyToId: $replyToId, ')
          ..write('editedAt: $editedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('myReaction: $myReaction, ')
          ..write('theirReaction: $theirReaction')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
    peerId,
    id,
    outgoing,
    kind,
    body,
    createdAt,
    delivery,
    isRead,
    fileName,
    filePath,
    mimeType,
    fileSize,
    transferState,
    transferProgress,
    callDuration,
    callVideo,
    replyToId,
    editedAt,
    deletedAt,
    myReaction,
    theirReaction,
  ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageRow &&
          other.peerId == this.peerId &&
          other.id == this.id &&
          other.outgoing == this.outgoing &&
          other.kind == this.kind &&
          other.body == this.body &&
          other.createdAt == this.createdAt &&
          other.delivery == this.delivery &&
          other.isRead == this.isRead &&
          other.fileName == this.fileName &&
          other.filePath == this.filePath &&
          other.mimeType == this.mimeType &&
          other.fileSize == this.fileSize &&
          other.transferState == this.transferState &&
          other.transferProgress == this.transferProgress &&
          other.callDuration == this.callDuration &&
          other.callVideo == this.callVideo &&
          other.replyToId == this.replyToId &&
          other.editedAt == this.editedAt &&
          other.deletedAt == this.deletedAt &&
          other.myReaction == this.myReaction &&
          other.theirReaction == this.theirReaction);
}

class MessagesCompanion extends UpdateCompanion<MessageRow> {
  final Value<String> peerId;
  final Value<String> id;
  final Value<bool> outgoing;
  final Value<MessageKind> kind;
  final Value<String> body;
  final Value<DateTime> createdAt;
  final Value<DeliveryStatus> delivery;
  final Value<bool> isRead;
  final Value<String?> fileName;
  final Value<String?> filePath;
  final Value<String?> mimeType;
  final Value<int?> fileSize;
  final Value<TransferState?> transferState;
  final Value<double?> transferProgress;
  final Value<String?> callDuration;
  final Value<bool> callVideo;
  final Value<String?> replyToId;
  final Value<DateTime?> editedAt;
  final Value<DateTime?> deletedAt;
  final Value<String?> myReaction;
  final Value<String?> theirReaction;
  final Value<int> rowid;
  const MessagesCompanion({
    this.peerId = const Value.absent(),
    this.id = const Value.absent(),
    this.outgoing = const Value.absent(),
    this.kind = const Value.absent(),
    this.body = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.delivery = const Value.absent(),
    this.isRead = const Value.absent(),
    this.fileName = const Value.absent(),
    this.filePath = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.transferState = const Value.absent(),
    this.transferProgress = const Value.absent(),
    this.callDuration = const Value.absent(),
    this.callVideo = const Value.absent(),
    this.replyToId = const Value.absent(),
    this.editedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.myReaction = const Value.absent(),
    this.theirReaction = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessagesCompanion.insert({
    required String peerId,
    required String id,
    required bool outgoing,
    required MessageKind kind,
    this.body = const Value.absent(),
    required DateTime createdAt,
    required DeliveryStatus delivery,
    this.isRead = const Value.absent(),
    this.fileName = const Value.absent(),
    this.filePath = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.fileSize = const Value.absent(),
    this.transferState = const Value.absent(),
    this.transferProgress = const Value.absent(),
    this.callDuration = const Value.absent(),
    this.callVideo = const Value.absent(),
    this.replyToId = const Value.absent(),
    this.editedAt = const Value.absent(),
    this.deletedAt = const Value.absent(),
    this.myReaction = const Value.absent(),
    this.theirReaction = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : peerId = Value(peerId),
       id = Value(id),
       outgoing = Value(outgoing),
       kind = Value(kind),
       createdAt = Value(createdAt),
       delivery = Value(delivery);
  static Insertable<MessageRow> custom({
    Expression<String>? peerId,
    Expression<String>? id,
    Expression<bool>? outgoing,
    Expression<String>? kind,
    Expression<String>? body,
    Expression<DateTime>? createdAt,
    Expression<String>? delivery,
    Expression<bool>? isRead,
    Expression<String>? fileName,
    Expression<String>? filePath,
    Expression<String>? mimeType,
    Expression<int>? fileSize,
    Expression<String>? transferState,
    Expression<double>? transferProgress,
    Expression<String>? callDuration,
    Expression<bool>? callVideo,
    Expression<String>? replyToId,
    Expression<DateTime>? editedAt,
    Expression<DateTime>? deletedAt,
    Expression<String>? myReaction,
    Expression<String>? theirReaction,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (peerId != null) 'peer_id': peerId,
      if (id != null) 'id': id,
      if (outgoing != null) 'outgoing': outgoing,
      if (kind != null) 'kind': kind,
      if (body != null) 'body': body,
      if (createdAt != null) 'created_at': createdAt,
      if (delivery != null) 'delivery': delivery,
      if (isRead != null) 'is_read': isRead,
      if (fileName != null) 'file_name': fileName,
      if (filePath != null) 'file_path': filePath,
      if (mimeType != null) 'mime_type': mimeType,
      if (fileSize != null) 'file_size': fileSize,
      if (transferState != null) 'transfer_state': transferState,
      if (transferProgress != null) 'transfer_progress': transferProgress,
      if (callDuration != null) 'call_duration': callDuration,
      if (callVideo != null) 'call_video': callVideo,
      if (replyToId != null) 'reply_to_id': replyToId,
      if (editedAt != null) 'edited_at': editedAt,
      if (deletedAt != null) 'deleted_at': deletedAt,
      if (myReaction != null) 'my_reaction': myReaction,
      if (theirReaction != null) 'their_reaction': theirReaction,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessagesCompanion copyWith({
    Value<String>? peerId,
    Value<String>? id,
    Value<bool>? outgoing,
    Value<MessageKind>? kind,
    Value<String>? body,
    Value<DateTime>? createdAt,
    Value<DeliveryStatus>? delivery,
    Value<bool>? isRead,
    Value<String?>? fileName,
    Value<String?>? filePath,
    Value<String?>? mimeType,
    Value<int?>? fileSize,
    Value<TransferState?>? transferState,
    Value<double?>? transferProgress,
    Value<String?>? callDuration,
    Value<bool>? callVideo,
    Value<String?>? replyToId,
    Value<DateTime?>? editedAt,
    Value<DateTime?>? deletedAt,
    Value<String?>? myReaction,
    Value<String?>? theirReaction,
    Value<int>? rowid,
  }) {
    return MessagesCompanion(
      peerId: peerId ?? this.peerId,
      id: id ?? this.id,
      outgoing: outgoing ?? this.outgoing,
      kind: kind ?? this.kind,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      delivery: delivery ?? this.delivery,
      isRead: isRead ?? this.isRead,
      fileName: fileName ?? this.fileName,
      filePath: filePath ?? this.filePath,
      mimeType: mimeType ?? this.mimeType,
      fileSize: fileSize ?? this.fileSize,
      transferState: transferState ?? this.transferState,
      transferProgress: transferProgress ?? this.transferProgress,
      callDuration: callDuration ?? this.callDuration,
      callVideo: callVideo ?? this.callVideo,
      replyToId: replyToId ?? this.replyToId,
      editedAt: editedAt ?? this.editedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      myReaction: myReaction ?? this.myReaction,
      theirReaction: theirReaction ?? this.theirReaction,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (outgoing.present) {
      map['outgoing'] = Variable<bool>(outgoing.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $MessagesTable.$converterkind.toSql(kind.value),
      );
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (delivery.present) {
      map['delivery'] = Variable<String>(
        $MessagesTable.$converterdelivery.toSql(delivery.value),
      );
    }
    if (isRead.present) {
      map['is_read'] = Variable<bool>(isRead.value);
    }
    if (fileName.present) {
      map['file_name'] = Variable<String>(fileName.value);
    }
    if (filePath.present) {
      map['file_path'] = Variable<String>(filePath.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (fileSize.present) {
      map['file_size'] = Variable<int>(fileSize.value);
    }
    if (transferState.present) {
      map['transfer_state'] = Variable<String>(
        $MessagesTable.$convertertransferStaten.toSql(transferState.value),
      );
    }
    if (transferProgress.present) {
      map['transfer_progress'] = Variable<double>(transferProgress.value);
    }
    if (callDuration.present) {
      map['call_duration'] = Variable<String>(callDuration.value);
    }
    if (callVideo.present) {
      map['call_video'] = Variable<bool>(callVideo.value);
    }
    if (replyToId.present) {
      map['reply_to_id'] = Variable<String>(replyToId.value);
    }
    if (editedAt.present) {
      map['edited_at'] = Variable<DateTime>(editedAt.value);
    }
    if (deletedAt.present) {
      map['deleted_at'] = Variable<DateTime>(deletedAt.value);
    }
    if (myReaction.present) {
      map['my_reaction'] = Variable<String>(myReaction.value);
    }
    if (theirReaction.present) {
      map['their_reaction'] = Variable<String>(theirReaction.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('peerId: $peerId, ')
          ..write('id: $id, ')
          ..write('outgoing: $outgoing, ')
          ..write('kind: $kind, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt, ')
          ..write('delivery: $delivery, ')
          ..write('isRead: $isRead, ')
          ..write('fileName: $fileName, ')
          ..write('filePath: $filePath, ')
          ..write('mimeType: $mimeType, ')
          ..write('fileSize: $fileSize, ')
          ..write('transferState: $transferState, ')
          ..write('transferProgress: $transferProgress, ')
          ..write('callDuration: $callDuration, ')
          ..write('callVideo: $callVideo, ')
          ..write('replyToId: $replyToId, ')
          ..write('editedAt: $editedAt, ')
          ..write('deletedAt: $deletedAt, ')
          ..write('myReaction: $myReaction, ')
          ..write('theirReaction: $theirReaction, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PeerIdentitiesTable extends PeerIdentities
    with TableInfo<$PeerIdentitiesTable, PeerIdentityRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeerIdentitiesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _publicKeyMeta = const VerificationMeta(
    'publicKey',
  );
  @override
  late final GeneratedColumn<Uint8List> publicKey = GeneratedColumn<Uint8List>(
    'public_key',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _verifiedMeta = const VerificationMeta(
    'verified',
  );
  @override
  late final GeneratedColumn<bool> verified = GeneratedColumn<bool>(
    'verified',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("verified" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _firstSeenAtMeta = const VerificationMeta(
    'firstSeenAt',
  );
  @override
  late final GeneratedColumn<DateTime> firstSeenAt = GeneratedColumn<DateTime>(
    'first_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
    defaultValue: currentDateAndTime,
  );
  static const VerificationMeta _pendingKeyMeta = const VerificationMeta(
    'pendingKey',
  );
  @override
  late final GeneratedColumn<Uint8List> pendingKey = GeneratedColumn<Uint8List>(
    'pending_key',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    peerId,
    publicKey,
    verified,
    firstSeenAt,
    pendingKey,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'peer_identities';
  @override
  VerificationContext validateIntegrity(
    Insertable<PeerIdentityRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('public_key')) {
      context.handle(
        _publicKeyMeta,
        publicKey.isAcceptableOrUnknown(data['public_key']!, _publicKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_publicKeyMeta);
    }
    if (data.containsKey('verified')) {
      context.handle(
        _verifiedMeta,
        verified.isAcceptableOrUnknown(data['verified']!, _verifiedMeta),
      );
    }
    if (data.containsKey('first_seen_at')) {
      context.handle(
        _firstSeenAtMeta,
        firstSeenAt.isAcceptableOrUnknown(
          data['first_seen_at']!,
          _firstSeenAtMeta,
        ),
      );
    }
    if (data.containsKey('pending_key')) {
      context.handle(
        _pendingKeyMeta,
        pendingKey.isAcceptableOrUnknown(data['pending_key']!, _pendingKeyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {peerId};
  @override
  PeerIdentityRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PeerIdentityRow(
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      publicKey: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}public_key'],
      )!,
      verified: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}verified'],
      )!,
      firstSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}first_seen_at'],
      )!,
      pendingKey: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}pending_key'],
      ),
    );
  }

  @override
  $PeerIdentitiesTable createAlias(String alias) {
    return $PeerIdentitiesTable(attachedDatabase, alias);
  }
}

class PeerIdentityRow extends DataClass implements Insertable<PeerIdentityRow> {
  final String peerId;

  /// Ed25519 public key accepted for this peer.
  final Uint8List publicKey;

  /// The user compared safety numbers and confirmed this key.
  final bool verified;
  final DateTime firstSeenAt;

  /// A different key the peer presented later. Connections are refused until
  /// the user accepts it.
  final Uint8List? pendingKey;
  const PeerIdentityRow({
    required this.peerId,
    required this.publicKey,
    required this.verified,
    required this.firstSeenAt,
    this.pendingKey,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['peer_id'] = Variable<String>(peerId);
    map['public_key'] = Variable<Uint8List>(publicKey);
    map['verified'] = Variable<bool>(verified);
    map['first_seen_at'] = Variable<DateTime>(firstSeenAt);
    if (!nullToAbsent || pendingKey != null) {
      map['pending_key'] = Variable<Uint8List>(pendingKey);
    }
    return map;
  }

  PeerIdentitiesCompanion toCompanion(bool nullToAbsent) {
    return PeerIdentitiesCompanion(
      peerId: Value(peerId),
      publicKey: Value(publicKey),
      verified: Value(verified),
      firstSeenAt: Value(firstSeenAt),
      pendingKey: pendingKey == null && nullToAbsent
          ? const Value.absent()
          : Value(pendingKey),
    );
  }

  factory PeerIdentityRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PeerIdentityRow(
      peerId: serializer.fromJson<String>(json['peerId']),
      publicKey: serializer.fromJson<Uint8List>(json['publicKey']),
      verified: serializer.fromJson<bool>(json['verified']),
      firstSeenAt: serializer.fromJson<DateTime>(json['firstSeenAt']),
      pendingKey: serializer.fromJson<Uint8List?>(json['pendingKey']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'peerId': serializer.toJson<String>(peerId),
      'publicKey': serializer.toJson<Uint8List>(publicKey),
      'verified': serializer.toJson<bool>(verified),
      'firstSeenAt': serializer.toJson<DateTime>(firstSeenAt),
      'pendingKey': serializer.toJson<Uint8List?>(pendingKey),
    };
  }

  PeerIdentityRow copyWith({
    String? peerId,
    Uint8List? publicKey,
    bool? verified,
    DateTime? firstSeenAt,
    Value<Uint8List?> pendingKey = const Value.absent(),
  }) => PeerIdentityRow(
    peerId: peerId ?? this.peerId,
    publicKey: publicKey ?? this.publicKey,
    verified: verified ?? this.verified,
    firstSeenAt: firstSeenAt ?? this.firstSeenAt,
    pendingKey: pendingKey.present ? pendingKey.value : this.pendingKey,
  );
  PeerIdentityRow copyWithCompanion(PeerIdentitiesCompanion data) {
    return PeerIdentityRow(
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      publicKey: data.publicKey.present ? data.publicKey.value : this.publicKey,
      verified: data.verified.present ? data.verified.value : this.verified,
      firstSeenAt: data.firstSeenAt.present
          ? data.firstSeenAt.value
          : this.firstSeenAt,
      pendingKey: data.pendingKey.present
          ? data.pendingKey.value
          : this.pendingKey,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PeerIdentityRow(')
          ..write('peerId: $peerId, ')
          ..write('publicKey: $publicKey, ')
          ..write('verified: $verified, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('pendingKey: $pendingKey')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    peerId,
    $driftBlobEquality.hash(publicKey),
    verified,
    firstSeenAt,
    $driftBlobEquality.hash(pendingKey),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PeerIdentityRow &&
          other.peerId == this.peerId &&
          $driftBlobEquality.equals(other.publicKey, this.publicKey) &&
          other.verified == this.verified &&
          other.firstSeenAt == this.firstSeenAt &&
          $driftBlobEquality.equals(other.pendingKey, this.pendingKey));
}

class PeerIdentitiesCompanion extends UpdateCompanion<PeerIdentityRow> {
  final Value<String> peerId;
  final Value<Uint8List> publicKey;
  final Value<bool> verified;
  final Value<DateTime> firstSeenAt;
  final Value<Uint8List?> pendingKey;
  final Value<int> rowid;
  const PeerIdentitiesCompanion({
    this.peerId = const Value.absent(),
    this.publicKey = const Value.absent(),
    this.verified = const Value.absent(),
    this.firstSeenAt = const Value.absent(),
    this.pendingKey = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PeerIdentitiesCompanion.insert({
    required String peerId,
    required Uint8List publicKey,
    this.verified = const Value.absent(),
    this.firstSeenAt = const Value.absent(),
    this.pendingKey = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : peerId = Value(peerId),
       publicKey = Value(publicKey);
  static Insertable<PeerIdentityRow> custom({
    Expression<String>? peerId,
    Expression<Uint8List>? publicKey,
    Expression<bool>? verified,
    Expression<DateTime>? firstSeenAt,
    Expression<Uint8List>? pendingKey,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (peerId != null) 'peer_id': peerId,
      if (publicKey != null) 'public_key': publicKey,
      if (verified != null) 'verified': verified,
      if (firstSeenAt != null) 'first_seen_at': firstSeenAt,
      if (pendingKey != null) 'pending_key': pendingKey,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PeerIdentitiesCompanion copyWith({
    Value<String>? peerId,
    Value<Uint8List>? publicKey,
    Value<bool>? verified,
    Value<DateTime>? firstSeenAt,
    Value<Uint8List?>? pendingKey,
    Value<int>? rowid,
  }) {
    return PeerIdentitiesCompanion(
      peerId: peerId ?? this.peerId,
      publicKey: publicKey ?? this.publicKey,
      verified: verified ?? this.verified,
      firstSeenAt: firstSeenAt ?? this.firstSeenAt,
      pendingKey: pendingKey ?? this.pendingKey,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (publicKey.present) {
      map['public_key'] = Variable<Uint8List>(publicKey.value);
    }
    if (verified.present) {
      map['verified'] = Variable<bool>(verified.value);
    }
    if (firstSeenAt.present) {
      map['first_seen_at'] = Variable<DateTime>(firstSeenAt.value);
    }
    if (pendingKey.present) {
      map['pending_key'] = Variable<Uint8List>(pendingKey.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PeerIdentitiesCompanion(')
          ..write('peerId: $peerId, ')
          ..write('publicKey: $publicKey, ')
          ..write('verified: $verified, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('pendingKey: $pendingKey, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PendingActionsTable extends PendingActions
    with TableInfo<$PendingActionsTable, PendingActionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PendingActionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES peers (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<String> payload = GeneratedColumn<String>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, peerId, payload, createdAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'pending_actions';
  @override
  VerificationContext validateIntegrity(
    Insertable<PendingActionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  PendingActionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PendingActionRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $PendingActionsTable createAlias(String alias) {
    return $PendingActionsTable(attachedDatabase, alias);
  }
}

class PendingActionRow extends DataClass
    implements Insertable<PendingActionRow> {
  final int id;
  final String peerId;

  /// The action as sent: JSON with `type` and its fields.
  final String payload;
  final DateTime createdAt;
  const PendingActionRow({
    required this.id,
    required this.peerId,
    required this.payload,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['peer_id'] = Variable<String>(peerId);
    map['payload'] = Variable<String>(payload);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  PendingActionsCompanion toCompanion(bool nullToAbsent) {
    return PendingActionsCompanion(
      id: Value(id),
      peerId: Value(peerId),
      payload: Value(payload),
      createdAt: Value(createdAt),
    );
  }

  factory PendingActionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PendingActionRow(
      id: serializer.fromJson<int>(json['id']),
      peerId: serializer.fromJson<String>(json['peerId']),
      payload: serializer.fromJson<String>(json['payload']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'peerId': serializer.toJson<String>(peerId),
      'payload': serializer.toJson<String>(payload),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  PendingActionRow copyWith({
    int? id,
    String? peerId,
    String? payload,
    DateTime? createdAt,
  }) => PendingActionRow(
    id: id ?? this.id,
    peerId: peerId ?? this.peerId,
    payload: payload ?? this.payload,
    createdAt: createdAt ?? this.createdAt,
  );
  PendingActionRow copyWithCompanion(PendingActionsCompanion data) {
    return PendingActionRow(
      id: data.id.present ? data.id.value : this.id,
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      payload: data.payload.present ? data.payload.value : this.payload,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PendingActionRow(')
          ..write('id: $id, ')
          ..write('peerId: $peerId, ')
          ..write('payload: $payload, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, peerId, payload, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PendingActionRow &&
          other.id == this.id &&
          other.peerId == this.peerId &&
          other.payload == this.payload &&
          other.createdAt == this.createdAt);
}

class PendingActionsCompanion extends UpdateCompanion<PendingActionRow> {
  final Value<int> id;
  final Value<String> peerId;
  final Value<String> payload;
  final Value<DateTime> createdAt;
  const PendingActionsCompanion({
    this.id = const Value.absent(),
    this.peerId = const Value.absent(),
    this.payload = const Value.absent(),
    this.createdAt = const Value.absent(),
  });
  PendingActionsCompanion.insert({
    this.id = const Value.absent(),
    required String peerId,
    required String payload,
    required DateTime createdAt,
  }) : peerId = Value(peerId),
       payload = Value(payload),
       createdAt = Value(createdAt);
  static Insertable<PendingActionRow> custom({
    Expression<int>? id,
    Expression<String>? peerId,
    Expression<String>? payload,
    Expression<DateTime>? createdAt,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (peerId != null) 'peer_id': peerId,
      if (payload != null) 'payload': payload,
      if (createdAt != null) 'created_at': createdAt,
    });
  }

  PendingActionsCompanion copyWith({
    Value<int>? id,
    Value<String>? peerId,
    Value<String>? payload,
    Value<DateTime>? createdAt,
  }) {
    return PendingActionsCompanion(
      id: id ?? this.id,
      peerId: peerId ?? this.peerId,
      payload: payload ?? this.payload,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<String>(payload.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PendingActionsCompanion(')
          ..write('id: $id, ')
          ..write('peerId: $peerId, ')
          ..write('payload: $payload, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }
}

class $PeerAddressesTable extends PeerAddresses
    with TableInfo<$PeerAddressesTable, PeerAddressRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeerAddressesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _hostMeta = const VerificationMeta('host');
  @override
  late final GeneratedColumn<String> host = GeneratedColumn<String>(
    'host',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _portMeta = const VerificationMeta('port');
  @override
  late final GeneratedColumn<int> port = GeneratedColumn<int>(
    'port',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceMeta = const VerificationMeta('source');
  @override
  late final GeneratedColumn<String> source = GeneratedColumn<String>(
    'source',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSuccessAtMeta = const VerificationMeta(
    'lastSuccessAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastSuccessAt =
      GeneratedColumn<DateTime>(
        'last_success_at',
        aliasedName,
        false,
        type: DriftSqlType.dateTime,
        requiredDuringInsert: true,
      );
  @override
  List<GeneratedColumn> get $columns => [
    peerId,
    host,
    port,
    source,
    lastSuccessAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'peer_addresses';
  @override
  VerificationContext validateIntegrity(
    Insertable<PeerAddressRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('host')) {
      context.handle(
        _hostMeta,
        host.isAcceptableOrUnknown(data['host']!, _hostMeta),
      );
    } else if (isInserting) {
      context.missing(_hostMeta);
    }
    if (data.containsKey('port')) {
      context.handle(
        _portMeta,
        port.isAcceptableOrUnknown(data['port']!, _portMeta),
      );
    } else if (isInserting) {
      context.missing(_portMeta);
    }
    if (data.containsKey('source')) {
      context.handle(
        _sourceMeta,
        source.isAcceptableOrUnknown(data['source']!, _sourceMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceMeta);
    }
    if (data.containsKey('last_success_at')) {
      context.handle(
        _lastSuccessAtMeta,
        lastSuccessAt.isAcceptableOrUnknown(
          data['last_success_at']!,
          _lastSuccessAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastSuccessAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {peerId, host, port};
  @override
  PeerAddressRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PeerAddressRow(
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      host: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}host'],
      )!,
      port: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}port'],
      )!,
      source: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source'],
      )!,
      lastSuccessAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_success_at'],
      )!,
    );
  }

  @override
  $PeerAddressesTable createAlias(String alias) {
    return $PeerAddressesTable(attachedDatabase, alias);
  }
}

class PeerAddressRow extends DataClass implements Insertable<PeerAddressRow> {
  final String peerId;
  final String host;
  final int port;

  /// `dialed`: this device connected to it there. `incoming`: it connected
  /// from there (behind NAT that is the router's address).
  final String source;

  /// When a connection at this address last completed its handshake.
  final DateTime lastSuccessAt;
  const PeerAddressRow({
    required this.peerId,
    required this.host,
    required this.port,
    required this.source,
    required this.lastSuccessAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['peer_id'] = Variable<String>(peerId);
    map['host'] = Variable<String>(host);
    map['port'] = Variable<int>(port);
    map['source'] = Variable<String>(source);
    map['last_success_at'] = Variable<DateTime>(lastSuccessAt);
    return map;
  }

  PeerAddressesCompanion toCompanion(bool nullToAbsent) {
    return PeerAddressesCompanion(
      peerId: Value(peerId),
      host: Value(host),
      port: Value(port),
      source: Value(source),
      lastSuccessAt: Value(lastSuccessAt),
    );
  }

  factory PeerAddressRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PeerAddressRow(
      peerId: serializer.fromJson<String>(json['peerId']),
      host: serializer.fromJson<String>(json['host']),
      port: serializer.fromJson<int>(json['port']),
      source: serializer.fromJson<String>(json['source']),
      lastSuccessAt: serializer.fromJson<DateTime>(json['lastSuccessAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'peerId': serializer.toJson<String>(peerId),
      'host': serializer.toJson<String>(host),
      'port': serializer.toJson<int>(port),
      'source': serializer.toJson<String>(source),
      'lastSuccessAt': serializer.toJson<DateTime>(lastSuccessAt),
    };
  }

  PeerAddressRow copyWith({
    String? peerId,
    String? host,
    int? port,
    String? source,
    DateTime? lastSuccessAt,
  }) => PeerAddressRow(
    peerId: peerId ?? this.peerId,
    host: host ?? this.host,
    port: port ?? this.port,
    source: source ?? this.source,
    lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
  );
  PeerAddressRow copyWithCompanion(PeerAddressesCompanion data) {
    return PeerAddressRow(
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      host: data.host.present ? data.host.value : this.host,
      port: data.port.present ? data.port.value : this.port,
      source: data.source.present ? data.source.value : this.source,
      lastSuccessAt: data.lastSuccessAt.present
          ? data.lastSuccessAt.value
          : this.lastSuccessAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PeerAddressRow(')
          ..write('peerId: $peerId, ')
          ..write('host: $host, ')
          ..write('port: $port, ')
          ..write('source: $source, ')
          ..write('lastSuccessAt: $lastSuccessAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(peerId, host, port, source, lastSuccessAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PeerAddressRow &&
          other.peerId == this.peerId &&
          other.host == this.host &&
          other.port == this.port &&
          other.source == this.source &&
          other.lastSuccessAt == this.lastSuccessAt);
}

class PeerAddressesCompanion extends UpdateCompanion<PeerAddressRow> {
  final Value<String> peerId;
  final Value<String> host;
  final Value<int> port;
  final Value<String> source;
  final Value<DateTime> lastSuccessAt;
  final Value<int> rowid;
  const PeerAddressesCompanion({
    this.peerId = const Value.absent(),
    this.host = const Value.absent(),
    this.port = const Value.absent(),
    this.source = const Value.absent(),
    this.lastSuccessAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PeerAddressesCompanion.insert({
    required String peerId,
    required String host,
    required int port,
    required String source,
    required DateTime lastSuccessAt,
    this.rowid = const Value.absent(),
  }) : peerId = Value(peerId),
       host = Value(host),
       port = Value(port),
       source = Value(source),
       lastSuccessAt = Value(lastSuccessAt);
  static Insertable<PeerAddressRow> custom({
    Expression<String>? peerId,
    Expression<String>? host,
    Expression<int>? port,
    Expression<String>? source,
    Expression<DateTime>? lastSuccessAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (peerId != null) 'peer_id': peerId,
      if (host != null) 'host': host,
      if (port != null) 'port': port,
      if (source != null) 'source': source,
      if (lastSuccessAt != null) 'last_success_at': lastSuccessAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PeerAddressesCompanion copyWith({
    Value<String>? peerId,
    Value<String>? host,
    Value<int>? port,
    Value<String>? source,
    Value<DateTime>? lastSuccessAt,
    Value<int>? rowid,
  }) {
    return PeerAddressesCompanion(
      peerId: peerId ?? this.peerId,
      host: host ?? this.host,
      port: port ?? this.port,
      source: source ?? this.source,
      lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (host.present) {
      map['host'] = Variable<String>(host.value);
    }
    if (port.present) {
      map['port'] = Variable<int>(port.value);
    }
    if (source.present) {
      map['source'] = Variable<String>(source.value);
    }
    if (lastSuccessAt.present) {
      map['last_success_at'] = Variable<DateTime>(lastSuccessAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PeerAddressesCompanion(')
          ..write('peerId: $peerId, ')
          ..write('host: $host, ')
          ..write('port: $port, ')
          ..write('source: $source, ')
          ..write('lastSuccessAt: $lastSuccessAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $PeersTable peers = $PeersTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $PeerIdentitiesTable peerIdentities = $PeerIdentitiesTable(this);
  late final $PendingActionsTable pendingActions = $PendingActionsTable(this);
  late final $PeerAddressesTable peerAddresses = $PeerAddressesTable(this);
  late final Index messagesByPeerTime = Index(
    'messages_by_peer_time',
    'CREATE INDEX messages_by_peer_time ON messages (peer_id, created_at)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    peers,
    messages,
    peerIdentities,
    pendingActions,
    peerAddresses,
    messagesByPeerTime,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'peers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('messages', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'peers',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('pending_actions', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$PeersTableCreateCompanionBuilder =
    PeersCompanion Function({
      required String id,
      required String displayName,
      required DateTime lastSeenAt,
      Value<DateTime> createdAt,
      Value<DateTime?> pinnedAt,
      Value<bool> autoConnect,
      Value<int> rowid,
    });
typedef $$PeersTableUpdateCompanionBuilder =
    PeersCompanion Function({
      Value<String> id,
      Value<String> displayName,
      Value<DateTime> lastSeenAt,
      Value<DateTime> createdAt,
      Value<DateTime?> pinnedAt,
      Value<bool> autoConnect,
      Value<int> rowid,
    });

final class $$PeersTableReferences
    extends BaseReferences<_$AppDatabase, $PeersTable, PeerRow> {
  $$PeersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$MessagesTable, List<MessageRow>>
  _messagesRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.messages,
    aliasName: 'peers__id__messages__peer_id',
  );

  $$MessagesTableProcessedTableManager get messagesRefs {
    final manager = $$MessagesTableTableManager(
      $_db,
      $_db.messages,
    ).filter((f) => f.peerId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_messagesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PendingActionsTable, List<PendingActionRow>>
  _pendingActionsRefsTable(_$AppDatabase db) => MultiTypedResultKey.fromTable(
    db.pendingActions,
    aliasName: 'peers__id__pending_actions__peer_id',
  );

  $$PendingActionsTableProcessedTableManager get pendingActionsRefs {
    final manager = $$PendingActionsTableTableManager(
      $_db,
      $_db.pendingActions,
    ).filter((f) => f.peerId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_pendingActionsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$PeersTableFilterComposer extends Composer<_$AppDatabase, $PeersTable> {
  $$PeersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get pinnedAt => $composableBuilder(
    column: $table.pinnedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get autoConnect => $composableBuilder(
    column: $table.autoConnect,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> messagesRefs(
    Expression<bool> Function($$MessagesTableFilterComposer f) f,
  ) {
    final $$MessagesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messages,
      getReferencedColumn: (t) => t.peerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableFilterComposer(
            $db: $db,
            $table: $db.messages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> pendingActionsRefs(
    Expression<bool> Function($$PendingActionsTableFilterComposer f) f,
  ) {
    final $$PendingActionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingActions,
      getReferencedColumn: (t) => t.peerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PendingActionsTableFilterComposer(
            $db: $db,
            $table: $db.pendingActions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PeersTableOrderingComposer
    extends Composer<_$AppDatabase, $PeersTable> {
  $$PeersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get pinnedAt => $composableBuilder(
    column: $table.pinnedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get autoConnect => $composableBuilder(
    column: $table.autoConnect,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeersTableAnnotationComposer
    extends Composer<_$AppDatabase, $PeersTable> {
  $$PeersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastSeenAt => $composableBuilder(
    column: $table.lastSeenAt,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<DateTime> get pinnedAt =>
      $composableBuilder(column: $table.pinnedAt, builder: (column) => column);

  GeneratedColumn<bool> get autoConnect => $composableBuilder(
    column: $table.autoConnect,
    builder: (column) => column,
  );

  Expression<T> messagesRefs<T extends Object>(
    Expression<T> Function($$MessagesTableAnnotationComposer a) f,
  ) {
    final $$MessagesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.messages,
      getReferencedColumn: (t) => t.peerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$MessagesTableAnnotationComposer(
            $db: $db,
            $table: $db.messages,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> pendingActionsRefs<T extends Object>(
    Expression<T> Function($$PendingActionsTableAnnotationComposer a) f,
  ) {
    final $$PendingActionsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.pendingActions,
      getReferencedColumn: (t) => t.peerId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PendingActionsTableAnnotationComposer(
            $db: $db,
            $table: $db.pendingActions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$PeersTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PeersTable,
          PeerRow,
          $$PeersTableFilterComposer,
          $$PeersTableOrderingComposer,
          $$PeersTableAnnotationComposer,
          $$PeersTableCreateCompanionBuilder,
          $$PeersTableUpdateCompanionBuilder,
          (PeerRow, $$PeersTableReferences),
          PeerRow,
          PrefetchHooks Function({bool messagesRefs, bool pendingActionsRefs})
        > {
  $$PeersTableTableManager(_$AppDatabase db, $PeersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> displayName = const Value.absent(),
                Value<DateTime> lastSeenAt = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> pinnedAt = const Value.absent(),
                Value<bool> autoConnect = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeersCompanion(
                id: id,
                displayName: displayName,
                lastSeenAt: lastSeenAt,
                createdAt: createdAt,
                pinnedAt: pinnedAt,
                autoConnect: autoConnect,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String displayName,
                required DateTime lastSeenAt,
                Value<DateTime> createdAt = const Value.absent(),
                Value<DateTime?> pinnedAt = const Value.absent(),
                Value<bool> autoConnect = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeersCompanion.insert(
                id: id,
                displayName: displayName,
                lastSeenAt: lastSeenAt,
                createdAt: createdAt,
                pinnedAt: pinnedAt,
                autoConnect: autoConnect,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PeersTable, PeerRow>(table),
                  $$PeersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({messagesRefs = false, pendingActionsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (messagesRefs) db.messages,
                    if (pendingActionsRefs) db.pendingActions,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (messagesRefs)
                        await $_getPrefetchedDataByColumns<
                          PeerRow,
                          $PeersTable,
                          MessageRow,
                          $MessagesTable
                        >(
                          currentTable: table,
                          referencedTable: $$PeersTableReferences
                              ._messagesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PeersTableReferences(
                                db,
                                table,
                                p0,
                              ).messagesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'peer_id',
                          typedResults: items,
                        ),
                      if (pendingActionsRefs)
                        await $_getPrefetchedDataByColumns<
                          PeerRow,
                          $PeersTable,
                          PendingActionRow,
                          $PendingActionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$PeersTableReferences
                              ._pendingActionsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$PeersTableReferences(
                                db,
                                table,
                                p0,
                              ).pendingActionsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'peer_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$PeersTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PeersTable,
      PeerRow,
      $$PeersTableFilterComposer,
      $$PeersTableOrderingComposer,
      $$PeersTableAnnotationComposer,
      $$PeersTableCreateCompanionBuilder,
      $$PeersTableUpdateCompanionBuilder,
      (PeerRow, $$PeersTableReferences),
      PeerRow,
      PrefetchHooks Function({bool messagesRefs, bool pendingActionsRefs})
    >;
typedef $$MessagesTableCreateCompanionBuilder =
    MessagesCompanion Function({
      required String peerId,
      required String id,
      required bool outgoing,
      required MessageKind kind,
      Value<String> body,
      required DateTime createdAt,
      required DeliveryStatus delivery,
      Value<bool> isRead,
      Value<String?> fileName,
      Value<String?> filePath,
      Value<String?> mimeType,
      Value<int?> fileSize,
      Value<TransferState?> transferState,
      Value<double?> transferProgress,
      Value<String?> callDuration,
      Value<bool> callVideo,
      Value<String?> replyToId,
      Value<DateTime?> editedAt,
      Value<DateTime?> deletedAt,
      Value<String?> myReaction,
      Value<String?> theirReaction,
      Value<int> rowid,
    });
typedef $$MessagesTableUpdateCompanionBuilder =
    MessagesCompanion Function({
      Value<String> peerId,
      Value<String> id,
      Value<bool> outgoing,
      Value<MessageKind> kind,
      Value<String> body,
      Value<DateTime> createdAt,
      Value<DeliveryStatus> delivery,
      Value<bool> isRead,
      Value<String?> fileName,
      Value<String?> filePath,
      Value<String?> mimeType,
      Value<int?> fileSize,
      Value<TransferState?> transferState,
      Value<double?> transferProgress,
      Value<String?> callDuration,
      Value<bool> callVideo,
      Value<String?> replyToId,
      Value<DateTime?> editedAt,
      Value<DateTime?> deletedAt,
      Value<String?> myReaction,
      Value<String?> theirReaction,
      Value<int> rowid,
    });

final class $$MessagesTableReferences
    extends BaseReferences<_$AppDatabase, $MessagesTable, MessageRow> {
  $$MessagesTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $PeersTable _peerIdTable(_$AppDatabase db) =>
      db.peers.createAlias('messages__peer_id__peers__id');

  $$PeersTableProcessedTableManager get peerId {
    final $_column = $_itemColumn<String>('peer_id')!;

    final manager = $$PeersTableTableManager(
      $_db,
      $_db.peers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_peerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$MessagesTableFilterComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<MessageKind, MessageKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DeliveryStatus, DeliveryStatus, String>
  get delivery => $composableBuilder(
    column: $table.delivery,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<bool> get isRead => $composableBuilder(
    column: $table.isRead,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<TransferState?, TransferState, String>
  get transferState => $composableBuilder(
    column: $table.transferState,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<double> get transferProgress => $composableBuilder(
    column: $table.transferProgress,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get callDuration => $composableBuilder(
    column: $table.callDuration,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get callVideo => $composableBuilder(
    column: $table.callVideo,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get replyToId => $composableBuilder(
    column: $table.replyToId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get editedAt => $composableBuilder(
    column: $table.editedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get myReaction => $composableBuilder(
    column: $table.myReaction,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get theirReaction => $composableBuilder(
    column: $table.theirReaction,
    builder: (column) => ColumnFilters(column),
  );

  $$PeersTableFilterComposer get peerId {
    final $$PeersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableFilterComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$MessagesTableOrderingComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get outgoing => $composableBuilder(
    column: $table.outgoing,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get delivery => $composableBuilder(
    column: $table.delivery,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isRead => $composableBuilder(
    column: $table.isRead,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fileName => $composableBuilder(
    column: $table.fileName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get filePath => $composableBuilder(
    column: $table.filePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get fileSize => $composableBuilder(
    column: $table.fileSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get transferState => $composableBuilder(
    column: $table.transferState,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get transferProgress => $composableBuilder(
    column: $table.transferProgress,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get callDuration => $composableBuilder(
    column: $table.callDuration,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get callVideo => $composableBuilder(
    column: $table.callVideo,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get replyToId => $composableBuilder(
    column: $table.replyToId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get editedAt => $composableBuilder(
    column: $table.editedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get deletedAt => $composableBuilder(
    column: $table.deletedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get myReaction => $composableBuilder(
    column: $table.myReaction,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get theirReaction => $composableBuilder(
    column: $table.theirReaction,
    builder: (column) => ColumnOrderings(column),
  );

  $$PeersTableOrderingComposer get peerId {
    final $$PeersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableOrderingComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$MessagesTableAnnotationComposer
    extends Composer<_$AppDatabase, $MessagesTable> {
  $$MessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<bool> get outgoing =>
      $composableBuilder(column: $table.outgoing, builder: (column) => column);

  GeneratedColumnWithTypeConverter<MessageKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DeliveryStatus, String> get delivery =>
      $composableBuilder(column: $table.delivery, builder: (column) => column);

  GeneratedColumn<bool> get isRead =>
      $composableBuilder(column: $table.isRead, builder: (column) => column);

  GeneratedColumn<String> get fileName =>
      $composableBuilder(column: $table.fileName, builder: (column) => column);

  GeneratedColumn<String> get filePath =>
      $composableBuilder(column: $table.filePath, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get fileSize =>
      $composableBuilder(column: $table.fileSize, builder: (column) => column);

  GeneratedColumnWithTypeConverter<TransferState?, String> get transferState =>
      $composableBuilder(
        column: $table.transferState,
        builder: (column) => column,
      );

  GeneratedColumn<double> get transferProgress => $composableBuilder(
    column: $table.transferProgress,
    builder: (column) => column,
  );

  GeneratedColumn<String> get callDuration => $composableBuilder(
    column: $table.callDuration,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get callVideo =>
      $composableBuilder(column: $table.callVideo, builder: (column) => column);

  GeneratedColumn<String> get replyToId =>
      $composableBuilder(column: $table.replyToId, builder: (column) => column);

  GeneratedColumn<DateTime> get editedAt =>
      $composableBuilder(column: $table.editedAt, builder: (column) => column);

  GeneratedColumn<DateTime> get deletedAt =>
      $composableBuilder(column: $table.deletedAt, builder: (column) => column);

  GeneratedColumn<String> get myReaction => $composableBuilder(
    column: $table.myReaction,
    builder: (column) => column,
  );

  GeneratedColumn<String> get theirReaction => $composableBuilder(
    column: $table.theirReaction,
    builder: (column) => column,
  );

  $$PeersTableAnnotationComposer get peerId {
    final $$PeersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableAnnotationComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$MessagesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $MessagesTable,
          MessageRow,
          $$MessagesTableFilterComposer,
          $$MessagesTableOrderingComposer,
          $$MessagesTableAnnotationComposer,
          $$MessagesTableCreateCompanionBuilder,
          $$MessagesTableUpdateCompanionBuilder,
          (MessageRow, $$MessagesTableReferences),
          MessageRow,
          PrefetchHooks Function({bool peerId})
        > {
  $$MessagesTableTableManager(_$AppDatabase db, $MessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> peerId = const Value.absent(),
                Value<String> id = const Value.absent(),
                Value<bool> outgoing = const Value.absent(),
                Value<MessageKind> kind = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<DeliveryStatus> delivery = const Value.absent(),
                Value<bool> isRead = const Value.absent(),
                Value<String?> fileName = const Value.absent(),
                Value<String?> filePath = const Value.absent(),
                Value<String?> mimeType = const Value.absent(),
                Value<int?> fileSize = const Value.absent(),
                Value<TransferState?> transferState = const Value.absent(),
                Value<double?> transferProgress = const Value.absent(),
                Value<String?> callDuration = const Value.absent(),
                Value<bool> callVideo = const Value.absent(),
                Value<String?> replyToId = const Value.absent(),
                Value<DateTime?> editedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> myReaction = const Value.absent(),
                Value<String?> theirReaction = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion(
                peerId: peerId,
                id: id,
                outgoing: outgoing,
                kind: kind,
                body: body,
                createdAt: createdAt,
                delivery: delivery,
                isRead: isRead,
                fileName: fileName,
                filePath: filePath,
                mimeType: mimeType,
                fileSize: fileSize,
                transferState: transferState,
                transferProgress: transferProgress,
                callDuration: callDuration,
                callVideo: callVideo,
                replyToId: replyToId,
                editedAt: editedAt,
                deletedAt: deletedAt,
                myReaction: myReaction,
                theirReaction: theirReaction,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String peerId,
                required String id,
                required bool outgoing,
                required MessageKind kind,
                Value<String> body = const Value.absent(),
                required DateTime createdAt,
                required DeliveryStatus delivery,
                Value<bool> isRead = const Value.absent(),
                Value<String?> fileName = const Value.absent(),
                Value<String?> filePath = const Value.absent(),
                Value<String?> mimeType = const Value.absent(),
                Value<int?> fileSize = const Value.absent(),
                Value<TransferState?> transferState = const Value.absent(),
                Value<double?> transferProgress = const Value.absent(),
                Value<String?> callDuration = const Value.absent(),
                Value<bool> callVideo = const Value.absent(),
                Value<String?> replyToId = const Value.absent(),
                Value<DateTime?> editedAt = const Value.absent(),
                Value<DateTime?> deletedAt = const Value.absent(),
                Value<String?> myReaction = const Value.absent(),
                Value<String?> theirReaction = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion.insert(
                peerId: peerId,
                id: id,
                outgoing: outgoing,
                kind: kind,
                body: body,
                createdAt: createdAt,
                delivery: delivery,
                isRead: isRead,
                fileName: fileName,
                filePath: filePath,
                mimeType: mimeType,
                fileSize: fileSize,
                transferState: transferState,
                transferProgress: transferProgress,
                callDuration: callDuration,
                callVideo: callVideo,
                replyToId: replyToId,
                editedAt: editedAt,
                deletedAt: deletedAt,
                myReaction: myReaction,
                theirReaction: theirReaction,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$MessagesTable, MessageRow>(table),
                  $$MessagesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({peerId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (peerId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.peerId,
                                referencedTable: $$MessagesTableReferences
                                    ._peerIdTable(db),
                                referencedColumn: $$MessagesTableReferences
                                    ._peerIdTable(db)
                                    .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$MessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $MessagesTable,
      MessageRow,
      $$MessagesTableFilterComposer,
      $$MessagesTableOrderingComposer,
      $$MessagesTableAnnotationComposer,
      $$MessagesTableCreateCompanionBuilder,
      $$MessagesTableUpdateCompanionBuilder,
      (MessageRow, $$MessagesTableReferences),
      MessageRow,
      PrefetchHooks Function({bool peerId})
    >;
typedef $$PeerIdentitiesTableCreateCompanionBuilder =
    PeerIdentitiesCompanion Function({
      required String peerId,
      required Uint8List publicKey,
      Value<bool> verified,
      Value<DateTime> firstSeenAt,
      Value<Uint8List?> pendingKey,
      Value<int> rowid,
    });
typedef $$PeerIdentitiesTableUpdateCompanionBuilder =
    PeerIdentitiesCompanion Function({
      Value<String> peerId,
      Value<Uint8List> publicKey,
      Value<bool> verified,
      Value<DateTime> firstSeenAt,
      Value<Uint8List?> pendingKey,
      Value<int> rowid,
    });

class $$PeerIdentitiesTableFilterComposer
    extends Composer<_$AppDatabase, $PeerIdentitiesTable> {
  $$PeerIdentitiesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get verified => $composableBuilder(
    column: $table.verified,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get pendingKey => $composableBuilder(
    column: $table.pendingKey,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PeerIdentitiesTableOrderingComposer
    extends Composer<_$AppDatabase, $PeerIdentitiesTable> {
  $$PeerIdentitiesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get publicKey => $composableBuilder(
    column: $table.publicKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get verified => $composableBuilder(
    column: $table.verified,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get pendingKey => $composableBuilder(
    column: $table.pendingKey,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeerIdentitiesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PeerIdentitiesTable> {
  $$PeerIdentitiesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get peerId =>
      $composableBuilder(column: $table.peerId, builder: (column) => column);

  GeneratedColumn<Uint8List> get publicKey =>
      $composableBuilder(column: $table.publicKey, builder: (column) => column);

  GeneratedColumn<bool> get verified =>
      $composableBuilder(column: $table.verified, builder: (column) => column);

  GeneratedColumn<DateTime> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get pendingKey => $composableBuilder(
    column: $table.pendingKey,
    builder: (column) => column,
  );
}

class $$PeerIdentitiesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PeerIdentitiesTable,
          PeerIdentityRow,
          $$PeerIdentitiesTableFilterComposer,
          $$PeerIdentitiesTableOrderingComposer,
          $$PeerIdentitiesTableAnnotationComposer,
          $$PeerIdentitiesTableCreateCompanionBuilder,
          $$PeerIdentitiesTableUpdateCompanionBuilder,
          (
            PeerIdentityRow,
            BaseReferences<
              _$AppDatabase,
              $PeerIdentitiesTable,
              PeerIdentityRow
            >,
          ),
          PeerIdentityRow,
          PrefetchHooks Function()
        > {
  $$PeerIdentitiesTableTableManager(
    _$AppDatabase db,
    $PeerIdentitiesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeerIdentitiesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeerIdentitiesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeerIdentitiesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> peerId = const Value.absent(),
                Value<Uint8List> publicKey = const Value.absent(),
                Value<bool> verified = const Value.absent(),
                Value<DateTime> firstSeenAt = const Value.absent(),
                Value<Uint8List?> pendingKey = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerIdentitiesCompanion(
                peerId: peerId,
                publicKey: publicKey,
                verified: verified,
                firstSeenAt: firstSeenAt,
                pendingKey: pendingKey,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String peerId,
                required Uint8List publicKey,
                Value<bool> verified = const Value.absent(),
                Value<DateTime> firstSeenAt = const Value.absent(),
                Value<Uint8List?> pendingKey = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerIdentitiesCompanion.insert(
                peerId: peerId,
                publicKey: publicKey,
                verified: verified,
                firstSeenAt: firstSeenAt,
                pendingKey: pendingKey,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PeerIdentitiesTable, PeerIdentityRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PeerIdentitiesTable,
                    PeerIdentityRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PeerIdentitiesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PeerIdentitiesTable,
      PeerIdentityRow,
      $$PeerIdentitiesTableFilterComposer,
      $$PeerIdentitiesTableOrderingComposer,
      $$PeerIdentitiesTableAnnotationComposer,
      $$PeerIdentitiesTableCreateCompanionBuilder,
      $$PeerIdentitiesTableUpdateCompanionBuilder,
      (
        PeerIdentityRow,
        BaseReferences<_$AppDatabase, $PeerIdentitiesTable, PeerIdentityRow>,
      ),
      PeerIdentityRow,
      PrefetchHooks Function()
    >;
typedef $$PendingActionsTableCreateCompanionBuilder =
    PendingActionsCompanion Function({
      Value<int> id,
      required String peerId,
      required String payload,
      required DateTime createdAt,
    });
typedef $$PendingActionsTableUpdateCompanionBuilder =
    PendingActionsCompanion Function({
      Value<int> id,
      Value<String> peerId,
      Value<String> payload,
      Value<DateTime> createdAt,
    });

final class $$PendingActionsTableReferences
    extends
        BaseReferences<_$AppDatabase, $PendingActionsTable, PendingActionRow> {
  $$PendingActionsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $PeersTable _peerIdTable(_$AppDatabase db) =>
      db.peers.createAlias('pending_actions__peer_id__peers__id');

  $$PeersTableProcessedTableManager get peerId {
    final $_column = $_itemColumn<String>('peer_id')!;

    final manager = $$PeersTableTableManager(
      $_db,
      $_db.peers,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_peerIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PendingActionsTableFilterComposer
    extends Composer<_$AppDatabase, $PendingActionsTable> {
  $$PendingActionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$PeersTableFilterComposer get peerId {
    final $$PeersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableFilterComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingActionsTableOrderingComposer
    extends Composer<_$AppDatabase, $PendingActionsTable> {
  $$PendingActionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$PeersTableOrderingComposer get peerId {
    final $$PeersTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableOrderingComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingActionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $PendingActionsTable> {
  $$PendingActionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$PeersTableAnnotationComposer get peerId {
    final $$PeersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.peerId,
      referencedTable: $db.peers,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PeersTableAnnotationComposer(
            $db: $db,
            $table: $db.peers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PendingActionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PendingActionsTable,
          PendingActionRow,
          $$PendingActionsTableFilterComposer,
          $$PendingActionsTableOrderingComposer,
          $$PendingActionsTableAnnotationComposer,
          $$PendingActionsTableCreateCompanionBuilder,
          $$PendingActionsTableUpdateCompanionBuilder,
          (PendingActionRow, $$PendingActionsTableReferences),
          PendingActionRow,
          PrefetchHooks Function({bool peerId})
        > {
  $$PendingActionsTableTableManager(
    _$AppDatabase db,
    $PendingActionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PendingActionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PendingActionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PendingActionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> peerId = const Value.absent(),
                Value<String> payload = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
              }) => PendingActionsCompanion(
                id: id,
                peerId: peerId,
                payload: payload,
                createdAt: createdAt,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String peerId,
                required String payload,
                required DateTime createdAt,
              }) => PendingActionsCompanion.insert(
                id: id,
                peerId: peerId,
                payload: payload,
                createdAt: createdAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PendingActionsTable, PendingActionRow>(table),
                  $$PendingActionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({peerId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (peerId) {
                      state =
                          state.withJoin(
                                currentTable: table,
                                currentColumn: table.peerId,
                                referencedTable: $$PendingActionsTableReferences
                                    ._peerIdTable(db),
                                referencedColumn:
                                    $$PendingActionsTableReferences
                                        ._peerIdTable(db)
                                        .id,
                              )
                              as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PendingActionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PendingActionsTable,
      PendingActionRow,
      $$PendingActionsTableFilterComposer,
      $$PendingActionsTableOrderingComposer,
      $$PendingActionsTableAnnotationComposer,
      $$PendingActionsTableCreateCompanionBuilder,
      $$PendingActionsTableUpdateCompanionBuilder,
      (PendingActionRow, $$PendingActionsTableReferences),
      PendingActionRow,
      PrefetchHooks Function({bool peerId})
    >;
typedef $$PeerAddressesTableCreateCompanionBuilder =
    PeerAddressesCompanion Function({
      required String peerId,
      required String host,
      required int port,
      required String source,
      required DateTime lastSuccessAt,
      Value<int> rowid,
    });
typedef $$PeerAddressesTableUpdateCompanionBuilder =
    PeerAddressesCompanion Function({
      Value<String> peerId,
      Value<String> host,
      Value<int> port,
      Value<String> source,
      Value<DateTime> lastSuccessAt,
      Value<int> rowid,
    });

class $$PeerAddressesTableFilterComposer
    extends Composer<_$AppDatabase, $PeerAddressesTable> {
  $$PeerAddressesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get host => $composableBuilder(
    column: $table.host,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastSuccessAt => $composableBuilder(
    column: $table.lastSuccessAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PeerAddressesTableOrderingComposer
    extends Composer<_$AppDatabase, $PeerAddressesTable> {
  $$PeerAddressesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get host => $composableBuilder(
    column: $table.host,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get source => $composableBuilder(
    column: $table.source,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastSuccessAt => $composableBuilder(
    column: $table.lastSuccessAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeerAddressesTableAnnotationComposer
    extends Composer<_$AppDatabase, $PeerAddressesTable> {
  $$PeerAddressesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get peerId =>
      $composableBuilder(column: $table.peerId, builder: (column) => column);

  GeneratedColumn<String> get host =>
      $composableBuilder(column: $table.host, builder: (column) => column);

  GeneratedColumn<int> get port =>
      $composableBuilder(column: $table.port, builder: (column) => column);

  GeneratedColumn<String> get source =>
      $composableBuilder(column: $table.source, builder: (column) => column);

  GeneratedColumn<DateTime> get lastSuccessAt => $composableBuilder(
    column: $table.lastSuccessAt,
    builder: (column) => column,
  );
}

class $$PeerAddressesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PeerAddressesTable,
          PeerAddressRow,
          $$PeerAddressesTableFilterComposer,
          $$PeerAddressesTableOrderingComposer,
          $$PeerAddressesTableAnnotationComposer,
          $$PeerAddressesTableCreateCompanionBuilder,
          $$PeerAddressesTableUpdateCompanionBuilder,
          (
            PeerAddressRow,
            BaseReferences<_$AppDatabase, $PeerAddressesTable, PeerAddressRow>,
          ),
          PeerAddressRow,
          PrefetchHooks Function()
        > {
  $$PeerAddressesTableTableManager(_$AppDatabase db, $PeerAddressesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeerAddressesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeerAddressesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeerAddressesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> peerId = const Value.absent(),
                Value<String> host = const Value.absent(),
                Value<int> port = const Value.absent(),
                Value<String> source = const Value.absent(),
                Value<DateTime> lastSuccessAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerAddressesCompanion(
                peerId: peerId,
                host: host,
                port: port,
                source: source,
                lastSuccessAt: lastSuccessAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String peerId,
                required String host,
                required int port,
                required String source,
                required DateTime lastSuccessAt,
                Value<int> rowid = const Value.absent(),
              }) => PeerAddressesCompanion.insert(
                peerId: peerId,
                host: host,
                port: port,
                source: source,
                lastSuccessAt: lastSuccessAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PeerAddressesTable, PeerAddressRow>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $PeerAddressesTable,
                    PeerAddressRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PeerAddressesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PeerAddressesTable,
      PeerAddressRow,
      $$PeerAddressesTableFilterComposer,
      $$PeerAddressesTableOrderingComposer,
      $$PeerAddressesTableAnnotationComposer,
      $$PeerAddressesTableCreateCompanionBuilder,
      $$PeerAddressesTableUpdateCompanionBuilder,
      (
        PeerAddressRow,
        BaseReferences<_$AppDatabase, $PeerAddressesTable, PeerAddressRow>,
      ),
      PeerAddressRow,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$PeersTableTableManager get peers =>
      $$PeersTableTableManager(_db, _db.peers);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db, _db.messages);
  $$PeerIdentitiesTableTableManager get peerIdentities =>
      $$PeerIdentitiesTableTableManager(_db, _db.peerIdentities);
  $$PendingActionsTableTableManager get pendingActions =>
      $$PendingActionsTableTableManager(_db, _db.pendingActions);
  $$PeerAddressesTableTableManager get peerAddresses =>
      $$PeerAddressesTableTableManager(_db, _db.peerAddresses);
}
